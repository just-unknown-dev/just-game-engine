import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:just_dart/just_dart.dart' show Aabb3, Matrix4, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show DecalFile;
import 'package:just_graphics_engine/assets.dart'
    show
        AlphaMode,
        Material3DData,
        PrimitiveData,
        VertexOffsets,
        kSkinFloats,
        kVertexFloats;
import 'package:just_graphics_engine/gpu.dart' show GpuSampler, GpuTexture;
import 'package:just_graphics_engine/renderer.dart'
    show
        GpuMaterial,
        MeshInstance,
        ModelUploader,
        ProjectedDecal3D,
        Render3DScene;

import '../../../ecs/ecs.dart';
import '../../../memory/memory.dart';
import '../model_components.dart' show AnimationPlayerComponent;
import 'decal_cutter.dart';
import 'decal_files_3d.dart';

/// How many decals a device keeps, and how: what it can afford to draw.
final class DecalQuality3D {
  /// Keeping at most [maxDecals] laid by game code (those a scene places
  /// are always kept); [projected] draws the files that ask for it
  /// projected ([DecalFile.projected]).
  const DecalQuality3D({required this.maxDecals, this.projected = false});

  /// Lower-end phones and the web.
  static const low = DecalQuality3D(maxDecals: 64);

  /// Most phones.
  static const medium = DecalQuality3D(maxDecals: 200);

  /// Desktops and consoles: projected decals too.
  static const high = DecalQuality3D(maxDecals: 600, projected: true);

  /// [medium] on Android, iOS and the web, [high] elsewhere.
  static DecalQuality3D forPlatform() {
    if (kIsWeb) return medium;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => medium,
      _ => high,
    };
  }

  /// The most decals game code's are kept to; past it the oldest fade out.
  final int maxDecals;

  /// Whether decal files that ask to be projected are: drawn onto what is
  /// in their boxes each frame, read from the scene's depth (drawn again
  /// for them: a pass of about as many draw calls as the opaque meshes
  /// behind them). Off, they are cut as any other.
  final bool projected;
}

/// Finds the drawn surfaces whose world bounds meet a box, with the entity
/// each belongs to: what decals are cut from. The scene renderer gives one.
typedef DecalSurfaces3D =
    void Function(
      Aabb3 box,
      void Function(MeshInstance instance, Entity? entity) visit,
    );

/// A decal laid by [Decals3D.place]: [remove] it, or let it fade by itself.
final class Decal3D {
  Decal3D._(
    this.path,
    this._at,
    this._normal,
    this._turn,
    this.scale,
    this.permanent,
    this._depth,
  );

  /// The decal file.
  final String path;

  /// Its size: 1 as its file says.
  final double scale;

  /// Whether it stays until removed: one a scene placed.
  final bool permanent;

  final Vector3 _at;
  final Vector3 _normal;
  final double? _turn;
  final double? _depth;
  DecalData3D? _data;
  final List<_Part> _parts = [];
  double _age = 0;
  double _waited = 0;
  double _dying = -1;
  int _level = -1;
  bool _laid = false;
  bool _gone = false;
  double _width = 0, _height = 0;
  ProjectedDecal3D? _projected;

  /// Seconds since it was laid.
  double get age => _age;

  /// How wide it was laid, metres (its size, times [scale]); 0 until it is
  /// laid.
  double get width => _width;

  /// How tall it was laid, metres; 0 until it is laid.
  double get height => _height;

  /// Whether it is laid (or waiting to be) and not gone.
  bool get isAlive => !_gone;

  /// Whether it has been cut onto what it lies on (a frame after it is
  /// placed, once its file is read).
  bool get isLaid => _laid && !_gone;

  /// Whether it is drawn projected onto what is in its box
  /// ([DecalFile.projected]) rather than cut from what it lies on.
  bool get isProjected => _projected != null && !_gone;

  /// How many surfaces it was cut onto (none when [isProjected]).
  int get surfaces => _parts.length;

