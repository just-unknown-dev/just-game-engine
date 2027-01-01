/// What HLOD may stand for: a scene's still things, by cell, hashed.
library;

import 'package:just_dart/just_dart.dart' show Aabb3, Matrix4;
import 'package:just_graphics_engine/assets.dart' show Material3DData, PrimitiveData;
import 'package:just_graphics_engine/renderer.dart' show GpuMaterial, MeshInstance;

import '../../ecs/ecs.dart';

/// One primitive an HLOD member draws: its triangles (the CPU copy), where
/// they are, and how they look — what the baker merges.
final class HlodPart {
  /// [data] placed by [world] in [material].
  HlodPart({
    required this.data,
    required this.world,
    required this.material,
    required this.gpuMaterial,
    this.modelPath,
    this.modelMaterial,
  });

  /// Its vertices and triangles.
  final PrimitiveData data;

  /// World from its own space.
  final Matrix4 world;

  /// How it looks.
  final Material3DData material;

  /// The material it is drawn with (its textures on the GPU).
  final GpuMaterial gpuMaterial;

  /// The model file it is part of (its textures' pixels are read from
  /// there), or null for a shape.
  final String? modelPath;

  /// Its material's index in that model.
  final int? modelMaterial;
}

/// A still thing an HLOD cluster may stand for: an entity's shape or
/// model, its cell, a hash of what it is and where (stable between runs:
/// the bake's and the game's must agree), and its parts.
final class HlodMember {
  /// [entity] in cell ([cx], [cz]), its parts as given.
  HlodMember({
    required Entity entity,
    required int cx,
    required int cz,
    required int hash,
    required Aabb3 bounds,
    required List<MeshInstance> instances,
    required List<HlodPart> parts,
  }) : this.lazy(
         entity: entity,
         cx: cx,
         cz: cz,
         hash: hash,
         bounds: bounds,
         instances: instances,
         parts: () => parts,
       );

  /// [entity] in cell ([cx], [cz]), its parts put together when they are
  /// first asked for: only a bake does.
  HlodMember.lazy({
    required this.entity,
    required this.cx,
    required this.cz,
    required this.hash,
    required this.bounds,
    required this.instances,
    required List<HlodPart> Function() parts,
  }) : _parts = parts;

  /// Whose it is.
  final Entity entity;

  /// Its cell: where the middle of its bounds is.
  final int cx, cz;

  /// What it is and where, hashed.
  final int hash;

  /// What it takes up, in the world.
  final Aabb3 bounds;

  /// What draws it (hidden while its cluster's proxy shows).
  final List<MeshInstance> instances;

  /// What the baker merges.
  late final List<HlodPart> parts = _parts();
  final List<HlodPart> Function() _parts;
}

/// A stable hash: FNV-1a over 32 bits, the same on every run and platform
/// (Dart's `Object.hash` is not).
final class HlodHash {
  int _h = 0x811c9dc5;

  /// Adds [text].
  void text(String text) {
    for (var i = 0; i < text.length; i++) {
      _int(text.codeUnitAt(i));
    }
    _int(0x1f);
  }

  /// Adds [value], rounded to a thousandth.
  void number(double value) => _int(value.isFinite ? (value * 1000).round() & 0xffffffff : 0x7fffffff);

  /// Adds [value].
  void integer(int value) => _int(value & 0xffffffff);

  void _int(int v) {
    for (var k = 0; k < 4; k++) {
      _h ^= (v >> (k * 8)) & 0xff;
      _h = (_h * 0x01000193) & 0xffffffff;
    }
  }

  /// The hash.
  int get value => _h;

  /// [hashes] together, in any order.
  static int unordered(Iterable<int> hashes) {
    final sorted = hashes.toList()..sort();
    final h = HlodHash();
    for (final v in sorted) {
      h.integer(v);
    }
    return h.value;
  }

  /// A material's looks, for a member's hash.
  void material(Material3DData m) {
    number(m.baseColor.$1);
    number(m.baseColor.$2);
    number(m.baseColor.$3);
    number(m.baseColor.$4);
    number(m.metallic);
    number(m.roughness);
    number(m.emissive.$1);
    number(m.emissive.$2);
    number(m.emissive.$3);
    integer(m.alphaMode.index);
    integer(m.doubleSided ? 1 : 0);
    integer(m.baseColorTexture?.texture ?? -1);
  }

  /// A placement, for a member's hash.
  void matrix(Matrix4 m) {
    for (final v in m.storage) {
      number(v);
    }
  }
}
