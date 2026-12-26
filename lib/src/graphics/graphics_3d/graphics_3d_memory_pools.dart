import 'package:just_graphics_engine/renderer.dart' show TextureStreaming;
import 'package:meta/meta.dart';

import '../../memory/memory.dart';
import 'decals/decals_3d.dart';
import 'graphics_3d_models.dart';
import 'materials/material_3d_library.dart';
import 'particles/particle_textures_3d.dart';

List<MemoryUse> _top(List<MemoryUse> all, int count) =>
    (all..sort((a, b) => b.bytes.compareTo(a.bytes))).take(count).toList();

/// The big mip levels streamed in ([TextureStreaming]): the first to go,
/// since what loses one is drawn a little softer until it is read again.
@internal
final class StreamedTextureMemoryPool extends MemoryPool {
  /// The levels [streaming] has in.
  StreamedTextureMemoryPool(this.streaming) : super('streamed textures');

  /// Whose levels.
  final TextureStreaming streaming;

  @override
  int? get maxBytes => streaming.budgetBytes;

  @override
  set maxBytes(int? value) => streaming.budgetBytes = value;

  @override
  int get bytes => streaming.bigBytes;

  @override
  int free(int? bytes) => streaming.release(bytes);
}

/// The models loaded ([Graphics3DModels]), with their own textures.
@internal
final class ModelMemoryPool extends MemoryPool {
  /// The models of [models].
  ModelMemoryPool(this.models) : super('models', priority: 10);

  /// Whose models.
  final Graphics3DModels models;

  @override
  int? get maxBytes => models.budgetBytes;

  @override
  set maxBytes(int? value) => models.budgetBytes = value;

  @override
  int get bytes => models.memoryBytes;

  @override
  int free(int? bytes) => models.release(bytes);

  @override
  List<MemoryUse> largest(int count) => _top(models.memoryUse, count);
}

/// The maps material files brought in ([Material3DLibrary]): they go with
/// their files, as a level is left (`Engine.releaseUnused`).
@internal
final class MaterialMemoryPool extends MemoryPool {
  /// The maps of [materials].
  MaterialMemoryPool(this.materials) : super('material maps', priority: 50);

  /// Whose maps.
  final Material3DLibrary materials;

  @override
  int get bytes => materials.memoryUse.fold(0, (n, u) => n + u.bytes);

  @override
  int free(int? bytes) => 0;

  @override
  List<MemoryUse> largest(int count) => _top(materials.memoryUse, count);
}

/// The images particles are drawn with.
@internal
final class ParticleMemoryPool extends MemoryPool {
  /// The images of [textures].
  ParticleMemoryPool(this.textures) : super('particle textures', priority: 30);

  /// Whose images.
  final ParticleTextures3D textures;

  @override
  int get bytes => textures.memoryUse.fold(0, (n, u) => n + u.bytes);

  @override
  int free(int? bytes) => textures.release(bytes);

  @override
  List<MemoryUse> largest(int count) => _top(textures.memoryUse, count);
}

/// The images decals are drawn with.
@internal
final class DecalMemoryPool extends MemoryPool {
  /// The images of [decals].
  DecalMemoryPool(this.decals) : super('decal textures', priority: 40);

  /// Whose images.
  final Decals3D decals;

  @override
  int get bytes => decals.memoryUse.fold(0, (n, u) => n + u.bytes);

  @override
  int free(int? bytes) => decals.releaseTextures(bytes);

  @override
  List<MemoryUse> largest(int count) => _top(decals.memoryUse, count);
}