  /// Triangles it was cut into.
  int get triangles {
    var n = 0;
    for (final p in _parts) {
      n += p.indices.length ~/ 3;
    }
    return n;
  }
}

/// Decals (`*.decal.json`) laid on the 3-D world: bullet holes, scorches,
/// cracks game code places where something happened ([place]), and marks a
/// `Decal3DComponent` keeps in a scene.
///
/// A decal is cut from the triangles of every drawn surface its box meets
/// (once, on the CPU, when the next frame is drawn) and drawn by the lit
/// shader: lit, shadowed and fogged as the surface is. Decals on what stays
/// put are merged into a few meshes per material — a draw call for every
/// [chunkSize] of them; those on something moving (a dynamic or kinematic
/// body, an animated model) ride along with it, a mesh per thing. Meshes are
/// built again only when a decal is laid or goes, or a fade moves a step
/// (eight steps a fade): nothing is uploaded on most frames.
///
/// On a skinned body (a character) a decal is cut where its pose has it
/// and skinned with it, bending as it bends.
///
/// A file that asks to be projected ([DecalFile.projected]) is, where
/// [quality] allows (desktops) and nothing moving is in its box: drawn onto
/// whatever is in its box each frame, read from the scene's depth — on
/// terrain and instance batches too, with nothing cut — all of them in one
/// call ([Render3DScene.projectedDecals]).
///
/// [quality] caps the decals game code lays: past it, the oldest fade out.
final class Decals3D {
  /// Decals read from [files], uploaded with [uploader], the built-in ones
  /// drawn with [textures] (colour, metal-rough, normal; null where nothing
  /// is drawn).
  Decals3D({
    required this.files,
    required this.uploader,
    this.textures,
    DecalQuality3D? quality,
    int seed = 0x51ED,
  }) : quality = quality ?? DecalQuality3D.forPlatform(),
       _random = math.Random(seed);

  /// Where decal files are read.
  final DecalFiles3D files;

  /// Uploads the decals' meshes and makes their materials.
  final ModelUploader uploader;

  /// The built-in decals' textures, made the first time asked.
  final (GpuTexture, GpuTexture, GpuTexture) Function()? textures;

  /// What is kept.
  DecalQuality3D quality;

  /// The world decals look for moving things in (the system sets it).
  World? world;

  /// Decals sharing a mesh (a draw call) on what stays put.
  static const int chunkSize = 48;

  /// The world moved back by [by] (its floating origin shifted): decals on
  /// what stays put — cut in world space — moved with it and their meshes
  /// made again; projected ones' boxes moved; those still waiting to be
  /// laid, their spot. Decals on moving things ride them.
  void shiftOrigin(Vector3 by) {
    for (final d in [..._decals, ..._pending]) {
      d._at.sub(by);
      final projected = d._projected;
      if (projected != null) {
        final box = Matrix4.copy(projected.box);
        final m = box.storage;
        m[12] -= by.x;
        m[13] -= by.y;
        m[14] -= by.z;
        projected.setBox(box);
      }
    }
    for (final group in _groups.values) {
      if (group.source != null) continue;
      for (final chunk in group.chunks) {
        for (final part in chunk.parts) {
          final v = part.vertices;
          for (var o = _position; o + 2 < v.length; o += kVertexFloats) {
            v[o] -= by.x;
            v[o + 1] -= by.y;
            v[o + 2] -= by.z;
          }
        }
        chunk.dirty = true;
      }
    }
  }

  /// Seconds an evicted decal takes to fade.
  static const double evictFade = 0.35;

  /// Seconds a decal waits for its file before it is dropped.
  static const double maxWait = 0.5;

