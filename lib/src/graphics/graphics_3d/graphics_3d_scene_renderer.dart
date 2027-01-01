import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show compute, debugPrint, visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart'
    show Aabb3, Matrix4, Matrix4Transforms, Ray3D, Vector3;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/gpu.dart';
import 'package:just_graphics_engine/renderer.dart';
import 'package:meta/meta.dart' show internal;

import '../../ecs/ecs.dart';
import '../../interfaces/frame_view.dart';
import '../../profiling/profiling.dart';
import '../../rendering/rendering.dart';
import 'animation_3d_system.dart';
import 'lod_3d_component.dart';
import 'model_components.dart';
import 'occluder_3d_component.dart';
import 'spatial/aabb_tree_spatial_index.dart';
import 'finish/post_process_volumes.dart';
import 'lighting/environment_component.dart';
import 'lighting/light_3d_component.dart';
import 'graphics_3d_models.dart';
import 'scene_models_3d.dart';
import '../../scenes/scene_needs.dart';
import 'graphics_3d_shapes.dart';
import 'materials/linear_color.dart';
import 'materials/material_3d_library.dart';
import 'materials/material_overrides_3d_component.dart';
import 'decals/decals_3d.dart';
import 'particles/particles_3d.dart';
import 'render_providers.dart';
import 'hlod_3d_component.dart';
import 'hlod_members.dart';
import 'outdoors/grass_3d.dart';
import 'outdoors/outdoor_components.dart';
import 'outdoors/outdoor_light.dart';
import 'outdoors/outdoors_3d.dart';

import '../../streaming/streaming_components.dart' show WorldStreamingComponent;
import 'shapes/primitive_3d_component.dart';

part 'graphics_3d_scene_hlod.dart';

/// What an editor shows in its views of the scene beyond what the game
/// draws: what it hides, the selection's outline, a view mode and a slice.
/// Set by the editor (`Graphics3DSceneRenderer.aids`), never by a game, and
/// left out of the [plainViews] — the game's own camera seen in the editor.
final class SceneEditorAids {
  /// Whether `entity` is drawn; null draws everything. Hidden and isolated
  /// things answer false.
  bool Function(Entity entity)? drawFilter;

  /// What is outlined: the selection.
  Iterable<Entity> Function()? highlighted;

  /// The outline's colour (straight RGBA).
  (double, double, double, double) highlightColor = (1.0, 0.62, 0.15, 1.0);

  /// Lit, unlit or wireframe.
  Render3DViewMode viewMode = Render3DViewMode.lit;

  /// A slice: nothing higher than this (engine Y, so 3 m up is -3) is
  /// drawn. Null for none.
  double? sliceY;

  /// Views drawn exactly as the game draws them, aids or not.
  final Set<FrameView> plainViews = Set.identity();

  /// Views not drawn at all: the game's own while the editor draws its
  /// viewport split into panes of its own.
  final Set<FrameView> skippedViews = Set.identity();
}

/// Draws a world's 3-D components (Model, the shapes, Light, Environment)
/// from the engine's camera — the [SceneRenderer] a `Graphics3D` adds.
///
/// Each frame it brings its [scene] up to date with the world: the model
/// and shape instances are looked over only when the world's structure
/// changes or a model finishes loading — only the archetypes that changed,
/// what still stands is kept, only what is new is made — and otherwise just
/// follow their entities' transforms — a shape whose sizes or look changed
/// takes another mesh or material from [shapes]. An entity with a
/// [Static3DComponent] isn't even followed: it is looked at when it comes,
/// and again when it is touched ([Static3DComponent.touch]). It does so once a frame however many views it
/// draws (an editor's panes), when [frame] says which frame is drawn.
/// It then renders into a texture at the viewport's size in physical pixels
/// times [renderScale] and draws that texture over the viewport.
///
/// Between fixed updates an entity is drawn the frame's interpolation of the
/// way from its previous pose to its pose, when whatever moves it captured
/// that previous pose in the last update ([TransformComponent.captureCount]:
/// physics bodies and characters). Anything else is drawn where it is: a
/// transform only gameplay writes has a previous pose that may be stale.
///
/// Without a GPU ([unsupportedReason] set) it still keeps the models'
/// bounds up to date, and draws a short note instead of the image.
///
/// What it draws from stays loaded — models, material files, maps — until
/// [releaseUnused] lets go of what the world no longer draws (after a level
/// changes, say).
final class Graphics3DSceneRenderer extends SceneRenderer implements OriginShiftListener {
  /// Draws the world [world] gives with [renderer], models from [models].
  Graphics3DSceneRenderer({
    required this.world,
    required this.renderer,
    required this.models,
    this.unsupportedReason,
    this.frame,
  }) {
    models.listeners.add(_onModelLoaded);
  }

  /// The world drawn, asked for each frame: an engine's
  /// (`() => engine.world`).
  final World Function() world;

  /// What draws it.
  final Renderer3D renderer;

  /// Where models come from.
  final Graphics3DModels models;

  /// Why there is no GPU to draw with, or null when there is one.
  final String? unsupportedReason;

  /// The frame being drawn, asked for each view: an engine's
  /// (`() => engine.rendering.drawingFrame`). Views drawn in one frame — an
  /// editor's panes, its preview of the game's camera — share one look at
  /// the world (models posed, shapes, providers, lights and environment
  /// followed); only what differs per view (the editor's aids, the camera)
  /// is done for each. Null, or a null answer (a view drawn outside the
  /// engine's frame), looks the world over again for every view.
  final int? Function()? frame;

  /// The scene as last extracted from the world.
  final Render3DScene scene = Render3DScene();

  /// What an editor adds to its views; null in a game.
  SceneEditorAids? aids;

  /// The vertical field of view (radians) first-person hands
  /// ([Model3DLayer.viewmodel]) are drawn with, or null for the camera's.
  /// A first-person kit sets it, narrowing it as the player aims.
  double? viewmodelFieldOfView;

  /// How near (metres) first-person hands may come before they are cut:
  /// nearer than the world's camera ever goes.
  double viewmodelNear = 0.01;

  // Whether the aids apply to the view being drawn.
  bool _aided = false;

  /// What kits draw (terrain, scatter, tiles): the world's context's
  /// [RenderProviders].
  RenderProviders get providers => world().context.renderProviders;

  late final RenderProviderContext _providerContext = RenderProviderContext(
    uploader: renderer.uploader,
    models: models,
    shapes: shapes,
    impostorOf: renderer.impostorOf,
  );

  /// The shapes' meshes and materials.
  late final Graphics3DShapes shapes = Graphics3DShapes(
    renderer.uploader,
    models.read,
    inUse: _shapesInUse,
    library: materials,
  );

  /// The material files shapes and models are drawn with
  /// ([Primitive3DComponent.material], [ModelComponent.materials]).
  late final Material3DLibrary materials = Material3DLibrary(
    renderer.uploader,
    models.read,
    readMap: models.readMap,
  );

  /// The models and material files the level will draw with as it plays
  /// ([SceneNeeds]): read as it loads, and kept with it.
  @internal
  late final SceneModels3D needed = SceneModels3D(models, materials);

  /// The meshes and materials the shapes are drawn with now.
  Iterable<Object> _shapesInUse() sync* {
    for (final proxy in _shaped.all) {
      final instance = proxy.instance;
      if (instance == null) continue;
      yield instance.primitive;
      yield instance.material;
    }
  }

  /// Fraction of the physical resolution rendered (0.25..1 makes sense;
  /// above 1 supersamples).
  double renderScale = 1.0;

  /// The world's post-process volumes, worked out for each view.
  late final PostProcessVolumes volumes = PostProcessVolumes(
    device: renderer.device,
    read: models.read,
  );

  /// The 3-D decals laid on the world; none when null. `Graphics3D` sets
  /// it.
  Decals3D? decals;

  /// Calls [visit] with every drawn surface whose world bounds meet [box],
  /// and the entity it belongs to: what decals are cut from. Models, shapes
  /// and what render providers draw; not instance batches.
  void surfacesIn(
    Aabb3 box,
    void Function(MeshInstance instance, Entity? entity) visit,
  ) {
    for (final p in _modelled.all) {
      for (final i in p.instances) {
        if (i.visible && i.bounds.intersects(box)) visit(i, p.entity);
      }
    }
    for (final p in _shaped.all) {
      final i = p.instance;
      if (i != null && i.visible && i.bounds.intersects(box)) {
        visit(i, p.entity);
      }
    }
    for (final p in _provided.all) {
      for (final i in p.instances) {
        if (i.visible && i.bounds.intersects(box)) visit(i, p.entity);
      }
    }
    // shapes drawn merged: their batch's mesh (it stays put)
    for (final cell in _batches.cells.values) {
      final i = cell.instance;
      if (i != null && i.visible && i.bounds.intersects(box)) visit(i, null);
    }
  }

  /// The 3-D particles drawn with the world (their lights lighting it);
  /// none when null. `Graphics3D` sets it.
  Particles3D? particles;

  /// The time of day, the weather and the water drawn with the world; none
  /// when null. `Graphics3D` sets it.
  Outdoors3D? outdoors;

  /// How much of the grass asked for ([Grass3DComponent]) grows, 0..1.
  double get grassQuality => _grass.quality;
  set grassQuality(double value) => _grass.quality = value.clamp(0.0, 1.0);

  /// How many tufts of grass stand round the camera now.
  int get grassTufts => _grass.tufts;

  late final Grass3D _grass = Grass3D(renderer.uploader);
  late final OutdoorLight _outdoorLight = OutdoorLight(renderer);

  /// Lowers the resolution while frames run slow (off by default).
  final DynamicResolution dynamicResolution = DynamicResolution();

  /// Whether shapes that stay put are drawn merged: those of one material
  /// in one [staticBatchCell] of the world become one mesh, one draw (and
  /// one shadow draw) instead of one each. Untextured materials that differ
  /// only in colour merge too: their colours ride in the mesh's vertices,
  /// under one white material. A shape that moves leaves its
  /// batch at once and draws on its own; one still for [staticBatchFrames]
  /// frames joins one, and one whose entity has a [Static3DComponent] joins
  /// at once.
  ///
  /// Off by default: shapes of one kind and material share a draw as they
  /// are, wherever they stand, and a batch is a draw a square. It pays where
  /// a square holds many kinds of shape; in a wide level of a few kinds it
  /// draws more, not less. Compare `stats` with it on and off.
  bool staticBatching = false;

  /// The side of a batch's square of the world, in metres.
  double staticBatchCell = 32;

  /// How many frames a shape stays put before it is batched.
  int staticBatchFrames = 30;

  /// How many merged meshes are drawn, and how many shapes are in them.
  int get staticBatches => _batches.cells.length;
  int get staticBatchedShapes => _batches.members;

  final _StaticBatcher _batches = _StaticBatcher();

  // HLOD: what its clusters were made for, whether the scene has any, the
  // proxies in the scene, and each member that may move unsaid with the
  // bounds revision it had then.
  Object? _hlodKey;
  bool _hlodLive = false;
  final List<MeshInstance> _hlodProxies = [];
  final List<(MeshInstance, int)> _hlodWatched = [];

  // Moves on when something HLOD may stand for comes, goes or changes.
  int _memberVersion = 0;

  final Stopwatch _clock = Stopwatch();
  FrameView? _timed;

  /// Physical pixels per viewport pixel; null reads the screen's.
  double? pixelRatio;

  /// Drawn at all.
  bool visible = true;

  /// Renders on a device with no GPU too (tests of the CPU side).
  @visibleForTesting
  bool renderWithoutGpu = false;

  /// Completes when the GPU has finished the last frame.
  Future<bool>? lastFrame;

  @override
  int get order => -100;

  @override
  bool get enabled => visible;

  // A surface per view it draws: the game's, and any other drawn in the
  // same frame (an editor's small view through the game camera) — frames
  // of one surface would overwrite each other's images. Each with the
  // render it last drew in.
  final Map<FrameView, _Surface> _surfaces = Map.identity();
  int _renders = 0;

  /// Renders a view's surface is kept for after its last: one that stops
  /// drawing (an editor's split panes put away) lets go of its textures.
  static const int keepSurfaceRenders = 600;

  GpuSurface _surfaceFor(FrameView view) {
    final now = ++_renders;
    if (now % 60 == 0) {
      _surfaces.removeWhere((_, s) => now - s.drawn > keepSurfaceRenders);
    }
    final known = _surfaces[view];
    if (known != null) return (known..drawn = now).surface;
    // The game's view, an editor's (as many as it splits into) and its
    // preview of the game's camera: past eight, the one drawn longest ago
    // goes.
    if (_surfaces.length >= 8) {
      final oldest = _surfaces.entries
          .reduce((a, b) => a.value.drawn <= b.value.drawn ? a : b)
          .key;
      _surfaces.remove(oldest);
    }
    final surface = renderer.device.createSurface(1, 1);
    _surfaces[view] = _Surface(surface, now);
    return surface;
  }

  /// How many views' surfaces are kept, for tests.
  @visibleForTesting
  int get debugSurfaces => _surfaces.length;

  final Render3DView _view = Render3DView();

  /// The view the last frame was drawn from: its size, camera and lens.
  /// Changed by the next frame.
  Render3DView get view => _view;

  final Matrix4 _scratch = Matrix4.identity();
  final Matrix4 _root = Matrix4.identity();
  double _alpha = 1;
  // What follows the entities: their models, their shapes, what kits draw.
  final _Followers<_Proxy> _modelled = _Followers();
  final _Followers<_ShapeProxy> _shaped = _Followers();
  final _Followers<_ProviderProxy> _provided = _Followers();
  int _providerVersion = -1;

