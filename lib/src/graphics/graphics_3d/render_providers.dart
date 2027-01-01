import 'package:just_dart/just_dart.dart' show Aabb3, Matrix4;
import 'package:just_graphics_engine/assets.dart' show ModelLodInfo;
import 'package:just_graphics_engine/renderer.dart';

import '../../ecs/ecs.dart';
import 'graphics_3d_models.dart';
import 'graphics_3d_shapes.dart';

/// What a [RenderProvider] builds with: the uploader that makes GPU
/// meshes, the models and the shapes' materials it may share, and the
/// stand-in textures.
final class RenderProviderContext {
  /// The 3-D scene renderer's own.
  const RenderProviderContext({
    required this.uploader,
    required this.models,
    required this.shapes,
    this.impostorOf,
  });

  /// Makes meshes and materials on the renderer's device.
  final ModelUploader uploader;

  /// The models loaded, to draw copies of one.
  final Graphics3DModels models;

  /// The shapes' meshes and materials, to share one.
  final Graphics3DShapes shapes;

  /// The impostor of a model (the key), made of its parts (each a
  /// primitive, its material and where it is in the model): asked once, its
  /// pictures taken on the GPU at the start of the next frame
  /// (`Renderer3D.impostorOf`). Null where impostors cannot be made.
  final ImpostorSlot Function(
    Object key,
    List<(GpuPrimitive, GpuMaterial, Matrix4)> parts,
  )?
  impostorOf;
}

/// What a [RenderProvider] hands the renderer for one entity: meshes and
/// batches placed in the entity's own space — the renderer moves them with
/// the entity.
final class RenderProviderOutput {
  final List<(GpuPrimitive, GpuMaterial, Matrix4, bool)> _meshes = [];
  final List<ProvidedLod?> _meshLods = [];
  final List<OccluderMesh?> _meshOccluders = [];
  final List<(GpuPrimitive, GpuMaterial, List<Matrix4>, double, bool)>
  _batches = [];
  final List<BatchLod?> _batchLods = [];
  final List<Aabb3?> _batchBounds = [];
  final List<double> _batchSways = [];

  /// Draws [primitive] in [material] at [local] (entity from mesh; the
  /// entity's origin when null). With [lod], it is drawn at the level its
  /// size on screen picks (its primitive's `lods`), on its own: a piece of
  /// ground near the camera fine, one far off coarse. The entity's
  /// `Lod3DComponent` (a bias, a level forced, distances) applies to it too.
  /// With [occluder], it hides what lies behind it from the camera (in its
  /// own space, as the mesh; it must not stick out of what is drawn: a
  /// terrain's coarse ground lowered by its error).
  void addMesh(
    GpuPrimitive primitive,
    GpuMaterial material, {
    Matrix4? local,
    bool castShadows = true,
    ProvidedLod? lod,
    OccluderMesh? occluder,
  }) {
    _meshes.add((primitive, material, local ?? Matrix4.identity(), castShadows));
    _meshLods.add(lod);
    _meshOccluders.add(occluder);
  }

  /// Draws [primitive] in [material] once at each of [locals] (entity from
  /// copy), in one call: grass, posts, tiles. Not drawn beyond
  /// [maxDistance] metres from the camera.
  ///
  /// With [lod], each copy is drawn at its own level of detail (the
  /// primitive's `lods`, or an impostor), cross-fading into the next and
  /// fading out before [maxDistance] rather than popping (see [BatchLod]).
  /// [bounds]: what one copy takes up in its own space, when it is not
  /// [primitive]'s (an impostor's batch: its model's). [sway]: how many
  /// metres a metre of each copy's height leans in a storm (0: stands
  /// still), its foot at its origin.
  void addBatch(
    GpuPrimitive primitive,
    GpuMaterial material,
    List<Matrix4> locals, {
    double maxDistance = double.infinity,
    bool castShadows = true,
    BatchLod? lod,
    Aabb3? bounds,
    double sway = 0,
  }) {
    _batches.add((primitive, material, locals, maxDistance, castShadows));
    _batchLods.add(lod);
    _batchBounds.add(bounds);
    _batchSways.add(sway);
  }

  /// The meshes added: primitive, material, placement, shadows.
  List<(GpuPrimitive, GpuMaterial, Matrix4, bool)> get meshes => _meshes;