  math.Random _random;
  final List<Decal3D> _decals = [];
  final List<Decal3D> _pending = [];
  final Map<(MeshInstance?, String), _Group> _groups = {};
  final Map<String, GpuMaterial?> _materials = {};
  final Set<String> _loadingMaterials = {};
  final DecalCutter _cutter = DecalCutter();
  final DecalGeometry _geometry = DecalGeometry();
  final Matrix4 _toLocal = Matrix4.identity();
  final Set<MeshInstance> _drawn = Set.identity();
  int _rebuilt = 0;

  /// Decals alive (laid or waiting).
  int get liveDecals => _decals.length;

  /// Meshes (draw calls) the decals were drawn with last frame.
  int get meshes {
    var n = 0;
    for (final g in _groups.values) {
      for (final c in g.chunks) {
        if (c.instance != null && c.parts.isNotEmpty) n++;
      }
    }
    return n;
  }

  /// Decal meshes built since the decals were made (a measure of upload
  /// work).
  int get rebuilds => _rebuilt;

  /// Decals alive drawn projected ([Decal3D.isProjected]).
  int get projectedDecals {
    var n = 0;
    for (final d in _decals) {
      if (d._projected != null) n++;
    }
    return n;
  }

  /// The decals alive.
  Iterable<Decal3D> get decals => _decals;

  /// Lays the decal at [path] where [at] is, facing out along [normal] —
  /// the surface's, as a hit gives it — turned [turn] radians about it (at
  /// random within its file's rotation when null), [scale] times its size.
  /// It is cut onto what it lies on when the next frame is drawn.
  ///
  /// [depth] (metres) reaches that far through instead of the file's
  /// depth times [scale].
  ///
  /// With [permanent], it stays until removed and never counts against
  /// [quality]: one a scene places.
  Decal3D place(
    String path, {
    required Vector3 at,
    required Vector3 normal,
    double? turn,
    double scale = 1,
    double? depth,
    bool permanent = false,
  }) {
    final d = Decal3D._(
      path,
      Vector3.copy(at),
      Vector3.copy(normal),
      turn,
      scale,
      permanent,
      depth,
    );
    _decals.add(d);
    _pending.add(d);
    if (!permanent) _cap();
    return d;
  }

  /// Takes [decal] away at once.
  void remove(Decal3D decal) {
    if (decal._gone) return;
    decal._gone = true;
    _decals.remove(decal);
    _pending.remove(decal);
    for (final p in decal._parts) {
      p.chunk?.parts.remove(p);
      p.chunk?.dirty = true;
    }
    decal._parts.clear();
  }

  /// Takes every decal away. With [seed], the random sizes, turns and
  /// variants of the decals laid next start again from it: an editor
  /// laying the same decals again after an edit lays them as they were.
  void clear({int? seed}) {
    for (final d in List.of(_decals)) {
      remove(d);
    }
    _groups.clear();
    if (seed != null) _random = math.Random(seed);
  }

  void _cap() {
    var count = 0;
    for (final d in _decals) {
      if (!d.permanent && d._dying < 0) count++;
    }
    for (final d in _decals) {
      if (count <= quality.maxDecals) break;
      if (d.permanent || d._dying >= 0) continue;
      d._dying = 0;
      count--;
    }
  }

  /// Ages the decals [dt] seconds: what the system does each step.
  void step(double dt) {
    for (var i = _decals.length - 1; i >= 0; i--) {
      final d = _decals[i];
      d._age += dt;
      if (!d._laid) {
        d._waited += dt;
        final data = d._data ?? files.dataOf(d.path);
        if (data == null &&
            (files.errorOf(d.path) != null || d._waited > maxWait)) {
          remove(d);
        }
        continue;
      }
      if (d._dying >= 0) d._dying += dt;
      final alpha = _alphaOf(d);
      if (alpha <= 0 && (d._dying >= 0 || _expired(d))) {
        remove(d);
        continue;
      }
      final level = (alpha * 8).ceil().clamp(0, 8);
      if (level != d._level) {
        d._level = level;
        for (final p in d._parts) {
          p.chunk?.dirty = true;
        }
      }
    }
  }