  // How far the world's touched entities were read.
  int _touchesRead = 0;
  // Static followers with a Level of Detail component, told every frame
  // what was seen of them.
  final Set<_Follower> _lodStills = Set.identity();
  // Since a texture or a material file arrived: which revision the static
  // followers are gone through for, whether that is over, where it has got
  // to, and whether any had to be asked since it last began.
  int _sweptRevision = -1;
  bool _swept = true;
  int _sweepAt = 0;
  bool _sweepAsked = false;

  /// How many static shapes and models a frame are given what has arrived
  /// for them (a texture, a material file) at most.
  static const int _sweepPerFrame = 512;
  final List<Punctual3DLight> _lightPool = [];
  // Each light's colour made linear, worked out again only when it changes.
  final List<_LinearColor> _lightColors = [];
  final _LinearColor _sunColor = _LinearColor();
  World? _world;
  // The frame the world was last looked over in (see [frame]).
  int? _lookedFrame;
  // The displayed frame the GPU was last checked in, and whether it was
  // behind then (see [_gpuBehind]).
  int? _busyFrame;
  bool _busy = false;
  // What the editor's aids hid for the last view, shown again for the next.
  final List<MeshInstance> _hiddenInstances = [];
  final List<InstanceBatch> _hiddenBatches = [];
  int _structureVersion = -1;
  int _seenUpdates = -1;
  // Models that arrived (or went) since the world was last looked over, and
  // whether an entity names another one.
  final Set<String> _loaded = {};
  bool _renamed = false;
  Object? _failure;
  TextPainter? _note;
  String? _noteText;

  bool get _gpu => unsupportedReason == null && _failure == null;

  void _onModelLoaded(String path) => _loaded.add(path);

  /// Whether everything is looked at every frame, static or not: an editor
  /// is showing the world, where anything may be changed and nobody says so.
  bool get _watchAll => aids != null;

  /// Told what drawing the scene takes; the engine's, once started.
  FrameProfiler? profiler;

  // Whether the picture is being taken apart: the views show their last.
  bool _measuring = false;

  /// What the parts of the largest view's picture cost the GPU, or null
  /// when there is none or it is being measured.
  @internal
  Future<GpuCostReport?> measureCost() async {
    if (!_gpu || _disposed || _measuring || _surfaces.isEmpty) return null;
    _measuring = true;
    try {
      final MapEntry(key: view, value: surface) = _surfaces.entries.reduce(
        (a, b) =>
            a.value.surface.width * a.value.surface.height >=
                b.value.surface.width * b.value.surface.height
            ? a
            : b,
      );
      if (surface.surface.image == null) return null;
      update(view);
      return await measureGpuCost(renderer, scene, _view);
    } finally {
      _measuring = false;
    }
  }

  /// Stops listening to [models] and lets go of its views' surfaces; call
  /// once it is no longer drawn.
  void dispose() {
    _disposed = true;
    models.listeners.remove(_onModelLoaded);
    _surfaces.clear();
    _outdoorLight.dispose();
    _note?.dispose();
    _note = null;
    _noteText = null;
  }

  @override
  void render(Canvas canvas, FrameView view) {
    final size = view.viewportSize;
    if (size.isEmpty) return;
    if (aids?.skippedViews.contains(view) ?? false) return;
    if (!_gpu && !renderWithoutGpu) {
      // Nothing to draw with: only the models' bounds are kept up to date.
      _refresh(world());
      _drawNote(canvas, size, _failure?.toString() ?? unsupportedReason!);
      return;
    }
    final frame = this.frame?.call();
    final surface = _surfaceFor(view);
    if (_measuring || _gpuBehind(frame)) {
      // The GPU is behind: this view's last image again, so frames don't
      // queue up on it.
      _drawImage(canvas, surface, size);
      return;
    }
    profiler?.begin('Follow the world');
    update(view);
    profiler?.end();
    try {
      final done = renderer.render(scene, _view, surface, frame: frame);
      profiler
        ?..count('Draw calls', renderer.stats.drawCalls)
        ..count('Triangles', renderer.stats.triangles)
        ..count('Things drawn', renderer.stats.instances);
      lastFrame = done;
      unawaited(done.then((_) {}, onError: _fail));
    } on Object catch (error) {
      _fail(error);
      return;
    } finally {
      // The renderer is shared (a model's thumbnail, say): an editor's view
      // settings stay with its views.
      renderer
        ..viewMode = Render3DViewMode.lit
        ..clipPlane = null;
    }
    _drawImage(canvas, surface, size);
  }

  @override
  bool redrawLast(Canvas canvas, FrameView view) {
    final known = _surfaces[view];
    if (known == null || view.viewportSize.isEmpty) return false;
    if (!_drawImage(canvas, known.surface, view.viewportSize)) return false;
    known.drawn = ++_renders;
    return true;
  }

  /// Whether a view drawn in [frame] is skipped because the GPU is behind
  /// ([Renderer3D.isBusy]). It is asked once a displayed frame: every view
  /// of one frame (an editor's panes, its preview of the game's camera) is
  /// drawn or skipped together, so their own renders never count against
  /// each other. A view drawn outside the engine's frame (null) asks for
  /// itself.
  bool _gpuBehind(int? frame) {
    if (frame == null) return renderer.isBusy;
    if (frame != _busyFrame) {
      _busyFrame = frame;
      _busy = renderer.isBusy;
    }
    return _busy;
  }

  /// Draws [surface]'s last presented image over [size]; false when it has
  /// none yet.
  bool _drawImage(Canvas canvas, GpuSurface surface, Size size) {
    final image = surface.image;
    if (image == null) return false;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
    image.dispose();
    return true;
  }

  void _fail(Object error) {
    if (_failure != null) return;
    _failure = error;
    debugPrint('just_game_engine: 3D rendering stopped: $error');
  }

  /// Looks the world over again when what it draws may have changed: its
  /// structure, a provider, a model loaded or a model's path.
  void _refresh(World world) {
    if (!identical(world, _world) ||
        _queriesVersion(world) != _structureVersion ||
        // Registering a provider changes what is drawn, no entity changed.
        providers.version != _providerVersion ||
        _loaded.isNotEmpty ||
        _pathsChanged()) {
      _rebuild(world);
    }
  }

  /// Brings [scene] and the render view up to date with the world and
  /// [view]. [render] calls it; tests may call it alone.
  void update(FrameView view) {
    final world = this.world();
    if (!identical(_shiftingWith, world)) {
      _shiftingWith?.floatingOrigin.removeListener(this);
      world.floatingOrigin.addListener(this);
      _shiftingWith = world;
    }
    _showHidden();
    final alpha = view.interpolation.clamp(0.0, 1.0);
    final frame = this.frame?.call();
    // Once a frame: a second view of the same frame, between the same two
    // steps, sees the world as the first did.
    if (frame == null ||
        frame != _lookedFrame ||
        alpha != _alpha ||
        !identical(world, _world)) {
      _lookedFrame = frame;
      _alpha = alpha;
      _lodTick++;
      _debugLods();
      _refresh(world);
      _readTouches(world);
      _sweepStills();
      _checkCaptures(world);
      _follow();
      _followShapes();
      _batches.update(this);
      _followProviders();
      _modelled.looked();
      _shaped.looked();
      _provided.looked();
      _tellStills();
      _syncHlod(world);
      _trimModels(world);
      _extractLights(world);
      // Decals cut onto (and kept on) the surfaces as they now stand.
      decals?.writeScene(scene, surfacesIn);
      particles?.writeLights(scene.lights, alpha);
      _extractEnvironment(world);
      _extractWaters(world);
      if (_grass.update(world, view.cameraPosition)) _listScene();
    }
    final aids = this.aids;
    _aided = aids != null && !aids.plainViews.contains(view);
    _applyAids();

    final ratio =
        pixelRatio ??
        ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ??
        1.0;
    // Timed by the first view drawn (the game's): a second view drawn in
    // the same frame would halve the time seen between frames.
    if (identical(_timed ??= view, view)) {
      if (_clock.isRunning) {
        dynamicResolution.frame(_clock.elapsedMicroseconds / 1e6);
      }
      _clock
        ..reset()
        ..start();
    }
    // Temporal anti-aliasing makes a full picture up from a scene drawn
    // smaller; without it the picture itself is smaller.
    final made = renderer.hdr && renderer.temporal.enabled;
    final share = dynamicResolution.scale * math.min(renderScale, 1.0);
    final scale =
        ratio *
        (made ? math.max(renderScale, 1.0) : renderScale * dynamicResolution.scale);
    _view
      ..sceneScale = made ? share : 1
      ..width = math.max(
        1,
        math.min(8192, (view.viewportSize.width * scale).round()),
      )
      ..height = math.max(
        1,
        math.min(8192, (view.viewportSize.height * scale).round()),
      );
    _view.view.setFrom(view.view);
    _view.projection.setFrom(view.projection);
    _view.cameraPosition.setFrom(view.cameraPosition);
    _view.post = _finishOf(world);
    // Particles back to front for this view's camera.
    // Their trails and mesh particles too; effects out of view left out.
    final effects = particles;
    if (effects == null) {
      scene.particles.clear();
      scene.ribbons.clear();
      scene.particleMeshes.clear();
    } else {
      effects.writeScene(scene, _view, _alpha);
    }
    final handsFov = viewmodelFieldOfView;
    if (handsFov == null || handsFov <= 0) {
      _view.viewmodelProjection = null;
    } else {
      (_view.viewmodelProjection ??= Matrix4.identity()).setPerspectiveYDown(
        handsFov.clamp(0.05, 3.0),
        _view.width / _view.height,
        viewmodelNear,
        100,
      );
    }
  }

  final PostSettings3D _plainFinish = PostSettings3D();

  /// How this view's picture is finished: the renderer's settings and the
  /// world's volumes over them; without focus and motion blur in an
  /// editor's working view.
  PostSettings3D? _finishOf(World world) {
    final at = volumes.settingsAt(world, _view.cameraPosition, renderer.post);
    if (_aided && (at.focusBlur > 0 || at.motionBlur > 0)) {
      return _plainFinish
        ..copyFrom(at)
        ..focusBlur = 0
        ..motionBlur = 0;
    }
    return at;
  }

  /// The largest version of the queries [_rebuild] reads, the providers'
  /// among them, and of the providers themselves.
  int _queriesVersion(World world) {
    var version = math.max(
      world.queryVersion(const [TransformComponent, ModelComponent]),
      world.queryVersion(const [TransformComponent, Primitive3DComponent]),
    );
    final providers = this.providers;
    for (final provider in providers.all) {
      version = math.max(
        version,
        world.queryVersion([TransformComponent, provider.componentType]),
      );
    }
    return version;
  }

  bool _pathsChanged() {
    if (_renamed) return true;
    for (final proxy in _watchAll ? _modelled.all : _modelled.moving) {
      if (proxy.component.model != proxy.path) return _renamed = true;
    }
    return false;
  }