  /// Each mesh's levels of detail ([meshes]' order), null where it has none.
  List<ProvidedLod?> get meshLods => _meshLods;

  /// Each mesh's occluder ([meshes]' order), null where it blocks nothing.
  List<OccluderMesh?> get meshOccluders => _meshOccluders;

  /// The batches added: primitive, material, placements, reach, shadows.
  List<(GpuPrimitive, GpuMaterial, List<Matrix4>, double, bool)> get batches =>
      _batches;

  /// Each batch's levels of detail ([batches]' order), null where it has
  /// none.
  List<BatchLod?> get batchLods => _batchLods;

  /// Each batch's copy bounds ([batches]' order), null where they are its
  /// primitive's.
  List<Aabb3?> get batchBounds => _batchBounds;

  /// How far each batch's copies lean in the wind ([batches]' order).
  List<double> get batchSways => _batchSways;
}

/// How a mesh a [RenderProvider] draws changes with distance: its levels
/// (its primitive's `lods`, as `GpuPrimitive.atLevel` gives them), and when
/// each is drawn ([info]).
final class ProvidedLod {
  /// Levels drawn as [info] says.
  const ProvidedLod(
    this.info, {
    this.shadowLevelOffset = 1,
    this.cullScreenSize,
  });

  /// Below what screen size each level after the first is drawn, the
  /// transition, how long a fade takes.
  final ModelLodInfo info;

  /// How many levels coarser its shadow is drawn: 0 for ground, whose
  /// shadow must lie on itself.
  final int shadowLevelOffset;

  /// Below this screen size it is not drawn; 0 never, null the info's (or
  /// the renderer's).
  final double? cullScreenSize;
}

/// Turns a component the renderer does not know — a terrain, a scatter of
/// grass, a swept road — into meshes and batches it draws.
///
/// Registered with [RenderProviders] (a kit's extension does it when it is
/// installed). The renderer builds an entity's output once and again only
/// when [revisionOf] changes or the component is replaced; between builds
/// it only follows the entity's transform. A provider never writes the
/// component's saved fields: its revision is runtime state.
abstract class RenderProvider<C extends Component> {
  /// For subclasses.
  const RenderProvider();

  /// The component type it draws.
  Type get componentType => C;

  /// What changes whenever [build] would build something else — a counter
  /// the component's editor bumps, a hash of what it draws from.
  Object? revisionOf(C component);

  /// Builds what [component], on [entity], draws into [out].
  void build(
    RenderProviderContext context,
    Entity entity,
    C component,
    RenderProviderOutput out,
  );

  /// Calls [revisionOf] with a component it is known to draw.
  Object? revisionOfAny(Component component) => revisionOf(component as C);

  /// Calls [build] with a component it is known to draw.
  void buildAny(
    RenderProviderContext context,
    Entity entity,
    Component component,
    RenderProviderOutput out,
  ) => build(context, entity, component as C, out);
}

/// The [RenderProvider]s of one engine: what its 3-D renderer draws beyond
/// models and shapes. An engine's are `context.renderProviders`.
final class RenderProviders {
  /// None yet.
  RenderProviders();

  final Map<Type, RenderProvider<Component>> _byType = {};
  int _version = 0;

  /// Bumped whenever one is registered or removed, so the renderer looks
  /// over the world again.
  int get version => _version;

  /// Every provider, in registration order.
  Iterable<RenderProvider<Component>> get all => _byType.values;

  /// Registers [provider], replacing one for the same component type.
  void register(RenderProvider<Component> provider) {
    _byType[provider.componentType] = provider;
    _version++;
  }

  /// Takes the provider for [type] away.
  void unregister(Type type) {
    if (_byType.remove(type) != null) _version++;
  }

  /// The provider for [type], if any.
  RenderProvider<Component>? forType(Type type) => _byType[type];
}

/// The [RenderProviders] an engine's context keeps.
extension ContextRenderProviders on EngineContext {
  /// What this engine's 3-D renderer draws beyond models and shapes, made
  /// on first use.
  RenderProviders get renderProviders =>
      slot(_RenderProvidersSlot, RenderProviders.new);
}

// Its type is the key [ContextRenderProviders] keeps them under.
abstract final class _RenderProvidersSlot {}