  bool _expired(Decal3D d) {
    final life = d._data?.file.lifetime ?? 0;
    return !d.permanent && life > 0 && d._age >= life;
  }

  double _alphaOf(Decal3D d) {
    final f = d._data?.file;
    if (f == null) return 0;
    var a = 1.0;
    // A scene's decal is there as the scene is, and as it is laid again
    // when its entity moves: it does not fade in.
    if (!d.permanent && f.fadeIn > 0 && d._age < f.fadeIn) {
      a = d._age / f.fadeIn;
    }
    if (!d.permanent && f.lifetime > 0) {
      final left = f.lifetime - d._age;
      if (left <= 0) return 0;
      if (f.fadeOut > 0 && left < f.fadeOut) a *= left / f.fadeOut;
    }
    if (d._dying >= 0) a *= math.max(0.0, 1 - d._dying / evictFade);
    return a.clamp(0.0, 1.0);
  }

  // ── Drawing

  /// Cuts the decals waiting onto [surfaces], builds the meshes that
  /// changed, keeps those on moving things on them, and puts every decal
  /// mesh in [scene]'s decals: what the scene renderer does once a frame.
  void writeScene(Render3DScene scene, DecalSurfaces3D surfaces) {
    if (_pending.isNotEmpty) _layPending(surfaces);
    // Only what decals move with is looked for: most scenes have none, and
    // a big one's every instance is a lot to go through each frame.
    _drawn.clear();
    if (_groups.values.any((g) => g.source != null)) _drawn.addAll(scene.instances);
    final out = scene.decals..clear();
    final emptied = <(MeshInstance?, String)>[];
    for (final MapEntry(key: key, value: group) in _groups.entries) {
      final source = group.source;
      if (source != null &&
          !_drawn.contains(source) &&
          !scene.stills.contains(source)) {
        // What they lay on is gone: so are they.
        for (final c in group.chunks) {
          for (final p in List.of(c.parts)) {
            final d = p.decal;
            if (!d._gone) remove(d);
          }
        }
        emptied.add(key);
        continue;
      }
      group.chunks.removeWhere((c) => c.parts.isEmpty && !c.dirty);
      for (final c in group.chunks) {
        if (c.dirty) _build(group, c);
        final instance = c.instance;
        if (instance == null || c.parts.isEmpty) continue;
        if (source != null) instance.setWorld(source.world);
        out.add(instance);
      }
      if (group.chunks.isEmpty) emptied.add(key);
    }
    for (final k in emptied) {
      _groups.remove(k);
    }
    // Projected ones, fading as they go.
    final projected = scene.projectedDecals..clear();
    for (final d in _decals) {
      final p = d._projected;
      if (p == null || !d._laid) continue;
      final alpha = _alphaOf(d);
      if (alpha <= 0) continue;
      p.opacity = d._data!.file.opacity * alpha;
      projected.add(p);
    }
  }

  void _layPending(DecalSurfaces3D surfaces) {
    for (var i = 0; i < _pending.length; i++) {
      final d = _pending[i];
      if (d._gone) {
        _pending.removeAt(i--);
        continue;
      }
      final data = d._data ??= files.dataOf(d.path);
      if (data == null) continue;
      final material = _materialFor(data);
      if (material == null) {
        if (_materialFailed(data)) {
          remove(d);
          i--;
        }
        continue;
      }
      _lay(d, data, surfaces);
      final none = d._parts.isEmpty && d._projected == null;
      // A scene's decal over nothing drawn yet (a model still loading) is
      // tried again for a while.
      if (none && d.permanent && d._waited < 5) continue;
      _pending.removeAt(i--);
      d._laid = true;
      if (none) remove(d);
    }
  }