  /// Follows the world's entities as they are now. What stands from the last
  /// time is kept — its instances, its pose, what it knew of its
  /// transform's captures — so a change (a pickup taken) makes only what is
  /// new and doesn't stop interpolation for a step; and only the archetypes
  /// that changed are gone through.
  void _rebuild(World world) {
    if (!identical(world, _world)) {
      _seenUpdates = world.updateCount;
      _touchesRead = world.staticTouches.mark();
    }
    _world = world;
    _structureVersion = _queriesVersion(world);

    // Which rows nobody follows yet, and which followers lost theirs.
    final arrived = _loaded, asked = _renamed || arrived.isNotEmpty;
    _modelled.begin();
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      ModelComponent,
    ])) {
      _modelled.scan(
        archetype,
        ModelComponent,
        stands: asked
            ? (f) => f.component.model == f.path && !arrived.contains(f.path)
            : null,
      );
    }
    _modelled.end();
    _shaped.begin();
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Primitive3DComponent,
    ])) {
      _shaped.scan(archetype, Primitive3DComponent);
    }
    _shaped.end();
    final providers = this.providers;
    _providerVersion = providers.version;
    _provided.begin();
    for (final provider in providers.all) {
      for (final archetype in world.queryArchetypes([
        TransformComponent,
        provider.componentType,
      ])) {
        _provided.scan(archetype, provider.componentType, source: provider);
      }
    }
    _provided.end();

    for (final (segment, row) in _modelled.open) {
      _followNewModel(segment, row);
    }
    for (final (segment, row) in _shaped.open) {
      final entity = segment.archetype.entityAt(row);
      final transform = segment.transforms[row] as TransformComponent;
      final shape = segment.column[row] as Primitive3DComponent;
      final known = _shaped.loose.remove((transform, Primitive3DComponent));
      if (known != null && identical(known.shape, shape)) {
        _settle(_shaped, segment, row, known, entity);
        continue;
      }
      // Made at the next follow, with its mesh.
      final proxy = _ShapeProxy(transform, shape)
        ..carryFrom(known ?? _modelled.loose[(transform, ModelComponent)]);
      if (known != null) _releaseShape(known);
      _settle(_shaped, segment, row, proxy, entity);
    }
    // What the kits draw.
    for (final (segment, row) in _provided.open) {
      final entity = segment.archetype.entityAt(row);
      final transform = segment.transforms[row] as TransformComponent;
      final component = segment.column[row];
      final provider = segment.source! as RenderProvider<Component>;
      var proxy = _provided.loose.remove((transform, provider.componentType));
      // Kept only while the same provider would build the same: one
      // registered in its place builds afresh.
      if (proxy == null ||
          !identical(proxy.provider, provider) ||
          !identical(proxy.component, component) ||
          proxy.revision != provider.revisionOfAny(component)) {
        final known = proxy;
        proxy = _ProviderProxy(transform, component, provider)
          ..entity = entity
          ..carryFrom(known);
        if (known != null) _releaseProvided(known);
        _build(proxy);
      }
      _settle(_provided, segment, row, proxy, entity);
    }

    // What is no longer drawn lets go of what it held.
    _modelled.loose.values.forEach(_releaseModel);
    _shaped.loose.values.forEach(_releaseShape);
    _provided.loose.values.forEach(_releaseProvided);
    _modelled.settled();
    _shaped.settled();
    _provided.settled();
    _loaded.clear();
    _renamed = false;
    _listScene();
  }

  void _followNewModel(_Segment<_Proxy> segment, int row) {
    final entity = segment.archetype.entityAt(row);
    final component = segment.column[row] as ModelComponent;
    final path = component.model;
    final model = path.isEmpty ? null : models.get(path);
    final transform = segment.transforms[row] as TransformComponent;
    final player = model == null
        ? null
        : entity.getComponent<AnimationPlayerComponent>();
    if (model == null) {
      component.bounds.setEmpty();
    } else {
      model.data.bounds.transformInto(gltfToEngine, component.bounds);
    }
    final known = _modelled.loose.remove((transform, ModelComponent));
    if (known != null && known.fits(component, path, model, player)) {
      _settle(_modelled, segment, row, known, entity);
      return;
    }
    final proxy = _Proxy(transform, component, path, model)
      ..carryFrom(known ?? _shaped.loose[(transform, Primitive3DComponent)]);
    if (known != null) _releaseModel(known);
    if (model != null) {
      proxy.lod
        ..info = model.data.lods
        ..reset();
      if (player != null) {
        // Animated: posed every frame, its instances placed by the pose.
        final posed = PosedModel(model);
        proxy
          ..player = player
          ..posed = posed
          ..scratch = PlayerScratch(model.data.nodes.length);
        proxy.instances.addAll(
          scene.addModel(model, Matrix4.identity(), posed: posed, lod: proxy.lod),
        );
      } else {
        for (final instance in scene.addModel(model, Matrix4.identity(), lod: proxy.lod)) {
          proxy.instances.add(instance);
          proxy.locals.add(Matrix4.copy(instance.world));
        }
      }
    }
    _settle(_modelled, segment, row, proxy, entity);
  }

  /// [follower] follows [entity], in [row] of [segment].
  void _settle<T extends _Follower>(
    _Followers<T> kind,
    _Segment<T> segment,
    int row,
    T follower,
    Entity entity,
  ) {
    segment.rows[row] = follower;
    follower
      ..entity = entity
      ..onStatic = segment.isStatic;
    _setStays(follower, _mayStay(follower));
    kind.ask(follower);
    if (_hlodLive && _mayBeMember(follower)) _memberVersion++;
  }

  /// Whether [f] is only looked at when told to: its entity says it stays as
  /// it is ([Static3DComponent]), and it isn't animated or held in a view's
  /// hands.
  bool _mayStay(_Follower f) =>
      f.onStatic &&
      (f is! _Proxy ||
          (f.player == null && f.component.layer == Model3DLayer.world));

  void _setStays(_Follower f, bool stays) {
    if (f.stays == stays) return;
    f
      ..stays = stays
      // Nobody checked for captures meanwhile.
      ..captures = f.transform.captureCount
      ..fresh = false;
    // Staying: its instances join the stills once it has been placed.
    if (!stays) _leaveStills(f);
  }

  void _leaveStills(_Follower f) {
    f.drawn.forEach(scene.stills.remove);
    _lodStills.remove(f);
  }

  /// The scene's lists of what may move, made again from who follows what.
  /// The stills are kept as they are.
  void _listScene() {
    final instances = scene.instances..clear();
    final batches = scene.batches..clear();
    for (final f in _modelled.moving) {
      instances.addAll(f.instances);
    }
    for (final f in _shaped.moving) {
      final instance = f.instance;
      if (instance != null) instances.add(instance);
    }
    for (final f in _provided.moving) {
      instances.addAll(f.instances);
    }
    for (final f in _provided.all) {
      batches.addAll(f.batches);
    }
    batches.addAll(_grass.batches);
  }

  /// The world's water ([Water3DComponent]), where it is in this frame.
  void _extractWaters(World world) {
    final waters = scene.waters..clear();
    final outdoors = this.outdoors;
    if (outdoors == null) return;
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Water3DComponent,
    ])) {
      final transforms = archetype.getColumn(TransformComponent)!;
      final column = archetype.getColumn(Water3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final c = column[row] as Water3DComponent;
        if (!c.visible || !archetype.entityAt(row).isActiveInHierarchy) {
          continue;
        }
        outdoors.place(c, transforms[row] as TransformComponent);
        waters.add(
          c.surface
            ..time = c.before + (c.now - c.before) * _alpha
            ..color = LinearColor.of(c.color)
            ..clarity = c.clarity
            ..foam = c.foam.clamp(0.0, 1.0)
            ..shore = c.shore
            ..ripples = c.ripples.clamp(0.0, 1.0)
            ..roughness = c.roughness.clamp(0.0, 1.0),
        );
      }
    }
  }

  /// Has the static entities that were touched since the last frame
  /// ([Static3DComponent.touch]) looked at again.
  void _readTouches(World world) {
    final touches = world.staticTouches..watched = _watchAll;
    final since = _touchesRead;
    _touchesRead = touches.mark();
    if (since == _touchesRead) return;
    var relist = false;
    void again<T extends _Follower>(_Followers<T> kind, T? f) {
      if (f == null || !f.onStatic) return;
      // Its model is another one: made anew.
      if (f is _Proxy && f.component.model != f.path) _renamed = true;
      final stays = _mayStay(f);
      if (stays != f.stays) {
        _setStays(f, stays);
        relist = true;
      }
      kind.ask(f);
    }

    final remembered = touches.forEachSince(since, (entity) {
      final archetype = entity.archetype;
      if (archetype == null) return;
      final row = entity.archetypeRow;
      again(_modelled, _modelled.at(null, archetype, row));
      again(_shaped, _shaped.at(null, archetype, row));
      for (final provider in providers.all) {
        again(_provided, _provided.at(provider, archetype, row));
      }
    });
    if (!remembered) {
      for (final f in _modelled.all) {
        again(_modelled, f);
      }
      for (final f in _shaped.all) {
        again(_shaped, f);
      }
      for (final f in _provided.all) {
        again(_provided, f);
      }
    }
    if (_renamed) {
      _rebuild(world);
    } else if (relist) {
      _modelled.list();
      _shaped.list();
      _provided.list();
      _listScene();
    }
  }

  /// A texture or a material file arrived: the static shapes and models it
  /// may be for are looked at again, some each frame. Followers come, go and
  /// change places meanwhile, so it is over once a look through all of them,
  /// in one frame, finds none still to ask.
  void _sweepStills() {
    final revision = shapes.revision;
    if (revision != _sweptRevision) {
      _sweptRevision = revision;
      _swept = false;
      // On from where it was, so that arrivals frame after frame still
      // reach the last ones.
      _sweepAsked = true;
    }
    if (_swept) return;
    final shaped = _shaped.all, modelled = _modelled.all;
    final total = shaped.length + modelled.length;
    final fromStart = _sweepAt == 0;
    if (fromStart) _sweepAsked = false;
    var asked = 0;
    while (_sweepAt < total && asked < _sweepPerFrame) {
      final at = _sweepAt++;
      final _Follower f;
      if (at < shaped.length) {
        final shape = shaped[at];
        if (!shape.stays ||
            shape.sweptRevision == revision ||
            shape.revision == revision) {
          continue;
        }
        _shaped.ask(shape);
        f = shape;
      } else {
        final model = modelled[at - shaped.length];
        if (!model.stays ||
            model.sweptRevision == revision ||
            model.component.materials.isEmpty ||
            model.libraryRevision == materials.revision) {
          continue;
        }
        _modelled.ask(model);
        f = model;
      }
      f.sweptRevision = revision;
      _sweepAsked = true;
      asked++;
    }
    if (_sweepAt >= total) {
      _swept = fromStart && !_sweepAsked;
      // Now, not next frame: the list may be longer by then, every frame.
      _sweepAt = 0;
    }
  }

  /// Tells each static entity's [Lod3DComponent] what was seen of it: nobody
  /// followed it since.
  void _tellStills() {
    for (final f in _lodStills) {
      _tellLod(f, f.lodSettings!);
    }
  }

  /// Whatever [f] drew leaves the scene.
  void _release(_Follower f) {
    f.gone = true;
    if (f.stays) _leaveStills(f);
    if (f.member != null) _memberVersion++;
  }

  /// What [proxy]'s instances were drawn with goes back to the library.
  void _releaseModel(_Proxy proxy) {
    _release(proxy);
    for (final instance in proxy.instances) {
      materials.release(instance.material);
    }
  }

  void _releaseProvided(_ProviderProxy proxy) => _release(proxy);

  /// [proxy]'s mesh and material go back to [shapes].
  void _releaseShape(_ShapeProxy proxy) {
    _release(proxy);
    _batches.leave(proxy);
    final mesh = proxy.mesh, instance = proxy.instance;
    if (mesh != null) shapes.release(mesh);
    if (instance != null) shapes.release(instance.material);
    proxy
      ..mesh = null
      ..instance = null;
  }

  /// Lets go of every model, material file and map the world's entities do
  /// not draw with — the switched-off ones' are kept — and of the shapes'
  /// meshes and materials nothing draws: what a level left behind leaves
  /// the GPU. Call once the next level is in the world; whatever is drawn
  /// again later is loaded again. Returns how many models and material
  /// files went.
  (int models, int materials) releaseUnused() {
    final world = this.world();
    _refresh(world);
    final materialPaths = <String>{};
    final modelPaths = _usedModels(world, materials: materialPaths);
    for (final archetype in world.queryArchetypes(const [
      Primitive3DComponent,
    ])) {
      final column = archetype.getColumn(Primitive3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        materialPaths.add((column[row] as Primitive3DComponent).material);
      }
    }
    final gone = (
      models.retainOnly(modelPaths),
      materials.retainOnly(materialPaths),
    );
    shapes.releaseUnused();
    return gone;
  }

  /// The models the world's entities draw with — the switched-off ones'
  /// too — what the kits asked for, what the level will spawn as it plays
  /// ([SceneNeedsRegistry]), and the scene's HLOD proxies; their material
  /// files into [materials].
  Set<String> _usedModels(World world, {Set<String>? materials}) {
    final modelPaths = <String>{};
    final materialPaths = materials ?? <String>{};
    for (final archetype in world.queryArchetypes(const [ModelComponent])) {
      final column = archetype.getColumn(ModelComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final model = column[row] as ModelComponent;
        modelPaths.add(model.model);
        materialPaths.addAll(model.materials.values);
      }
    }
    // What the kits asked for as they built.
    for (final proxy in _provided.all) {
      modelPaths.addAll(proxy.modelsAsked);
      materialPaths.addAll(proxy.materialsAsked);
    }
    // What the level goes on to spawn: its traffic, its crowd.
    final context = world.context;
    needed.addTo(
      context,
      context.sceneNeeds.ofWorld(world),
      modelPaths,
      materialPaths,
    );
    // the scene's HLOD proxies
    for (final archetype in world.queryArchetypes(const [Hlod3DComponent])) {
      final column = archetype.getColumn(Hlod3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final c = column[row] as Hlod3DComponent;
        if (c.model.isNotEmpty) modelPaths.add(c.model);
      }
    }
    return modelPaths;
  }

  int _trimTick = 0;

  /// The world whose origin it follows.
  World? _shiftingWith;

  /// The world moved back by [by]: each shape's instance moved with its
  /// entity before it is next followed (so it stays still and in its
  /// static batch), everything that stays (the batches among it) as it is,
  /// and the batches filed under their new squares — nothing made again.
  /// Models and what kits draw are placed again as they are followed.
  @override
  void onOriginShift(Vector3 by) {
    void back(Matrix4 world) {
      final m = world.storage;
      m[12] -= by.x;
      m[13] -= by.y;
      m[14] -= by.z;
    }

    for (final p in _shaped.moving) {
      final i = p.instance;
      if (i == null) continue;
      back(i.world);
      i.markMoved();
    }
    for (final p in _shaped.all) {
      final pose = p.pose;
      if (pose != null) back(pose);
    }
    scene.shiftOrigin(by);
    for (final p in _modelled.all) {
      if (p.stays && p.placed) back(p.world);
      p.keepMember();
    }
    for (final p in _shaped.all) {
      p.keepMember();
    }
    for (final p in _provided.all) {
      if (!p.stays || !p.placed) continue;
      if (p.batches.isEmpty) {
        back(p.world);
      } else {
        // its copies are placed again
        p.world.setZero();
        _provided.ask(p);
      }
    }
    _batches.shiftOrigin(by, staticBatchCell <= 0 ? 16.0 : staticBatchCell);
    particles?.shiftOrigin(by);
    decals?.shiftOrigin(by);
    _grass.shifted();
  }

  /// About once a second: the models' memory budget kept
  /// ([Graphics3DModels.budgetBytes]).
  void _trimModels(World world) {
    if (++_trimTick < 60) return;
    _trimTick = 0;
    models.trim(_usedModels(world));
  }

  /// Has [proxy]'s provider draw its component (again): placed when next
  /// followed.
  void _build(_ProviderProxy proxy) {
    final provider = proxy.provider, component = proxy.component;
    final entity = proxy.entity!;
    proxy.empty();
    proxy.revision = provider.revisionOfAny(component);
    final out = RenderProviderOutput();
    // Which models and material files it draws with, for [releaseUnused].
    models.asked = proxy.modelsAsked;
    materials.asked = proxy.materialsAsked;
    try {
      provider.buildAny(_providerContext, entity, component, out);
    } on Object catch (error) {
      debugPrint(
        'just_game_engine: ${provider.runtimeType} could not draw '
        '${entity.name ?? entity.id}: $error',
      );
    } finally {
      models.asked = null;
      materials.asked = null;
    }
    for (var k = 0; k < out.meshes.length; k++) {
      final (primitive, material, local, shadows) = out.meshes[k];
      final lod = out.meshLods[k];
      final instance = MeshInstance(primitive, material, Matrix4.zero())
        ..castShadows = shadows
        ..occluder = out.meshOccluders[k];
      // A mesh with levels of its own (a piece of ground): a group of its
      // own, its level picked by its own size on screen.
      if (lod != null) {
        instance.lod = LodGroup(lod.info)
          ..shadowLevelOffset = lod.shadowLevelOffset
          ..cullScreenSize = lod.cullScreenSize;
      }
      proxy.instances.add(instance);
      proxy.meshLods.add(lod);
      proxy.locals.add(local);
    }
    for (var k = 0; k < out.batches.length; k++) {
      final (primitive, material, locals, reach, shadows) = out.batches[k];
      proxy.batches.add(
        InstanceBatch(primitive, material)
          ..maxDistance = reach
          ..castShadows = shadows
          ..lod = out.batchLods[k]
          ..localBounds = out.batchBounds[k]
          ..sway = out.batchSways[k] > 0
              ? out.batchSways[k]
              : _swayOf(proxy),
      );
      proxy.batchLocals.add(locals);
    }
  }

  /// Brings what the kits draw up to date: built again when a provider
  /// says it changed, and placed where its entity is.
  void _followProviders() {
    var rebuilt = false;
    for (final proxy in _provided.all) {
      if (proxy.provider.revisionOfAny(proxy.component) == proxy.revision) {
        continue;
      }
      rebuilt = true;
      if (proxy.stays) _leaveStills(proxy);
      _build(proxy);
      _provided.ask(proxy);
    }
    if (rebuilt) _listScene();
    _provided.each(_watchAll, _followProvider);
  }

  void _followProvider(_ProviderProxy proxy) {
    _syncProvidedLods(proxy);
    _poseOf(proxy, _scratch);
    final moved = !_same(_scratch, proxy.world);
    if (moved) proxy.world.setFrom(_scratch);
    for (var k = 0; k < proxy.instances.length; k++) {
      final instance = proxy.instances[k]..visible = true;
      if (moved) {
        instance.world.setProduct(proxy.world, proxy.locals[k]);
        instance.markMoved();
      }
      _keepStill(proxy, instance, changed: moved);
    }
    for (var k = 0; k < proxy.batches.length; k++) {
      final batch = proxy.batches[k]..visible = true;
      if (moved) batch.setInstances(proxy.placeBatch(k));
    }
  }

  /// How far what [f]'s entity draws leans in the wind.
  static double _swayOf(_Follower f) =>
      f.entity?.getComponent<Sway3DComponent>()?.amount ?? 0;

  /// [instance], of [f], is among the scene's stills when [f] stays; told
  /// when it [changed] its place or its mesh.
  void _keepStill(_Follower f, MeshInstance instance, {required bool changed}) {
    if (!f.stays) return;
    if (changed || !scene.stills.contains(instance)) scene.stills.add(instance);
  }

  /// Shows again what the editor's aids hid for the last view: the next
  /// view may be a plain one, and in the same frame nothing else shows it.
  void _showHidden() {
    for (final instance in _hiddenInstances) {
      instance.visible = true;
    }
    for (final batch in _hiddenBatches) {
      batch.visible = true;
    }
    _hiddenInstances.clear();
    _hiddenBatches.clear();
  }

  /// The editor's aids, for the view being drawn: what it hides, a slice,
  /// the view mode, and the selection's outline. Nothing for a game, or a
  /// plain view.
  void _applyAids() {
    scene.overlays.clear();
    final aids = this.aids;
    if (!_aided || aids == null) {
      renderer
        ..viewMode = Render3DViewMode.lit
        ..clipPlane = null;
      return;
    }
    final slice = aids.sliceY;
    renderer
      ..viewMode = aids.viewMode
      // Up is -Y: nothing where -y is past -slice.
      ..clipPlane = slice == null ? null : (0, -1, 0, -slice);
    final filter = aids.drawFilter;
    // Wholly above the slice: its lowest point (largest Y) above it.
    bool sliced(Aabb3 b) => slice != null && b.max.y < slice;
    void hide(Entity? entity, Iterable<MeshInstance> instances) {
      final shown = entity == null || filter == null || filter(entity);
      for (final instance in instances) {
        if (instance.visible && (!shown || sliced(instance.bounds))) {
          instance.visible = false;
          _hiddenInstances.add(instance);
        }
      }
    }

    for (final p in _modelled.all) {
      hide(p.entity, p.instances);
    }
    for (final p in _shaped.all) {
      final instance = p.instance;
      if (instance != null) hide(p.entity, [instance]);
    }
    for (final p in _provided.all) {
      hide(p.entity, p.instances);
      final entity = p.entity;
      final shown = entity == null || filter == null || filter(entity);
      for (final batch in p.batches) {
        if (batch.visible && (!shown || sliced(batch.bounds))) {
          batch.visible = false;
          _hiddenBatches.add(batch);
        }
      }
    }

    final picked = aids.highlighted?.call();
    if (picked == null) return;
    final selected = Set<Entity>.identity()..addAll(picked);
    if (selected.isEmpty) return;
    final c = aids.highlightColor;
    void outline(Iterable<MeshInstance> instances) {
      for (final instance in instances) {
        if (!instance.visible) continue;
        scene.overlays
          ..add(
            OverlayDraw(
              instance.primitive,
              instance.world,
              color: c,
              skin: instance.skin,
            ),
          )
          // Faint through what stands in front of it.
          ..add(
            OverlayDraw(
              instance.primitive,
              instance.world,
              color: (c.$1, c.$2, c.$3, c.$4 * 0.3),
              xray: true,
              skin: instance.skin,
            ),
          );
      }
    }

    for (final p in _modelled.all) {
      if (selected.contains(p.entity)) outline(p.instances);
    }
    for (final p in _shaped.all) {
      final instance = p.instance;
      if (instance != null && selected.contains(p.entity)) outline([instance]);
    }
    for (final p in _provided.all) {
      if (selected.contains(p.entity)) outline(p.instances);
    }
  }

  /// Brings the shapes' instances up to date.
  void _followShapes() {
    _shaped.each(_watchAll, _followShape);
    shapes.endFrame();
  }

  /// Brings a shape's instance up to date: its mesh when its sizes (or,
  /// for a texture tiled per metre, its entity's scale) changed, its
  /// material when its look did, and where it is.
  void _followShape(_ShapeProxy proxy) {
    final revision = shapes.revision;
    final refresh = proxy.revision != revision;
    proxy.revision = revision;
    final shape = proxy.shape;
    final scale = proxy.transform.scale;
    // Its values against the last frame's: plain numbers, nothing made.
    final sizes = proxy.sizes..begin();
    shape.writeShapeValues(sizes);
    final reshaped = sizes.end();
    final look = proxy.look..begin();
    shape.writeMaterialValues(look);
    var restyled = look.end();
    final overrides = proxy.entity
        ?.getComponent<MaterialOverrides3DComponent>();
    final overridesKey = overrides == null
        ? 0
        : Object.hash(identityHashCode(overrides), overrides.revision);
    if (overridesKey != proxy.overridesKey) {
      proxy.overridesKey = overridesKey;
      restyled = true;
    }
    final layout = shapes.layoutOf(shape);
    var instance = proxy.instance;
    // Whether its mesh, material or place is another one, or it shows now
    // and didn't.
    var changed = false;
    if (reshaped ||
        layout != proxy.layout ||
        (layout == ShapeLayout3D.ownMetres &&
            (scale.x != proxy.sx ||
                scale.y != proxy.sy ||
                scale.z != proxy.sz))) {
      proxy
        ..layout = layout
        ..sx = scale.x
        ..sy = scale.y
        ..sz = scale.z;
      // One mesh for every size where that can be: its size is then in its
      // instance's transform. The mesh it had goes as soon as no other
      // shape draws it.
      final shared = shapes.sharedMeshFor(shape, proxy.size);
      if (shared == null) proxy.size.setValues(1, 1, 1);
      final mesh = shared ?? shapes.meshFor(shape, scale), was = proxy.mesh;
      if (!identical(mesh, was)) {
        if (mesh != null) shapes.hold(mesh);
        if (was != null) shapes.release(was);
        proxy.mesh = mesh;
        changed = true;
      }
      if (mesh != null) {
        if (instance == null) {
          final (made, tint) = _materialOf(shape, overrides);
          shapes.hold(made);
          instance = proxy.instance =
              MeshInstance(mesh, made, Matrix4.zero())
                ..tint = tint
                ..lod = proxy.lod;
          restyled = false;
          if (!proxy.stays) scene.instances.add(instance);
        } else {
          instance.primitive = mesh;
        }
        final metres = layout == ShapeLayout3D.metres;
        if (metres != instance.uvInMetres) {
          instance.uvInMetres = metres;
          changed = true;
        }
      }
    }
    if (instance == null) return;
    if (refresh || restyled) {
      final (made, tint) = _materialOf(shape, overrides);
      final was = instance.material;
      if (!identical(made, was)) {
        shapes
          ..hold(made)
          ..release(was);
        instance.material = made;
        changed = true;
      }
      if (tint != instance.tint) {
        instance.tint = tint;
        changed = true;
      }
    }
    final visible = shape.visible && proxy.mesh != null;
    if (visible != proxy.shown) {
      proxy.shown = visible;
      changed = true;
    }
    instance
      ..visible = visible
      ..castShadows = shape.castShadows
      ..occludesWhileHidden = false;
    _syncLod(proxy);
    final sway = _swayOf(proxy);
    if (sway != instance.sway) {
      instance.sway = sway;
      changed = true;
    }
    _syncShapeOccluder(proxy, instance);
    _poseOf(proxy, _scratch);
    // An occluder box is in its entity's space, not its mesh's.
    instance.occluderWorld?.setFrom(_scratch);
    _scale(_scratch, proxy.size);
    final moved = !_same(_scratch, instance.world);
    if (moved) {
      instance.world.setFrom(_scratch);
      instance.markMoved();
      changed = true;
    }
    if (moved || reshaped || restyled || refresh) {
      proxy.rested = 0;
    } else {
      proxy.rested++;
    }
    if (changed) {
      proxy.altered = true;
      if (proxy.stays && proxy.member != null) _memberVersion++;
    }
    _keepStill(proxy, instance, changed: changed);
  }

  /// [m] of something [size] times as big, each way of its own.
  static void _scale(Matrix4 m, Vector3 size) {
    final s = m.storage;
    for (var i = 0; i < 4; i++) {
      s[i] *= size.x;
      s[4 + i] *= size.y;
      s[8 + i] *= size.z;
    }
  }

  /// [shape]'s material and tint, with [overrides]' values on top: read only
  /// when a material is made, which most frames make none of.
  (GpuMaterial, int?) _materialOf(
    Primitive3DComponent shape,
    MaterialOverrides3DComponent? overrides,
  ) => shapes.tintedFor(
    shape,
    overrides: overrides?.values ?? const <String, Object>{},
  );

  void _follow() => _modelled.each(_watchAll, _followModel);

  void _followModel(_Proxy proxy) {
    final restyled = _applyMaterials(proxy);
    final visible = proxy.component.visible;
    final shadows = proxy.component.castShadows;
    final layer = proxy.component.layer == Model3DLayer.viewmodel
        ? MeshLayer.viewmodel
        : MeshLayer.world;
    final shadowOnly = proxy.component.shadowOnly;
    final posed = proxy.posed;
    final lod = _syncLod(proxy);
    final sway = _swayOf(proxy);
    _syncModelOccluder(proxy);
    if (posed != null) {
      // Sampled and skinned only when its pose changed (an idle or held
      // model does not), placed only when it or its entity moved. Where
      // it stands is known first: its pose's modifiers (IK, a look-at)
      // aim from there.
      _poseOf(proxy, _scratch);
      final moved = !_same(_scratch, proxy.world);
      if (moved) proxy.world.setFrom(_scratch);
      _root
        ..setFrom(proxy.world)
        ..multiply(gltfToEngine);
      // A far (or unseen) character's pose: worked out only as often as
      // its Level of Detail says, its modifiers left out when small.
      final sample = lod == null || lod.samplesAt(_lodTick, proxy.entity.hashCode & 15);
      final reposed =
          sample &&
          samplePlayer(
            proxy.player!,
            posed.model,
            posed.pose,
            proxy.scratch!,
            alpha: _alpha,
            skipUnchanged: true,
            modelRoot: _root,
            modifiers: lod?.modifiersOn ?? true,
          );
      if (reposed) posed.update();
      if (reposed || moved) posed.place(_root);
      for (final instance in proxy.instances) {
        instance
          ..visible = visible
          ..castShadows = shadows
          ..layer = layer
          ..shadowOnly = shadowOnly;
      }
      return;
    }
    _poseOf(proxy, _scratch);
    final moved = !_same(_scratch, proxy.world);
    if (moved) proxy.world.setFrom(_scratch);
    final shown = visible && !shadowOnly;
    for (var i = 0; i < proxy.instances.length; i++) {
      final instance = proxy.instances[i]
        ..visible = visible
        ..castShadows = shadows
        ..layer = layer
        ..shadowOnly = shadowOnly;
      if (moved) {
        instance.world.setProduct(proxy.world, proxy.locals[i]);
        instance.markMoved();
      }
      final swayed = instance.sway != sway;
      if (swayed) instance.sway = sway;
      _keepStill(proxy, instance, changed: moved || swayed);
    }
    if (proxy.stays &&
        proxy.member != null &&
        (moved || restyled || shown != proxy.shown)) {
      _memberVersion++;
    }
    proxy.shown = shown;
  }

  /// Gives [f]'s group its entity's [Lod3DComponent] settings (the
  /// defaults without one), and the component what the renderer last saw;
  /// the component, or null.
  Lod3DComponent? _syncLod(_Follower f) {
    final g = f.lod;
    final c = f.lodSettings = f.entity?.getComponent<Lod3DComponent>();
    if (f.stays) {
      if (c == null) {
        _lodStills.remove(f);
      } else {
        _lodStills.add(f);
      }
    }
    if (c == null) {
      g
        ..bias = 1
        ..forcedLevel = -1
        ..transition = null
        ..cullScreenSize = null
        ..drawDistance = double.infinity
        ..shadowDistance = double.infinity
        ..shadowLevelOffset = 1;
      return null;
    }
    g
      ..bias = c.bias
      ..forcedLevel = c.forceLevel
      ..transition = switch (c.transition) {
        LodTransitionMode.model => null,
        LodTransitionMode.crossFade => LodTransition.crossFade,
        LodTransitionMode.pop => LodTransition.pop,
      }
      ..cullScreenSize = c.cullScreenSize < 0 ? null : c.cullScreenSize
      ..drawDistance = c.drawDistance > 0 ? c.drawDistance : double.infinity
      ..shadowDistance = c.shadowDistance > 0 ? c.shadowDistance : double.infinity
      ..shadowLevelOffset = c.shadowLevelOffset;
    _tellLod(f, c);
    return c;
  }

  /// Tells [c], [f]'s entity's, what the renderer last saw of it.
  void _tellLod(_Follower f, Lod3DComponent c) {
    final g = f.lod;
    c
      ..level = g.level
      ..screenSize = g.screenSize * g.bias * renderer.lod.bias
      // What stays is only gone through where a view looks.
      ..inView = f.stays ? renderer.sees(g) : g.inView
      ..culled = g.culled;
  }

  /// Gives each of [proxy]'s meshes with levels of their own its entity's
  /// [Lod3DComponent] settings: a bias, a level forced, a transition and
  /// distances; a cull size and a shadow offset when the component has
  /// them, else the provider's.
  void _syncProvidedLods(_ProviderProxy proxy) {
    if (proxy.meshLods.isEmpty) return;
    final c = _syncLod(proxy);
    final from = proxy.lod;
    for (var k = 0; k < proxy.instances.length; k++) {
      final provided = proxy.meshLods[k];
      final g = proxy.instances[k].lod;
      if (provided == null || g == null) continue;
      g
        ..bias = from.bias
        ..forcedLevel = from.forcedLevel
        ..transition = from.transition
        ..drawDistance = from.drawDistance
        ..shadowDistance = from.shadowDistance
        ..cullScreenSize = c != null && c.cullScreenSize >= 0
            ? c.cullScreenSize
            : provided.cullScreenSize
        ..shadowLevelOffset = c != null
            ? c.shadowLevelOffset
            : provided.shadowLevelOffset;
    }
  }

  /// Gives a shape's [instance] what it blocks the view with: its own
  /// triangles when it is opaque (as its entity's [Occluder3DComponent]
  /// says otherwise: none, a box), and whether it may be hidden.
  void _syncShapeOccluder(_ShapeProxy proxy, MeshInstance instance) {
    final c = proxy.entity?.getComponent<Occluder3DComponent>();
    final data = instance.material.data;
    instance
      ..occludable = c?.occludable ?? true
      ..occluderWorld = null;
    switch (c?.mode ?? OccluderMode.auto) {
      case OccluderMode.none:
        instance.occluder = null;
      case OccluderMode.box:
        instance
          ..occluder = proxy.boxOf(c!)
          ..occluderWorld = proxy.pose ??= Matrix4.zero()
          ..occluderCullBack = true;
      case OccluderMode.auto || OccluderMode.mesh:
        instance
          ..occluder = data.alphaMode == AlphaMode.opaque ? OccluderMesh.ofPrimitive(instance.primitive) : null
          ..occluderCullBack = !data.doubleSided;
    }
  }

  /// Gives a model's instances what they block the view with, as its
  /// entity's [Occluder3DComponent] says (without one: nothing), and
  /// whether they may be hidden.
  void _syncModelOccluder(_Proxy proxy) {
    final c = proxy.entity?.getComponent<Occluder3DComponent>();
    final mode = c?.mode ?? OccluderMode.auto;
    var first = true;
    for (final instance in proxy.instances) {
      instance
        ..occludable = c?.occludable ?? true
        ..occluderWorld = null
        ..occluderCullBack = true;
      switch (mode) {
        case OccluderMode.none || OccluderMode.auto:
          instance.occluder = null;
        case OccluderMode.box:
          // the box, once, where the entity is
          instance
            ..occluder = first ? proxy.boxOf(c!) : null
            ..occluderWorld = first ? proxy.world : null;
        case OccluderMode.mesh:
          // a skinned part's triangles are where its pose puts them, not its
          // mesh: it blocks nothing
          final opaque = instance.material.data.alphaMode == AlphaMode.opaque;
          instance
            ..occluder = instance.primitive.skin == null && opaque
                ? OccluderMesh.ofPrimitive(instance.primitive, level: c!.level < 0 ? 1 << 20 : c.level)
                : null
            ..occluderCullBack = !instance.material.data.doubleSided;
      }
      first = false;
    }
  }

  /// Frames drawn: what animation LOD counts its rates by.
  int _lodTick = 0;

  /// What [LodSettings3D.debugView] draws each level with: made the first
  /// time it is on (green, yellow, orange, red, purple: finest first).
  void _debugLods() {
    if (!renderer.lod.debugView || renderer.lodDebugMaterials != null) return;
    const colours = [
      (0.2, 0.8, 0.3),
      (0.95, 0.85, 0.2),
      (1.0, 0.5, 0.1),
      (0.9, 0.15, 0.15),
      (0.6, 0.25, 0.85),
    ];
    renderer.lodDebugMaterials = [
      for (final (r, g, b) in colours)
        renderer.uploader.material(Material3DData(baseColor: (r, g, b, 1), metallic: 0, roughness: 0.8)),
    ];
  }

  /// [proxy]'s material files, where its component names them: swapped
  /// in for its own once read — with its entity's [MaterialOverrides3DComponent] on
  /// top — and its own back where they go. Whether any changed.
  bool _applyMaterials(_Proxy proxy) {
    final model = proxy.model;
    if (model == null) return false;
    final wanted = proxy.component.materials;
    final drawn = proxy.wanted;
    if (wanted.isEmpty && drawn.isEmpty) return false;
    final overrides = proxy.entity
        ?.getComponent<MaterialOverrides3DComponent>();
    final overridesKey = overrides == null
        ? 0
        : Object.hash(identityHashCode(overrides), overrides.revision);
    // As last swapped in, compared in place: nothing made while nothing
    // changed.
    if (proxy.libraryRevision == materials.revision &&
        proxy.overridesKey == overridesKey &&
        _sameEntries(wanted, drawn)) {
      return false;
    }
    proxy
      ..libraryRevision = materials.revision
      ..overridesKey = overridesKey;
    drawn
      ..clear()
      ..addAll(wanted);
    final values = overrides?.values ?? const <String, Object>{};
    final named = model.data.materials;
    var changed = false;
    for (final instance in proxy.instances) {
      final index = instance.primitive.material;
      final path = index == null
          ? wanted['*']
          : wanted[index < named.length ? named[index].name : ''] ??
                wanted['#$index'] ??
                wanted['*'];
      final material =
          (path == null ? null : materials.gpuOf(path, overrides: values)) ??
          model.materialOf(instance.primitive);
      final was = instance.material;
      if (identical(material, was)) continue;
      // One made for the entity's own values goes once nothing draws it.
      materials
        ..hold(material)
        ..release(was);
      instance.material = material;
      changed = true;
    }
    return changed;
  }

  static bool _sameEntries(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final MapEntry(:key, :value) in a.entries) {
      if (b[key] != value) return false;
    }
    return true;
  }

  /// Once per fixed update (however many views draw a frame): whose
  /// previous pose was captured in it, so is the update's start.
  void _checkCaptures(World world) {
    final updates = world.updateCount;
    if (updates == _seenUpdates) return;
    _seenUpdates = updates;
    // What stays has no pose to be drawn between.
    for (final f in _modelled.moving) {
      f.check();
    }
    for (final f in _shaped.moving) {
      f.check();
    }
    for (final f in _provided.moving) {
      f.check();
    }
  }

  /// Where [f]'s entity is drawn, into [out]: between its previous pose
  /// and its pose when the previous one is fresh, else where it is.
  void _poseOf(_Follower f, Matrix4 out) {
    if (f.fresh) {
      f.transform.interpolatedToWorldInto(out, _alpha);
    } else {
      f.transform.localToWorldInto(out);
    }
  }

  static bool _same(Matrix4 a, Matrix4 b) {
    final x = a.storage, y = b.storage;
    for (var i = 0; i < 16; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  void _extractLights(World world) {
    final sun = scene.sun;
    // As of the last frame drawn: the sun that says so may come later.
    final night = outdoors == null ? 1.0 : scene.environment.night;
    var suns = 0;
    var count = 0;
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Light3DComponent,
    ])) {
      final transforms = archetype.getColumn(TransformComponent)!;
      final lights = archetype.getColumn(Light3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        if (!archetype.entityAt(row).isActiveInHierarchy) continue;
        final light = lights[row] as Light3DComponent;
        (transforms[row] as TransformComponent).localToWorldInto(_scratch);
        final m = _scratch.storage;
        if (light.kind == Light3DKind.directional) {
          // The first sun wins; the renderer has one.
          if (suns++ > 0) continue;
          sun
            ..enabled = true
            ..color = _sunColor.of(light.color)
            ..intensity = light.intensity;
          sun.direction
            ..setValues(m[8], m[9], m[10])
            ..normalize();
          continue;
        }
        if (count == _lightPool.length) {
          _lightPool.add(Punctual3DLight(kind: Light3DKind.point));
          _lightColors.add(_LinearColor());
        }
        final share = light.byNight ? night : 1.0;
        if (share <= 0.004) continue;
        final color = _lightColors[count].of(light.color);
        final p = _lightPool[count++]
          ..kind = light.kind
          ..color = color
          ..intensity = light.intensity * share
          ..range = light.range > 0 ? light.range : null
          ..innerConeAngle = light.innerConeAngle
          ..outerConeAngle = light.outerConeAngle
          ..castShadows = light.castShadows
          // Lights take the pool's as they come: their shadow maps are
          // known by the component.
          ..shadowKey = light;
        p.position.setValues(m[12], m[13], m[14]);
        p.direction
          ..setValues(m[8], m[9], m[10])
          ..normalize();
      }
    }
    scene.lights
      ..clear()
      ..addAll(_lightPool.take(count));
    // With no lights at all, a default sun keeps models readable.
    if (suns == 0) {
      sun.enabled = count == 0;
      if (count == 0) {
        sun
          ..color = (1.0, 1.0, 1.0)
          ..intensity = 3.0;
        sun.direction
          ..setValues(0.3, 1, 0.5)
          ..normalize();
      }
    }
  }

  // Per renderer: an Environment is mutable, and the engine keeps no state
  // shared across engines.
  final Environment _defaults = Environment();

  // The environment's colours made linear, worked out again only when one
  // changes.
  final _LinearColor _zenith = _LinearColor(),
      _horizon = _LinearColor(),
      _ground = _LinearColor(),
      _ambientSky = _LinearColor(),
      _ambientGround = _LinearColor(),
      _background = _LinearColor(),
      _fogColor = _LinearColor();

  void _extractEnvironment(World world) {
    final environment = _extractAuthored(world);
    final outdoors = this.outdoors;
    if (outdoors != null) {
      _outdoorLight.write(world, scene, environment, outdoors, _alpha);
    }
  }

  EnvironmentComponent? _extractAuthored(World world) {
    final env = scene.environment;
    for (final archetype in world.queryArchetypes(const [
      EnvironmentComponent,
    ])) {
      final column = archetype.getColumn(EnvironmentComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        if (!archetype.entityAt(row).isActiveInHierarchy) continue;
        final c = column[row] as EnvironmentComponent;
        env
          // Off: nothing mirrors the map, and the hemisphere lights the
          // scene (_lightFromMap) while a skybox still shows.
          ..reflections = c.reflections ? c.reflectionStrength : 0
          ..skybox = c.skybox.isNotEmpty
          ..skyboxBlur = c.skyboxBlur
          ..sky = c.sky
          ..zenith = _zenith.of(c.zenith)
          ..horizon = _horizon.of(c.horizon)
          ..ground = _ground.of(c.ground)
          ..ambientSky = _ambientSky.of(c.ambientSky)
          ..ambientGround = _ambientGround.of(c.ambientGround)
          ..exposure = c.exposure
          ..clearColor = _background.of(c.background)
          ..fogColor = _fogColor.of(c.fogColor)
          ..fogDensity = c.fog ? c.fogDensity : 0
          ..fogStart = c.fogStart;
        _updateMap(c);
        _lightFromMap(hemisphere: !c.reflections);
        return c;
      }
    }
    _updateMap(null);
    env
      ..sky = _defaults.sky
      ..zenith = _defaults.zenith
      ..horizon = _defaults.horizon
      ..ground = _defaults.ground
      ..ambientSky = _defaults.ambientSky
      ..ambientGround = _defaults.ambientGround
      ..exposure = _defaults.exposure
      ..clearColor = _defaults.clearColor
      ..fogDensity = 0;
    return null;
  }

  // The environment map: what it was last asked to be built from (a skybox,
  // or the gradient sky's colours), which request that was, and whether
  // this renderer is still in use when it arrives.
  String _mapSkybox = '';
  bool _mapGradient = false;
  (double, double, double)? _mapZenith, _mapHorizon, _mapGround;
  int _mapAsked = 0;
  bool _disposed = false;
  bool _mapFailed = false;

  // The map's own diffuse light, kept while the hemisphere's stands in for
  // it (reflections off, a skybox shown).
  GpuEnvironmentMap? _litMap;
  Float32List? _mapLight;
  bool _hemisphereLit = false;

  /// Lights the scene from the map's own surroundings, or — [hemisphere],
  /// reflections being off — from the two ambient colours, as it would be
  /// with no map: the map's diffuse light is written as the hemisphere's
  /// (exact: a hemisphere is linear in the normal), so the map serves only
  /// as the sky.
  void _lightFromMap({required bool hemisphere}) {
    final env = scene.environment;
    final map = env.map;
    if (map == null) return;
    if (!identical(map, _litMap)) {
      _litMap = map;
      _mapLight = Float32List.fromList(map.sh);
      _hemisphereLit = false;
    }
    if (hemisphere) {
      _writeHemisphere(map.sh, env.ambientSky, env.ambientGround);
    } else if (_hemisphereLit) {
      map.sh.setAll(0, _mapLight!);
    }
    _hemisphereLit = hemisphere;
  }

  /// The shaders' hemisphere light, `mix(ground, sky, 0.5 - 0.5 n.y)`, as
  /// nine spherical-harmonic coefficients into [sh]: only the constant and
  /// the n.y terms.
  static void _writeHemisphere(
    Float32List sh,
    (double, double, double) sky,
    (double, double, double) ground,
  ) {
    // Over the shaders' basis constants for Y00 and Y1-1 (n.y).
    const k0 = 0.5 / 0.282095, k1 = -0.5 / 0.488603;
    sh
      ..fillRange(0, sh.length, 0)
      ..[0] = k0 * (sky.$1 + ground.$1)
      ..[1] = k0 * (sky.$2 + ground.$2)
      ..[2] = k0 * (sky.$3 + ground.$3)
      ..[3] = k1 * (sky.$1 - ground.$1)
      ..[4] = k1 * (sky.$2 - ground.$2)
      ..[5] = k1 * (sky.$3 - ground.$3);
  }

  /// A file changed on disk: the material files and maps, the shapes'
  /// textures and the skybox read from it are read again — what they were
  /// is drawn until they arrive. (A model is read again by
  /// [Graphics3DModels.reload].)
  void reload(String path) {
    materials.reload(path);
    shapes.reloadTexture(path);
    // Built again at the next frame, from the new file.
    if (path.isNotEmpty && path == _mapSkybox) _mapSkybox = '';
  }

  /// Starts building the environment map [c] asks for, when it asks for a
  /// different one: from its skybox, or from the gradient sky. It is built
  /// on another isolate and takes over when it is ready; until then the
  /// hemisphere light stands in.
  void _updateMap(EnvironmentComponent? c) {
    final env = scene.environment;
    final skybox = c == null || !_gpu ? '' : c.skybox;
    // With a sky of air the surroundings are its own (OutdoorLight).
    if (_outdoorLight.ownsMap && skybox.isEmpty) return;
    final gradient = c != null && _gpu && skybox.isEmpty && c.reflections;
    // Asked for as it was: nothing to do, and nothing made to find that out.
    if (skybox == _mapSkybox &&
        gradient == _mapGradient &&
        (!gradient ||
            (env.zenith == _mapZenith &&
                env.horizon == _mapHorizon &&
                env.ground == _mapGround))) {
      return;
    }
    _mapSkybox = skybox;
    _mapGradient = gradient;
    final asked = ++_mapAsked;
    if (skybox.isEmpty && !gradient) {
      env.map = null;
      return;
    }
    final z = _mapZenith = env.zenith;
    final h = _mapHorizon = env.horizon;
    final g = _mapGround = env.ground;
    Future<EnvironmentMapData> build() async {
      if (skybox.isNotEmpty) {
        final image = await compute(
          decodeRadianceHdr,
          await models.read(skybox),
        );
        return EnvironmentMapData.fromEquirect(image);
      }
      return EnvironmentMapData.fromGradient(z, h, g);
    }

    unawaited(
      build().then(
        (data) {
          if (_disposed || asked != _mapAsked) return;
          scene.environment.map = GpuEnvironmentMap.upload(
            renderer.device,
            data,
          );
        },
        onError: (Object error) {
          if (_mapFailed) return;
          _mapFailed = true;
          debugPrint('just_game_engine: no environment map ($skybox): $error');
        },
      ),
    );
  }

  void _drawNote(Canvas canvas, Size size, String reason) {
    if (_noteText != reason) {
      _noteText = reason;
      _note = TextPainter(
        text: TextSpan(
          text: '3D is not available here.\n$reason',
          style: const TextStyle(
            color: Color(0xFFE0E0E0),
            fontSize: 13,
            height: 1.4,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      );
    }
    final note = _note!..layout(maxWidth: math.max(1, size.width - 32));
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: note.width + 24,
      height: note.height + 16,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(6)),
      Paint()..color = const Color(0xCC202024),
    );
    note.paint(canvas, box.topLeft + const Offset(12, 8));
  }

  /// The models drawn, for tests: path → instance count.
  @visibleForTesting
  Map<String, int> get debugInstances => {
    for (final p in _modelled.all) p.path: p.instances.length,
  };

  /// The models drawn, for tests: every instance of every one.
  @visibleForTesting
  List<MeshInstance> get debugModelInstances => [
    for (final p in _modelled.all) ...p.instances,
  ];

  /// The shapes drawn, for tests: each one's instance (null while it has
  /// no triangles).
  @visibleForTesting
  List<MeshInstance?> get debugShapeInstances => [
    for (final p in _shaped.all) p.instance,
  ];

  // What is drawn where, by entity; each entity's followers; the frame it
  // was last brought up to date in.
  final AabbTreeSpatialIndex _spatial = AabbTreeSpatialIndex();
  final Map<Entity, List<_Follower>> _byEntity = Map.identity();
  int _spatialTick = -1;

  /// What is drawn where, by entity: every entity's drawn bounds — its
  /// model (posed), its shape (batched or not), what kits draw for it (a
  /// terrain, a scatter) — in a 3-D spatial index, brought up to date when
  /// asked (at most once a frame). What is near a point, in a box, a sphere
  /// or the view, the nearest: without asking physics.
  AabbTreeSpatialIndex get spatial {
    if (_spatialTick != _lodTick) {
      _spatialTick = _lodTick;
      for (final list in _byEntity.values) {
        list.clear();
      }
      void add(_Follower f) {
        final e = f.entity;
        if (e != null) (_byEntity[e] ??= []).add(f);
      }

      _modelled.all.forEach(add);
      _shaped.all.forEach(add);
      _provided.all.forEach(add);
      _byEntity.removeWhere((_, list) => list.isEmpty);
      _spatial.sync(_byEntity.keys, _drawnBounds);
    }
    return _spatial;
  }

  /// [f]'s instances that are drawn (a shape a static batch draws counts).
  Iterable<MeshInstance> _drawnOf(_Follower f) sync* {
    switch (f) {
      case _Proxy():
        for (final i in f.instances) {
          if (i.visible) yield i;
        }
      case _ShapeProxy():
        final i = f.instance;
        if (i != null && (i.visible || f.batched)) yield i;
      case _ProviderProxy():
        for (final i in f.instances) {
          if (i.visible) yield i;
        }
      default:
    }
  }

  void _drawnBounds(Entity e, Aabb3 out) {
    out.setEmpty();
    for (final f in _byEntity[e] ?? const <_Follower>[]) {
      for (final i in _drawnOf(f)) {
        out.addBox(i.bounds);
      }
      if (f is _ProviderProxy) {
        for (final b in f.batches) {
          if (b.count > 0) out.addBox(b.bounds);
        }
      }
    }
  }

  /// The first entity [ray] meets within [maxDistance], how far, and where:
  /// by its drawn triangles when [precise] (a mesh kept on the CPU; a
  /// skinned model's and what kits draw in batches by their bounds), else
  /// by its bounds. [where] skips entities it says no to.
  ({Entity entity, double distance, Vector3 point})? raycast(
    Ray3D ray, {
    double maxDistance = double.infinity,
    bool precise = true,
    bool Function(Entity entity)? where,
  }) {
    final index = spatial;
    final found = index.raycast(
      ray,
      maxDistance: maxDistance,
      where: where,
      hit: precise ? (e, enter) => _triangleHit(e, ray, enter) : null,
    );
    if (found == null) return null;
    final (entity, t) = found;
    return (
      entity: entity,
      distance: t,
      point: Vector3(
        ray.origin.x + ray.direction.x * t,
        ray.origin.y + ray.direction.y * t,
        ray.origin.z + ray.direction.z * t,
      ),
    );
  }

  /// How far along [ray] it first meets [e]'s triangles, or null.
  double? _triangleHit(Entity e, Ray3D ray, double enter) {
    double? best;
    var any = false;
    final inverse = Matrix4.zero();
    final followers = _byEntity[e] ?? const <_Follower>[];
    for (final instance in [for (final f in followers) ..._drawnOf(f)]) {
      final data = instance.primitive.data;
      if (data == null || instance.skin != null) {
        // no triangles to test: its bounds
        final t = _boxEnter(instance.bounds, ray);
        if (t != null && (best == null || t < best)) best = t;
        any = true;
        continue;
      }
      if (_boxEnter(instance.bounds, ray) == null) continue;
      any = true;
      // the ray in the instance's own space (t is the same: the direction
      // is carried, not normalized)
      inverse.setFrom(instance.world);
      if (inverse.invert() == 0) continue;
      final m = inverse.storage;
      final o = ray.origin, d = ray.direction;
      final ox = m[0] * o.x + m[4] * o.y + m[8] * o.z + m[12];
      final oy = m[1] * o.x + m[5] * o.y + m[9] * o.z + m[13];
      final oz = m[2] * o.x + m[6] * o.y + m[10] * o.z + m[14];
      final dx = m[0] * d.x + m[4] * d.y + m[8] * d.z;
      final dy = m[1] * d.x + m[5] * d.y + m[9] * d.z;
      final dz = m[2] * d.x + m[6] * d.y + m[10] * d.z;
      final v = data.vertices, idx = data.indices;
      for (var k = 0; k + 2 < idx.length; k += 3) {
        final a = idx[k] * kVertexFloats, b = idx[k + 1] * kVertexFloats, c = idx[k + 2] * kVertexFloats;
        // Möller–Trumbore, both faces
        final e1x = v[b] - v[a], e1y = v[b + 1] - v[a + 1], e1z = v[b + 2] - v[a + 2];
        final e2x = v[c] - v[a], e2y = v[c + 1] - v[a + 1], e2z = v[c + 2] - v[a + 2];
        final px = dy * e2z - dz * e2y, py = dz * e2x - dx * e2z, pz = dx * e2y - dy * e2x;
        final det = e1x * px + e1y * py + e1z * pz;
        if (det.abs() < 1e-12) continue;
        final inv = 1 / det;
        final tx = ox - v[a], ty = oy - v[a + 1], tz = oz - v[a + 2];
        final u = (tx * px + ty * py + tz * pz) * inv;
        if (u < 0 || u > 1) continue;
        final qx = ty * e1z - tz * e1y, qy = tz * e1x - tx * e1z, qz = tx * e1y - ty * e1x;
        final w = (dx * qx + dy * qy + dz * qz) * inv;
        if (w < 0 || u + w > 1) continue;
        final t = (e2x * qx + e2y * qy + e2z * qz) * inv;
        if (t >= 0 && (best == null || t < best)) best = t;
      }
    }
    // what kits draw in batches: their bounds
    for (final p in followers.whereType<_ProviderProxy>()) {
      for (final b in p.batches) {
        if (b.count == 0) continue;
        final t = _boxEnter(b.bounds, ray);
        if (t != null && (best == null || t < best)) best = t;
        any = true;
      }
    }
    return any ? best : enter;
  }

  static double? _boxEnter(Aabb3 b, Ray3D ray) {
    var t0 = 0.0, t1 = double.infinity;
    for (var k = 0; k < 3; k++) {
      final o = k == 0 ? ray.origin.x : (k == 1 ? ray.origin.y : ray.origin.z);
      final d = k == 0 ? ray.direction.x : (k == 1 ? ray.direction.y : ray.direction.z);
      final lo = k == 0 ? b.min.x : (k == 1 ? b.min.y : b.min.z);
      final hi = k == 0 ? b.max.x : (k == 1 ? b.max.y : b.max.z);
      if (d.abs() < 1e-12) {
        if (o < lo || o > hi) return null;
        continue;
      }
      var a = (lo - o) / d, c = (hi - o) / d;
      if (a > c) (a, c) = (c, a);
      if (a > t0) t0 = a;
      if (c < t1) t1 = c;
      if (t0 > t1) return null;
    }
    return t0;
  }

  /// The GPU models in use.
  Iterable<GpuModel> get modelsInUse sync* {
    for (final p in _modelled.all) {
      final model = p.path.isEmpty ? null : models.get(p.path);
      if (model != null) yield model;
    }
  }
}

/// The colour (linear) [i]'s material is multiplied by.
(double, double, double) _linearTint(MeshInstance i) => switch (i.tint) {
  null => (1.0, 1.0, 1.0),
  final rgb => LinearColor.of(Color(0xff000000 | rgb)),
};

/// [i]'s look with its tint in it.
Material3DData _lookOf(MeshInstance i) {
  final data = i.material.data;
  if (i.tint == null) return data;
  final (r, g, b) = _linearTint(i);
  final (br, bg, bb, a) = data.baseColor;
  return data.copyWith(baseColor: (br * r, bg * g, bb * b, a));
}

/// One archetype's rows, and what follows each.
final class _Segment<T extends _Follower> {
  _Segment(this.archetype, Type type, this.source)
    : transforms = archetype.getColumn(TransformComponent)!,
      column = archetype.getColumn(type)!,
      isStatic = archetype.types.contains(Static3DComponent);

  final Archetype archetype;

  /// The provider that draws them, or null for models and shapes.
  final Object? source;

  /// The archetype's columns: its own lists, as they stand.
  final List<Component> transforms, column;

  /// Whether its entities say they stay as they are.
  final bool isStatic;

  /// The archetype's version when it was last gone through.
  int version = -1;

  /// The look over the world it was last part of.
  int pass = 0;