  void _lay(Decal3D d, DecalData3D data, DecalSurfaces3D surfaces) {
    final f = data.file;
    final width = d._width = _between(f.size) * d.scale;
    d._height = width * f.aspect;
    final turn = d._turn ?? _between(f.rotation) * math.pi / 180;
    final box = DecalBox.facing(
      d._at,
      d._normal,
      width,
      width * f.aspect,
      d._depth ?? f.depth * d.scale,
      turn,
    );
    final frames = data.cells.length ~/ 4;
    final frame = frames <= 1 ? 0 : _random.nextInt(frames) * 4;
    final look = DecalLook(
      uv: (
        data.cells[frame],
        data.cells[frame + 1],
        data.cells[frame + 2],
        data.cells[frame + 3],
      ),
      tint: data.tint,
      opacity: f.opacity,
      cosStart: data.cosStart,
      cosEnd: data.cosEnd,
      lift: 0.0025 * math.max(1.0, d.scale),
    );
    d._level = (_alphaOf(d) * 8).ceil().clamp(0, 8);
    // Projected where it may be: onto whatever is drawn in its box, unless
    // something there moves (it would slide off it).
    if (quality.projected &&
        f.projected &&
        data.builtIn &&
        !_movingIn(box, surfaces)) {
      d._projected = ProjectedDecal3D(
        _boxMatrix(box),
        uv: look.uv,
        tint: look.tint,
        opacity: f.opacity,
        cosStart: look.cosStart,
        cosEnd: look.cosEnd,
      );
      return;
    }
    surfaces(box.bounds, (instance, entity) {
      final geometry = instance.primitive.data;
      if (geometry == null || !instance.visible) return;
      // A skinned body: cut where its pose has it, kept in its bind pose
      // and skinned with it.
      final palette = instance.skin;
      final skinned = palette != null && geometry.skin != null;
      if (palette != null && !skinned) return;
      final moving = skinned || _moves(entity);
      if (moving && !f.onMoving) return;
      _geometry.clear();
      final int added;
      if (skinned) {
        added = _cutter.cutSkinned(
          box,
          geometry,
          instance.world,
          palette.rows,
          look,
          _geometry,
        );
      } else {
        Matrix4? toSpace;
        if (moving) {
          toSpace = _toLocal
            ..setFrom(instance.world)
            ..invert();
        }
        added = _cutter.cut(
          box,
          geometry,
          instance.world,
          look,
          _geometry,
          toSpace: toSpace,
        );
      }
      if (added == 0) return;
      final key = (moving ? instance : null, data.materialKey);
      final group = _groups[key] ??= _Group(
        moving ? instance : null,
        _materials[data.materialKey]!,
      );
      final skin = _geometry.skin;
      final part = _Part(
        d,
        Float32List.fromList(_geometry.vertices),
        Uint32List.fromList(_geometry.indices),
        skin == null ? null : Float32List.fromList(skin),
      );
      group.add(part, moving ? 1 << 30 : chunkSize);
      d._parts.add(part);
    });
  }

  /// Whether a drawn surface in [box] moves (or is skinned).
  bool _movingIn(DecalBox box, DecalSurfaces3D surfaces) {
    var moving = false;
    surfaces(box.bounds, (instance, entity) {
      if (moving || !instance.visible) return;
      if (instance.skin != null || _moves(entity)) moving = true;
    });
    return moving;
  }

  /// World from the unit cube, for [box]: its axes its width, height and
  /// depth.
  static Matrix4 _boxMatrix(DecalBox box) {
    final w = 2 * box.halfWidth, h = 2 * box.halfHeight;
    final z = 2 * box.halfDepth;
    final (rx, ry, rz) = box.right;
    final (ux, uy, uz) = box.up;
    final (ox, oy, oz) = box.out;
    return Matrix4(
      rx * w,
      ry * w,
      rz * w,
      0, //
      ux * h,
      uy * h,
      uz * h,
      0,
      ox * z,
      oy * z,
      oz * z,
      0,
      box.cx,
      box.cy,
      box.cz,
      1,
    );
  }

  double _between((double, double) range) =>
      range.$1 + (range.$2 - range.$1) * _random.nextDouble();

  /// Whether [entity] — or what it hangs from — moves: a body that is not
  /// static (as 3-D physics tells), or an animated model.
  bool _moves(Entity? entity) {
    var e = entity;
    final bodies = (world ?? entity?.world)?.context.movingBodies3D;
    for (var depth = 0; e != null && depth < 6; depth++) {
      if (bodies != null && bodies.moves(e)) return true;
      if (e.hasComponent<AnimationPlayerComponent>()) return true;
      final parent = e.getComponent<ParentComponent>()?.parentId;
      e = parent == null ? null : (world ?? e.world)?.getEntity(parent);
    }
    return false;
  }

  /// What the images decals came with hold on the GPU, by material.
  List<MemoryUse> get memoryUse {
    final used = _usedMaterials;
    return [
      for (final MapEntry(:key, :value) in _materials.entries)
        if (value != null && !_builtInMaterials.contains(key)) MemoryUse(key, _bytesOf(value), used: used.contains(key)),
    ];
  }

  static int _bytesOf(GpuMaterial material) {
    var n = 0;
    for (final (texture, _) in material.textures) {
      final d = texture.desc;
      if (d.width > 1 || d.height > 1) n += d.bytes;
    }
    return n;
  }

  Set<String> get _usedMaterials => {
    for (final d in _decals) ?d._data?.materialKey,
    for (final d in _pending) ?d._data?.materialKey,
  };

  /// Lets go of images no live decal is drawn with, until about [bytes]
  /// are free (all of them when null). Returns how much went.
  int releaseTextures(int? bytes) {
    var freed = 0;
    for (final u in memoryUse) {
      if (bytes != null && freed >= bytes) break;
      if (u.used) continue;
      _materials.remove(u.name);
      freed += u.bytes;
    }
    return freed;
  }

  // Drawn with the renderer's own maps: nothing to let go of.
  final Set<String> _builtInMaterials = {};

  /// The material [data] is drawn with; null while its images load.
  GpuMaterial? _materialFor(DecalData3D data) {
    final key = data.materialKey;
    if (_materials.containsKey(key)) return _materials[key];
    final f = data.file;
    final custom = f.roughness >= 0 || f.metallic >= 0;
    // With the built-in decal's metal-rough map, the factors scale it (1:
    // as drawn); without (an image, or a value of its own), an unset one is
    // plain: not metal, fully rough.
    final ownMap = data.builtIn && !custom;
    final material = Material3DData(
      name: 'decal',
      alphaMode: AlphaMode.blend,
      metallic: f.metallic >= 0 ? f.metallic : (ownMap ? 1 : 0),
      roughness: f.roughness >= 0 ? f.roughness : 1,
      normalScale: f.normalStrength,
    );
    if (data.builtIn) {
      _builtInMaterials.add(key);
      final maps = textures?.call();
      final made = _materials[key] = maps == null
          ? uploader.material(material)
          : uploader.material(
              material,
              maps: [
                (maps.$1, GpuSampler.linearClamp),
                // Its own roughness or metal: the factors alone.
                custom ? null : (maps.$2, GpuSampler.linearClamp),
                (maps.$3, GpuSampler.linearClamp),
              ],
            );
      return made;
    }
    if (_loadingMaterials.add(key)) _loadMaterial(key, f, material);
    return null;
  }

  bool _materialFailed(DecalData3D data) =>
      _materials.containsKey('!${data.materialKey}');

  Future<void> _loadMaterial(
    String key,
    DecalFile f,
    Material3DData material,
  ) async {
    try {
      final color = await uploader.uploadImage(await files.read(f.texture));
      final normal = f.normalTexture.isEmpty
          ? null
          : await uploader.uploadImage(
              await files.read(f.normalTexture),
              srgb: false,
            );
      if (color == null) throw StateError('"${f.texture}" is no image');
      _materials[key] = uploader.material(
        material,
        maps: [
          (color, GpuSampler.linearClamp),
          null,
          normal == null ? null : (normal, GpuSampler.linearClamp),
        ],
      );
    } on Object catch (e) {
      _materials['!$key'] = null;
      debugPrint('just_game_engine: decal texture "${f.texture}": $e');
    } finally {
      _loadingMaterials.remove(key);
    }
  }