  /// By row; null where the entity is switched off.
  final List<T?> rows = [];
}

/// What follows the entities with one kind of drawn component, by
/// archetype: a look over the world goes through those whose rows changed
/// and leaves the others alone.
final class _Followers<T extends _Follower> {
  /// By what draws them (null for models and shapes) and archetype.
  final Map<(Object?, Archetype), _Segment<T>> _segments = {};
  final List<_Segment<T>> _order = [];
  int _pass = 0;

  /// Every one, in the order the world's queries give.
  final List<T> all = [];

  /// Those that may move or change unsaid: followed every frame.
  final List<T> moving = [];

  /// The others to look at this frame: new, touched, or waiting for
  /// something that arrived.
  final List<T> _due = [];

  /// Rows without a follower, as [scan] finds them.
  final List<(_Segment<T>, int)> open = [];

  /// Followers whose row went to another (or whose entity moved to another
  /// archetype), by their transform and what they draw.
  final Map<(TransformComponent, Type), T> loose = {};

  /// A look over the world begins: [scan] every archetype, then [end].
  void begin() {
    _pass++;
    _order.clear();
  }

  /// Goes through [archetype]'s rows if they changed (or [stands] is given:
  /// it says which followers are still right).
  void scan(
    Archetype archetype,
    Type type, {
    Object? source,
    bool Function(T follower)? stands,
  }) {
    final s = _segments[(source, archetype)] ??= _Segment(archetype, type, source);
    s.pass = _pass;
    _order.add(s);
    if (s.version == archetype.version && stands == null) return;
    s.version = archetype.version;
    final rows = s.rows, transforms = s.transforms, column = s.column;
    final n = archetype.length;
    for (var row = n; row < rows.length; row++) {
      _loosen(rows[row]);
    }
    rows.length = n;
    for (var row = 0; row < n; row++) {
      final on = archetype.entityAt(row).isActiveInHierarchy;
      final f = rows[row];
      if (f != null) {
        if (on &&
            identical(f.transform, transforms[row]) &&
            identical(f.part, column[row]) &&
            (stands == null || stands(f))) {
          continue;
        }
        _loosen(f);
        rows[row] = null;
      }
      if (on) open.add((s, row));
    }
  }

  /// Every archetype was scanned: those no longer there let go of theirs.
  void end() => _segments.removeWhere((_, s) {
    if (s.pass == _pass) return false;
    s.rows.forEach(_loosen);
    return true;
  });

  void _loosen(T? f) {
    if (f != null) loose[(f.transform, f.part.componentType)] = f;
  }

  /// Every open row has its follower.
  void settled() {
    open.clear();
    loose.clear();
    list();
  }

  /// Lists them again: some came, went, or stopped staying.
  void list() {
    all.clear();
    moving.clear();
    for (final s in _order) {
      for (final f in s.rows) {
        if (f == null) continue;
        all.add(f);
        if (!f.stays) moving.add(f);
      }
    }
  }

  /// Who follows [row] of [archetype], drawn by [source].
  T? at(Object? source, Archetype archetype, int row) {
    final rows = _segments[(source, archetype)]?.rows;
    return rows == null || row >= rows.length ? null : rows[row];
  }

  /// Has [f] looked at this frame, if it isn't in every one.
  void ask(T f) {
    if (!f.stays || f.asked) return;
    f.asked = true;
    _due.add(f);
  }

  /// Gives [look] those to look at this frame: every one with [whole].
  void each(bool whole, void Function(T f) look) {
    if (whole) {
      all.forEach(look);
      return;
    }
    moving.forEach(look);
    for (final f in _due) {
      if (f.stays && !f.gone) look(f);
    }
  }