  /// Builds [chunk]'s mesh from its decals as they are now.
  void _build(_Group group, _Chunk chunk) {
    chunk.dirty = false;
    var vertices = 0, indices = 0;
    for (final p in chunk.parts) {
      vertices += p.vertices.length ~/ kVertexFloats;
      indices += p.indices.length;
    }
    if (vertices == 0) {
      chunk.instance = null;
      return;
    }
    final v = Float32List(vertices * kVertexFloats);
    final ix = Uint32List(indices);
    // A skinned body's decals carry its joints and weights.
    final skinned = group.source?.skin != null;
    final skin = skinned ? Float32List(vertices * kSkinFloats) : null;
    final bounds = Aabb3()
      ..setValues(
        double.infinity,
        double.infinity,
        double.infinity,
        double.negativeInfinity,
        double.negativeInfinity,
        double.negativeInfinity,
      );
    var vo = 0, io = 0;
    for (final p in chunk.parts) {
      final first = vo ~/ kVertexFloats;
      v.setAll(vo, p.vertices);
      final partSkin = p.skin;
      if (skin != null && partSkin != null) {
        skin.setAll(first * kSkinFloats, partSkin);
      }
      final fade = p.decal._level / 8;
      for (var k = vo; k < vo + p.vertices.length; k += kVertexFloats) {
        v[k + _alpha] *= fade;
        bounds.addXYZ(
          v[k + _position],
          v[k + _position + 1],
          v[k + _position + 2],
        );
      }
      for (final i in p.indices) {
        ix[io++] = i + first;
      }
      vo += p.vertices.length;
    }
    final primitive = uploader.uploadPrimitive(
      PrimitiveData(
        vertices: v,
        indices: ix,
        material: null,
        bounds: bounds,
        hasTangents: true,
        skin: skin,
      ),
    );
    _rebuilt++;
    final instance = chunk.instance;
    if (instance == null) {
      chunk.instance = MeshInstance(
        primitive,
        group.material,
        group.source?.world ?? Matrix4.identity(),
      )..castShadows = false;
    } else {
      instance
        ..primitive = primitive
        ..material = group.material
        ..markMoved();
    }
    // On a skinned body: posed by its palette, culled by its posed reach.
    final source = group.source;
    if (source != null && source.skin != null) {
      chunk.instance!
        ..skin = source.skin
        ..localBounds = source.localBounds;
    }
  }
}

// Where a vertex's position and its colour's alpha are, in floats.
const int _position = VertexOffsets.position ~/ 4;
const int _alpha = VertexOffsets.color ~/ 4 + 3;

/// A decal's cut on one surface.
final class _Part {
  _Part(this.decal, this.vertices, this.indices, this.skin);
  final Decal3D decal;
  final Float32List vertices;
  final Uint32List indices;

  /// Joints and weights per vertex, for a decal on a skinned body.
  final Float32List? skin;
  _Chunk? chunk;
}

/// The decals of one material on one thing (or on what stays put).
final class _Group {
  _Group(this.source, this.material);

  /// The moving instance they ride on; null for what stays put.
  final MeshInstance? source;
  final GpuMaterial material;
  final List<_Chunk> chunks = [];

  void add(_Part part, int size) {
    var chunk = chunks.isEmpty ? null : chunks.last;
    if (chunk == null || chunk.parts.length >= size) {
      chunks.add(chunk = _Chunk());
    }
    chunk
      ..parts.add(part)
      ..dirty = true;
    part.chunk = chunk;
  }
}

/// Decals drawn as one mesh.
final class _Chunk {
  final List<_Part> parts = [];
  MeshInstance? instance;
  bool dirty = true;
}