  /// This frame's look is over.
  void looked() {
    for (final f in _due) {
      f.asked = false;
    }
    _due.clear();
  }
}

/// Something drawn where an entity's transform is, and whether that
/// transform's previous pose is the last fixed update's start.
abstract class _Follower {
  _Follower(this.transform) : captures = transform.captureCount;

  final TransformComponent transform;

  /// The component it draws.
  Component get part;

  /// Its instances.
  Iterable<MeshInstance> get drawn;

  /// Whether its entity has a [Static3DComponent].
  bool onStatic = false;

  /// Whether it is left alone until it is asked about, its instances among
  /// the scene's stills.
  bool stays = false;

  /// Whether it is to be looked at this frame, though it stays.
  bool asked = false;

  /// The revision of the textures and materials it was last asked about for
  /// ([Graphics3DSceneRenderer._sweepStills]).
  int sweptRevision = -1;

  /// Whether it follows nothing any more.
  bool gone = false;

  /// Whether it was drawn when last looked at.
  bool shown = true;

  /// Its entity's [Lod3DComponent] when last looked at.
  Lod3DComponent? lodSettings;

  /// What it is to HLOD as last worked out, and for which of its instances'
  /// places and materials.
  HlodMember? member;
  double memberCell = 0;
  int memberStamp = 0;
  final List<GpuMaterial> memberLooks = [];

  /// Its instances' places and tints, as a number that changes with them.
  int get stamp {
    var sum = 0;
    for (final i in drawn) {
      sum = (sum * 31 + i.boundsRevision * 7 + (i.tint ?? -1)) & 0x3fffffff;
    }
    return sum;
  }

  /// Whether [member] is still what it is, for cells of [cellSize].
  bool isMember(double cellSize) {
    if (member == null || memberCell != cellSize || memberStamp != stamp) {
      return false;
    }
    var k = 0;
    for (final i in drawn) {
      if (k >= memberLooks.length || !identical(memberLooks[k++], i.material)) {
        return false;
      }
    }
    return k == memberLooks.length;
  }

  /// The world's origin moved: what it is to HLOD, in true coordinates, did
  /// not change with its instances' places. ([was]: their stamp before.)
  void keepMember() {
    if (member != null && stays) memberStamp = stamp;
  }

  /// Its model's (or shape's) levels of detail and culling: its instances
  /// are one group to the renderer.
  final LodGroup lod = LodGroup();

  /// Whose transform it is.
  Entity? entity;

  /// The transform's capture count at the last update seen.
  int captures;

  /// Whether its previous pose was captured in the last update, so it is
  /// drawn between that pose and its pose.
  bool fresh = false;

  OccluderMesh? _box;
  final Vector3 _boxCenter = Vector3.zero(), _boxSize = Vector3.zero();

  /// [c]'s box as an occluder, made again only when its numbers change.
  OccluderMesh boxOf(Occluder3DComponent c) {
    final known = _box;
    if (known != null && _boxCenter == c.center && _boxSize == c.size) return known;
    _boxCenter.setFrom(c.center);
    _boxSize.setFrom(c.size);
    final half = Vector3(c.size.x.abs() / 2, c.size.y.abs() / 2, c.size.z.abs() / 2);
    return _box = OccluderMesh.box(c.center - half, c.center + half);
  }

  /// Learns from [other], an earlier follower of the same transform.
  void carryFrom(_Follower? other) {
    if (other == null) return;
    captures = other.captures;
    fresh = other.fresh;
  }

  /// After an update: whether it captured its previous pose in it.
  void check() {
    final count = transform.captureCount;
    fresh = count != captures;
    captures = count;
  }
}

/// One entity's model in the scene.
final class _Proxy extends _Follower {
  _Proxy(super.transform, this.component, this.path, this.model);

  final ModelComponent component;

  @override
  Component get part => component;

  @override
  Iterable<MeshInstance> get drawn => instances;

  /// The path it was built for; a change means a rebuild.
  final String path;

  /// The model it was built from: null while it loads.
  final GpuModel? model;

  /// Whether it still shows [component] as it would be built now: for the
  /// same path, model and player.
  bool fits(
    ModelComponent component,
    String path,
    GpuModel? model,
    AnimationPlayerComponent? player,
  ) =>
      identical(component, this.component) &&
      path == this.path &&
      identical(model, this.model) &&
      identical(player, this.player);

  /// The entity's transform when last followed; zero forces the first.
  final Matrix4 world = Matrix4.zero();

  /// Whether it has been followed.
  bool get placed => world.storage[15] != 0;
  final List<MeshInstance> instances = [];

  /// The material files last swapped in (empty while it draws its own),
  /// the library's revision then, and its entity's
  /// [MaterialOverrides3DComponent] then (0 for none).
  final Map<String, String> wanted = {};
  int libraryRevision = -1;
  int overridesKey = 0;

  /// Entity space from each instance's primitive.
  final List<Matrix4> locals = [];

  /// An animated model's player, pose and blending scratch.
  AnimationPlayerComponent? player;
  PosedModel? posed;
  PlayerScratch? scratch;
}

/// What a [RenderProvider] drew for one component.
final class _ProviderProxy extends _Follower {
  _ProviderProxy(super.transform, this.component, this.provider);

  final Component component;
  final RenderProvider<Component> provider;

  @override
  Component get part => component;

  @override
  Iterable<MeshInstance> get drawn => instances;

  /// [provider]'s revision of [component] when it was built.
  Object? revision;

  /// The entity's transform when last followed; zero forces the first.
  final Matrix4 world = Matrix4.zero();

  /// Whether it has been followed since it was built.
  bool get placed => world.storage[15] != 0;

  /// Nothing is drawn for it yet.
  void empty() {
    world.setZero();
    instances.clear();
    locals.clear();
    meshLods.clear();
    batches.clear();
    batchLocals.clear();
    _batchWorlds.clear();
    modelsAsked.clear();
    materialsAsked.clear();
  }

  final List<MeshInstance> instances = [];

  /// Entity space from each instance.
  final List<Matrix4> locals = [];

  /// Each instance's levels of its own, as its provider gave them (null:
  /// none).
  final List<ProvidedLod?> meshLods = [];

  final List<InstanceBatch> batches = [];

  /// Entity space from each copy of each batch.
  final List<List<Matrix4>> batchLocals = [];

  // Each batch's copies in the world, made once and written in place.
  final List<List<Matrix4>> _batchWorlds = [];

  /// The models and material files its provider asked for as it built.
  final Set<String> modelsAsked = {};
  final Set<String> materialsAsked = {};

  /// Batch [k]'s copies where [world] puts the entity now.
  List<Matrix4> placeBatch(int k) {
    while (_batchWorlds.length <= k) {
      _batchWorlds.add([]);
    }
    final locals = batchLocals[k], worlds = _batchWorlds[k];
    while (worlds.length < locals.length) {
      worlds.add(Matrix4.zero());
    }
    if (worlds.length > locals.length) worlds.length = locals.length;
    for (var i = 0; i < locals.length; i++) {
      worlds[i].setProduct(world, locals[i]);
    }
    return worlds;
  }
}

/// A view's surface, and the render it last drew in.
final class _Surface {
  _Surface(this.surface, this.drawn);

  final GpuSurface surface;
  int drawn;
}

/// One entity's shape in the scene.
final class _ShapeProxy extends _Follower {
  _ShapeProxy(super.transform, this.shape);

  final Primitive3DComponent shape;

  @override
  Component get part => shape;

  @override
  Iterable<MeshInstance> get drawn => switch (instance) {
    final i? => [i],
    null => const [],
  };

  /// Its instance, once it has a mesh.
  MeshInstance? instance;

  /// Its mesh, null for none (an outline of fewer than three points).
  GpuPrimitive? mesh;

  /// Its entity's [MaterialOverrides3DComponent] as last drawn; 0 for none.
  int overridesKey = 0;

  /// [Graphics3DShapes.revision] when it was last looked at.
  int revision = -1;

  // What its mesh and material were made from.
  final ShapeValues sizes = ShapeValues();
  final ShapeValues look = ShapeValues();
  ShapeLayout3D layout = ShapeLayout3D.natural;
  double sx = 0, sy = 0, sz = 0;

  /// How big its mesh is drawn: its size, for a mesh it shares with shapes
  /// of others; else 1.
  final Vector3 size = Vector3(1, 1, 1);

  /// Where its entity is, for an occluder box of its own; null without.
  Matrix4? pose;

  /// Frames it has stayed as it is: put, sized and coloured.
  int rested = 0;

  /// Whether its place, mesh or material changed since the batches last
  /// looked at it.
  bool altered = true;

  /// The batch it belongs to, and whether that batch's mesh draws it (it
  /// draws itself until the mesh is made).
  _BatchCell? batch;
  bool batched = false;
}

/// Where a batch is: its material, whether it casts shadows, its square.
typedef _CellKey = (GpuMaterial, bool, int, int);

/// One batch: the still shapes of one material in one square of the world,
/// drawn as one mesh.
final class _BatchCell {
  _BatchCell(this.key);

  _CellKey key;

  /// Every shape of it.
  final Set<_ShapeProxy> shapes = {};

  /// Where each shape's indices are in the mesh (those in it): from, count.
  final Map<_ShapeProxy, (int, int)> spans = {};

  /// Whether shapes joined since the mesh was made, and the frame one last
  /// did; whether shapes in it left.
  bool grown = false;
  int grownAt = 0;
  bool cut = false;

  /// The merged mesh's instance; null until it is made (or for none).
  MeshInstance? instance;
}

/// Merges still shapes into batches ([Graphics3DSceneRenderer.staticBatching]):
/// each frame after the shapes follow their entities, shapes still long
/// enough join the batch of their material and square, shapes that moved
/// (or changed) leave theirs, and the shapes in a batch's mesh are hidden
/// (the mesh draws them).
///
/// A shape leaving takes its triangles out of the mesh at once: the mesh's
/// indices are written again, its vertices kept. A shape joining draws
/// itself until the mesh is made again, which waits until nothing has
/// joined for a while, and a frame makes only so much: things put down one
/// after another don't have it made each time.
final class _StaticBatcher {
  final Map<_CellKey, _BatchCell> cells = {};

  /// Those whose shapes and mesh differ.
  final Set<_BatchCell> _due = {};

  /// Frames a mesh waits, once made, after a shape joined.
  static const int _settleFrames = 30;

  /// Vertices merged a frame, about.
  static const int _verticesPerFrame = 24000;

  /// Whether it was on last frame, and with squares of which side.
  double _size = 0;

  /// Bumped whenever a batch is made, changed or let go: what HLOD watches.
  int version = 0;

  /// How many shapes the meshes draw.
  int members = 0;

  /// White materials, one for each kind of untextured surface: shapes that
  /// differ only in colour share one in a batch, their colours in its
  /// vertices.
  final Map<Object, GpuMaterial> _white = {};
  final Set<GpuMaterial> _whites = Set.identity();

  /// What [material] is batched under: a shared white one when it has no
  /// texture (its colour then goes in the vertices), else itself.
  GpuMaterial _shared(GpuMaterial material, Graphics3DSceneRenderer r) {
    final d = material.data;
    if (d.baseColorTexture != null ||
        d.metallicRoughnessTexture != null ||
        d.normalTexture != null ||
        d.occlusionTexture != null ||
        d.emissiveTexture != null ||
        d.layered ||
        d.alphaMode == AlphaMode.mask) {
      return material;
    }
    final key = (
      d.metallic,
      d.roughness,
      d.emissive,
      d.emissiveStrength,
      d.alphaMode,
      d.doubleSided,
      d.unlit,
      d.uvMode,
      d.glowsAtNight,
    );
    final known = _white[key];
    if (known != null) return known;
    final made = _white[key] = r.renderer.uploader.material(
      Material3DData(
        name: 'batch',
        metallic: d.metallic,
        roughness: d.roughness,
        emissive: d.emissive,
        emissiveStrength: d.emissiveStrength,
        alphaMode: d.alphaMode,
        alphaCutoff: d.alphaCutoff,
        doubleSided: d.doubleSided,
        unlit: d.unlit,
        uvMode: d.uvMode,
        glowsAtNight: d.glowsAtNight,
      ),
    );
    _whites.add(made);
    return made;
  }

  /// The world moved back by [by], and each batch's instance with it: filed
  /// under its square ([size] metres) now — when [by] is whole squares;
  /// otherwise its shapes are filed anew.
  void shiftOrigin(Vector3 by, double size) {
    final dx = by.x / size, dz = by.z / size;
    if (dx != dx.roundToDouble() || dz != dz.roundToDouble()) {
      _size = 0;
      return;
    }
    final moved = cells.values.toList();
    cells.clear();
    for (final cell in moved) {
      final (material, shadows, cx, cz) = cell.key;
      cell.key = (material, shadows, cx - dx.round(), cz - dz.round());
      cells[cell.key] = cell;
    }
  }

  void update(Graphics3DSceneRenderer r) {
    if (!r.staticBatching) {
      if (cells.isNotEmpty) clear(r);
      _size = 0;
      return;
    }
    final size = r.staticBatchCell <= 0 ? 16.0 : r.staticBatchCell;
    // Just turned on, or its squares are others: everything is filed.
    final whole = size != _size;
    _size = size;
    r._shaped.each(whole || r._watchAll, (p) => _file(p, r, size));
    if (_due.isNotEmpty) _makeDue(r);
  }

  final Vector3 _centre = Vector3.zero();

  /// Puts [p], just followed, in the batch it belongs in now, if any.
  void _file(_ShapeProxy p, Graphics3DSceneRenderer r, double size) {
    final i = p.instance;
    _CellKey? key;
    if (i != null &&
        (p.stays || p.rested >= r.staticBatchFrames) &&
        p.instance?.sway == 0 &&
        p.shown &&
        !i.shadowOnly &&
        i.layer == MeshLayer.world &&
        i.primitive.data != null &&
        i.material.data.alphaMode != AlphaMode.blend &&
        // a shape told how to block (or not to) keeps its own occluder
        (p.entity?.getComponent<Occluder3DComponent>()?.mode ?? OccluderMode.auto) == OccluderMode.auto) {
      i.bounds.centerInto(_centre);
      key = (_shared(i.material, r), i.castShadows, (_centre.x / size).floor(), (_centre.z / size).floor());
    }
    final was = p.batch;
    if (was != null && (p.altered || key == null || was.key != key)) leave(p);
    p.altered = false;
    if (key != null && p.batch == null) {
      final cell = cells.putIfAbsent(key, () => _BatchCell(key!));
      cell
        ..shapes.add(p)
        ..grown = true
        ..grownAt = r._lodTick;
      p.batch = cell;
      _due.add(cell);
    }
    if (p.batched) _hide(p);
  }

  /// The mesh draws [p]; it still blocks with its own shape (a wall's
  /// twelve triangles, not the batch's many).
  void _hide(_ShapeProxy p) => p.instance
    ?..visible = false
    ..occludesWhileHidden = true;

  /// [p] draws itself, or nothing any more.
  void leave(_ShapeProxy p) {
    final cell = p.batch;
    if (cell == null) return;
    p.batch = null;
    cell.shapes.remove(p);
    if (p.batched) {
      p.batched = false;
      members--;
      cell
        ..spans.remove(p)
        ..cut = true;
    }
    _due.add(cell);
  }

  void _makeDue(Graphics3DSceneRenderer r) {
    var budget = _verticesPerFrame;
    for (final cell in _due.toList()) {
      if (cell.shapes.isEmpty) {
        _due.remove(cell);
        if (identical(cells[cell.key], cell)) cells.remove(cell.key);
        final i = cell.instance;
        if (i != null) r.scene.stills.remove(i);
        cell.instance = null;
        version++;
        continue;
      }
      final waits =
          cell.instance != null && r._lodTick - cell.grownAt < _settleFrames;
      if (cell.grown && !waits && budget > 0) {
        budget -= _make(cell, r);
      } else if (cell.cut) {
        _cut(cell, r);
      }
      if (!cell.grown) _due.remove(cell);
    }
  }

  /// [cell]'s mesh without the shapes that left it: the same vertices.
  void _cut(_BatchCell cell, Graphics3DSceneRenderer r) {
    cell.cut = false;
    version++;
    final instance = cell.instance!;
    final old = instance.primitive.data!.indices;
    var count = 0;
    for (final (_, n) in cell.spans.values) {
      count += n;
    }
    final indices = Uint32List(count);
    var to = 0;
    for (final p in cell.spans.keys.toList()) {
      final (from, n) = cell.spans[p]!;
      indices.setRange(to, to + n, old, from);
      cell.spans[p] = (to, n);
      to += n;
    }
    instance
      ..visible = count > 0
      ..primitive = r.renderer.uploader.withIndices(instance.primitive, indices);
    r.scene.stills.changed(instance);
  }

  /// [cell]'s shapes as one mesh, in world space: positions, normals and
  /// tangents turned by each one's transform (a mirrored one's triangles
  /// turned round), its texture coordinates and colours as they were. How
  /// many vertices that was.
  int _make(_BatchCell cell, Graphics3DSceneRenderer r) {
    cell
      ..grown = false
      ..cut = false
      ..spans.clear();
    version++;
    var vertexCount = 0, indexCount = 0;
    var tangents = true;
    for (final p in cell.shapes) {
      final d = p.instance!.primitive.data!;
      vertexCount += d.vertexCount;
      indexCount += d.indices.length;
      tangents = tangents && d.hasTangents;
    }
    final vertices = Float32List(vertexCount * kVertexFloats);
    final indices = Uint32List(indexCount);
    final tinted = _whites.contains(cell.key.$1);
    final bounds = Aabb3()..setEmpty();
    var vo = 0, io = 0;
    final m = Matrix4.zero(), n = Matrix4.zero();
    for (final p in cell.shapes) {
      final instance = p.instance!;
      final d = instance.primitive.data!;
      m.setFrom(instance.world);
      // normals by the inverse transpose
      n.setFrom(m);
      n.invert();
      n.transpose();
      final ms = m.storage, ns = n.storage;
      final mirrored = m.determinant() < 0;
      final base = vo;
      // its colour, when the batch draws it with a shared white material
      final own = tinted ? instance.material.data.baseColor : (1.0, 1.0, 1.0, 1.0);
      final (tr, tg, tb) = _linearTint(instance);
      final tint = (own.$1 * tr, own.$2 * tg, own.$3 * tb, own.$4);
      // its texture coordinates, when they are worked out as it is drawn
      final metres = instance.uvInMetres;
      final lx = metres ? math.sqrt(ms[0] * ms[0] + ms[1] * ms[1] + ms[2] * ms[2]) : 1.0;
      final ly = metres ? math.sqrt(ms[4] * ms[4] + ms[5] * ms[5] + ms[6] * ms[6]) : 1.0;
      final lz = metres ? math.sqrt(ms[8] * ms[8] + ms[9] * ms[9] + ms[10] * ms[10]) : 1.0;
      final src = d.vertices;
      for (var v = 0; v < d.vertexCount; v++) {
        final si = v * kVertexFloats, di = vo * kVertexFloats;
        final x = src[si], y = src[si + 1], z = src[si + 2];
        final wx = ms[0] * x + ms[4] * y + ms[8] * z + ms[12];
        final wy = ms[1] * x + ms[5] * y + ms[9] * z + ms[13];
        final wz = ms[2] * x + ms[6] * y + ms[10] * z + ms[14];
        vertices
          ..[di] = wx
          ..[di + 1] = wy
          ..[di + 2] = wz;
        bounds.addXYZ(wx, wy, wz);
        final nx = src[si + 3], ny = src[si + 4], nz = src[si + 5];
        var ax = ns[0] * nx + ns[4] * ny + ns[8] * nz;
        var ay = ns[1] * nx + ns[5] * ny + ns[9] * nz;
        var az = ns[2] * nx + ns[6] * ny + ns[10] * nz;
        var l = math.sqrt(ax * ax + ay * ay + az * az);
        if (l > 0) {
          ax /= l;
          ay /= l;
          az /= l;
        }
        vertices
          ..[di + 3] = ax
          ..[di + 4] = ay
          ..[di + 5] = az;
        final tx = src[si + 6], ty = src[si + 7], tz = src[si + 8];
        var bx = ms[0] * tx + ms[4] * ty + ms[8] * tz;
        var by = ms[1] * tx + ms[5] * ty + ms[9] * tz;
        var bz = ms[2] * tx + ms[6] * ty + ms[10] * tz;
        l = math.sqrt(bx * bx + by * by + bz * bz);
        if (l > 0) {
          bx /= l;
          by /= l;
          bz /= l;
        }
        vertices
          ..[di + 6] = bx
          ..[di + 7] = by
          ..[di + 8] = bz
          ..[di + 9] = mirrored ? -src[si + 9] : src[si + 9];
        var u = src[si + 10], w = src[si + 11];
        if (metres) {
          // as instance.glsl's instance_uv
          if (ny.abs() >= 0.9) {
            u = ny < 0 ? x * lx : -x * lx;
            w = -z * lz;
          } else {
            u = z * lz * nx - x * lx * nz;
            w = y * ly;
          }
        }
        vertices
          ..[di + 10] = u
          ..[di + 11] = w
          ..[di + 12] = src[si + 12] * tint.$1
          ..[di + 13] = src[si + 13] * tint.$2
          ..[di + 14] = src[si + 14] * tint.$3
          ..[di + 15] = src[si + 15] * tint.$4;
        vo++;
      }
      final idx = d.indices;
      final from = io;
      for (var t = 0; t + 2 < idx.length; t += 3) {
        indices[io] = base + idx[t];
        // a mirror turns the winding round: turn it back
        indices[io + 1] = base + (mirrored ? idx[t + 2] : idx[t + 1]);
        indices[io + 2] = base + (mirrored ? idx[t + 1] : idx[t + 2]);
        io += 3;
      }
      cell.spans[p] = (from, io - from);
      if (!p.batched) {
        p.batched = true;
        members++;
      }
      _hide(p);
    }
    final primitive = r.renderer.uploader.uploadPrimitive(
      PrimitiveData(
        vertices: vertices,
        indices: indices,
        material: 0,
        bounds: bounds,
        hasTangents: tangents,
      ),
    );
    final (material, shadows, _, _) = cell.key;
    final instance = cell.instance ??= MeshInstance(primitive, material, Matrix4.identity())..lod = LodGroup();
    // its shapes block each with its own: none here
    instance
      ..primitive = primitive
      ..visible = true
      ..castShadows = shadows
      ..occluder = null
      // the vertices are where the world is now, whatever it moved since
      ..world.setIdentity()
      ..markMoved();
    r.scene.stills.add(instance);
    return vertexCount;
  }

  /// Every batch gone: each shape draws on its own again.
  void clear(Graphics3DSceneRenderer r) {
    for (final cell in cells.values) {
      for (final p in cell.shapes) {
        p
          ..batch = null
          ..batched = false;
        p.instance
          ?..visible = p.shown
          ..occludesWhileHidden = false;
      }
      final i = cell.instance;
      if (i != null) r.scene.stills.remove(i);
    }
    version++;
    cells.clear();
    _due.clear();
    members = 0;
  }
}

/// An sRGB colour as linear RGB, worked out again only when the colour
/// changes.
final class _LinearColor {
  double _r = -1, _g = -1, _b = -1;
  (double, double, double) _value = (0, 0, 0);

  /// [c] as linear RGB.
  (double, double, double) of(Color c) {
    if (c.r != _r || c.g != _g || c.b != _b) {
      _r = c.r;
      _g = c.g;
      _b = c.b;
      _value = (_toLinear(_r), _toLinear(_g), _toLinear(_b));
    }
    return _value;
  }
}

double _toLinear(double v) =>
    v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
