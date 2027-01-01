import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show Material3DAlpha, Material3DKind, Material3DUv;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/gpu.dart';
import 'package:just_graphics_engine/renderer.dart';

import 'materials/linear_color.dart';
import 'materials/material_3d_library.dart';
import 'shapes/primitive_3d_component.dart';
import 'shapes/shape_3d_components.dart';

/// How a shape's texture coordinates come about, which decides whether it
/// can be drawn with a mesh it shares with shapes of other sizes.
enum ShapeLayout3D {
  /// The mesh's own.
  natural,

  /// A metre each metre of the world, worked out as it is drawn
  /// (`MeshInstance.uvInMetres`).
  metres,

  /// A metre each metre of the world, in a mesh made for its size and
  /// scale.
  ownMetres,
}

/// The GPU side of the shapes ([Primitive3DComponent]): meshes made from their sizes
/// and materials from their looks, uploaded once and shared by every shape
/// alike — twenty equal crates are one mesh and one material, drawn in one
/// instanced draw. The scene renderer goes further: boxes, planes, spheres,
/// cylinders and cones of every size and colour draw one mesh each
/// ([sharedMeshFor]) in one material ([tintedFor]).
///
/// Textures load in the background; a shape draws in its colour until its
/// texture arrives. What no shape has used for a while is let go — never
/// what [inUse] says is on screen, nor a texture such a material holds.
/// A renderer that counts its users ([hold], [release]) has what it stops
/// using let go at once: a shape whose size animates keeps one mesh, not
/// one a frame.
final class Graphics3DShapes {
  /// Shapes uploaded with [uploader], their textures read by [read]; what is
  /// drawn now is told by [inUse].
  Graphics3DShapes(this.uploader, this.read, {this.inUse, this.library});

  /// Where meshes and materials go.
  final ModelUploader uploader;

  /// The bytes of an asset (a texture).
  final Future<Uint8List> Function(String path) read;

  /// The material files a shape may be drawn with ([Primitive3DComponent.material]);
  /// without one, every shape is drawn with its own look.
  final Material3DLibrary? library;

  /// The meshes and materials drawn now, asked for only when old ones are
  /// let go: these are kept however long ago they were asked for. A
  /// renderer asks [meshFor] and [materialFor] only when a shape changes,
  /// so what stays on screen unchanged would otherwise look unused.
  final Iterable<Object> Function()? inUse;

  final Map<Object, _Entry<GpuPrimitive>> _meshes = {};
  final Map<Object, _Entry<GpuMaterial>> _materials = {};
  final Map<String, _Texture> _textures = {};
  int _frame = 0;

  // The key each mesh and material made here is held under.
  final Map<GpuPrimitive, Object> _meshKeys = Map.identity();
  final Map<GpuMaterial, Object> _materialKeys = Map.identity();

  // Released by their last holder: let go as the frame ends unless asked
  // for again in it.
  final List<_Entry<Object>> _released = [];

  /// Frames something stays unused before it is let go.
  static const int keepFrames = 300;

  /// Changes when a texture arrives: materials asked for before should be
  /// asked for again.
  int get revision => _revision + (library?.revision ?? 0);
  int _revision = 0;

  /// How many meshes and materials are held.
  (int meshes, int materials, int textures) get counts =>
      (_meshes.length, _materials.length, _textures.length);

  /// [shape]'s mesh, for an entity scaled by [scale] (which counts only
  /// for a texture tiled per metre); null when it has no triangles.
  GpuPrimitive? meshFor(Primitive3DComponent shape, Vector3 scale) {
    final uv = tilesInMetres(shape) ? _metres(scale) : Shape3DUv.natural;
    final key = (shape.shapeKey, uv.key);
    final known = _meshes[key];
    if (known != null) {
      known.used = _frame;
      return known.value;
    }
    final mesh = shape.buildMesh(uv);
    if (mesh.triangleCount == 0) return null;
    final gpu = uploader.uploadPrimitive(mesh.toPrimitive());
    _meshes[key] = _Entry(gpu, _frame, key: key);
    _meshKeys[gpu] = key;
    return gpu;
  }

  /// The mesh [shape] shares with those of its kind of every size, drawn
  /// scaled by [size] (which it is given) before its entity's transform;
  /// null for one that needs a mesh of its own ([meshFor]).
  GpuPrimitive? sharedMeshFor(Primitive3DComponent shape, Vector3 size) {
    if (layoutOf(shape) == ShapeLayout3D.ownMetres) return null;
    final (key, make) = _unitOf(shape, size) ?? (null, null);
    if (key == null) return null;
    final known = _meshes[key];
    if (known != null) {
      known.used = _frame;
      return known.value;
    }
    final gpu = uploader.uploadPrimitive(make!().buildMesh().toPrimitive());
    _meshes[key] = _Entry(gpu, _frame, key: key);
    _meshKeys[gpu] = key;
    return gpu;
  }

  /// The shape of [shape]'s kind a metre each way, and what it is kept
  /// under; its [size] is written. Null for a kind whose sizes aren't a
  /// matter of scale (a capsule, stairs), or a class of a game's own.
  static (Object, Primitive3DComponent Function())? _unitOf(
    Primitive3DComponent shape,
    Vector3 size,
  ) {
    final type = shape.runtimeType;
    double at(double v) => Primitive3DComponent.size(v);
    switch (shape) {
      case Cube3DComponent() when type == Cube3DComponent:
        size.setValues(at(shape.width), at(shape.height), at(shape.depth));
        return ('unit cube', Cube3DComponent.new);
      case Plane3DComponent() when type == Plane3DComponent:
        size.setValues(at(shape.width), 1, at(shape.depth));
        return ('unit plane', () => Plane3DComponent(width: 1, depth: 1));
      case Sphere3DComponent() when type == Sphere3DComponent:
        final Sphere3DComponent(:segments, :rings, :smooth) = shape;
        final r = at(shape.radius);
        size.setValues(r, r, r);
        return (
          ('unit sphere', segments, rings, smooth),
          () => Sphere3DComponent(
            radius: 1,
            segments: segments,
            rings: rings,
            smooth: smooth,
          ),
        );
      case Cylinder3DComponent() when type == Cylinder3DComponent:
        final Cylinder3DComponent(:segments, :smooth) = shape;
        final r = at(shape.radius);
        size.setValues(r, at(shape.height), r);
        return (
          ('unit cylinder', segments, smooth),
          () => Cylinder3DComponent(
            radius: 1,
            height: 1,
            segments: segments,
            smooth: smooth,
          ),
        );
      case Cone3DComponent() when type == Cone3DComponent:
        final Cone3DComponent(:segments, :smooth) = shape;
        final r = at(shape.radius);
        size.setValues(r, at(shape.height), r);
        return (
          ('unit cone', segments, smooth),
          () => Cone3DComponent(
            radius: 1,
            height: 1,
            segments: segments,
            smooth: smooth,
          ),
        );
      default:
        return null;
    }
  }

  /// [shape]'s triangles as they are at its size, for an entity scaled by
  /// [scale]: what a bake merges, whatever mesh it is drawn with.
  PrimitiveData dataFor(Primitive3DComponent shape, Vector3 scale) => shape
      .buildMesh(tilesInMetres(shape) ? _metres(scale) : Shape3DUv.natural)
      .toPrimitive();

  /// Counts one more user of [thing] — a mesh from [meshFor], or a
  /// material from [materialFor] — until it calls [release].
  void hold(Object thing) {
    final entry = _entryOf(thing);
    if (entry != null) {
      entry.holders++;
    } else if (thing is GpuMaterial) {
      library?.hold(thing);
    }
  }

  /// One user of [thing] (counted by [hold]) stopped drawing it: once none
  /// does, it is let go as the frame ends — unless asked for again in it —
  /// rather than after [keepFrames]. Asked for later, it is made again.
  void release(Object thing) {
    final entry = _entryOf(thing);
    if (entry == null) {
      if (thing is GpuMaterial) library?.release(thing);
      return;
    }
    if (entry.holders > 0 && --entry.holders == 0) _released.add(entry);
  }

  _Entry<Object>? _entryOf(Object thing) {
    if (thing is GpuPrimitive) {
      final key = _meshKeys[thing];
      return key == null ? null : _meshes[key];
    }
    if (thing is GpuMaterial) {
      final key = _materialKeys[thing];
      return key == null ? null : _materials[key];
    }
    return null;
  }

  /// How [shape]'s texture is laid out at [scale], drawn with its own look.
  static Shape3DUv uvFor(Primitive3DComponent shape, Vector3 scale) {
    if (!shape.tileInMetres || shape.texture.isEmpty) return Shape3DUv.natural;
    return _metres(scale);
  }

  // Rounded, so a scale animating by a hair does not make a mesh a frame.
  static Shape3DUv _metres(Vector3 scale) {
    double q(double v) => (v.abs() * 1000).roundToDouble() / 1000;
    return Shape3DUv.metresAt(q(scale.x), q(scale.y), q(scale.z));
  }

  /// Whether [shape]'s maps repeat per metre of the world, so its mesh is
  /// made for its scale: its own texture tiled per metre, or a material
  /// file laid out in metres.
  bool tilesInMetres(Primitive3DComponent shape) {
    if (shape.material.isNotEmpty) {
      return library?.fileOf(shape.material)?.uv == Material3DUv.metres;
    }
    return shape.tileInMetres && shape.texture.isNotEmpty;
  }

  /// How [shape]'s texture coordinates come about.
  ShapeLayout3D layoutOf(Primitive3DComponent shape) {
    if (!tilesInMetres(shape)) return ShapeLayout3D.natural;
    final type = shape.runtimeType;
    final flat = type == Cube3DComponent || type == Plane3DComponent;
    if (!flat) return ShapeLayout3D.ownMetres;
    // A cut-out's shadow is cut by the mesh's own coordinates.
    final file = shape.material.isEmpty
        ? null
        : library?.fileOf(shape.material);
    return file?.alpha == Material3DAlpha.cutout
        ? ShapeLayout3D.ownMetres
        : ShapeLayout3D.metres;
  }

  /// [materialFor] with its colour taken out where that can be drawn as a
  /// tint (`MeshInstance.tint`): shapes that differ only in colour then
  /// share the material. The tint is null for a material with its colour
  /// in it: one that is blended, or a file's no entity colours.
  (GpuMaterial, int?) tintedFor(
    Primitive3DComponent shape, {
    Map<String, Object?> overrides = const {},
  }) {
    final path = shape.material;
    final file = path.isEmpty ? null : library?.fileOf(path);
    if (file != null) {
      final color = overrides['color'];
      if (color is num &&
          file.alpha != Material3DAlpha.blend &&
          file.kind != Material3DKind.layered) {
        final argb = color.toInt();
        final shared = library?.gpuOf(
          path,
          overrides: {...overrides, 'color': argb | 0xffffff},
        );
        if (shared != null) return (shared, argb & 0xffffff);
      }
      return (materialFor(shape, overrides: overrides), null);
    }
    if (shape.opacity * shape.color.a < 1) {
      return (materialFor(shape, overrides: overrides), null);
    }
    final key = (
      'tinted',
      shape.metallic,
      shape.roughness,
      shape.emission.toARGB32(),
      shape.emissionStrength,
      shape.unlit,
      shape.texture,
      shape.tiling.x,
      shape.tiling.y,
      shape.doubleSided,
    );
    return (
      _own(
        key,
        shape,
        () => materialDataOf(shape).copyWith(baseColor: (1.0, 1.0, 1.0, 1.0)),
      ),
      shape.color.toARGB32() & 0xffffff,
    );
  }

  /// [shape]'s material: its material file's once that is read (its own
  /// look meanwhile), with [overrides] (its entity's own values,
  /// [MaterialOverrides3DComponent]) on top; else its own look, with its texture once
  /// that has loaded.
  GpuMaterial materialFor(
    Primitive3DComponent shape, {
    Map<String, Object?> overrides = const {},
  }) {
    final file = shape.material;
    if (file.isNotEmpty) {
      final shared = library?.gpuOf(file, overrides: overrides);
      if (shared != null) return shared;
    }
    return _own(shape.materialKey, shape, () => materialDataOf(shape));
  }

  /// The material kept under [key], or one made of [data] with [shape]'s
  /// texture.
  GpuMaterial _own(
    Object key,
    Primitive3DComponent shape,
    Material3DData Function() data,
  ) {
    final known = _materials[key];
    if (known != null) {
      known.used = _frame;
      return known.value;
    }
    final path = shape.texture;
    final texture = path.isEmpty ? null : _texture(path);
    final material = uploader.material(
      data(),
      baseColor: texture == null ? null : (texture, GpuSampler.linearRepeat),
    );
    _materials[key] = _Entry(material, _frame, key: key, texture: path);
    _materialKeys[material] = key;
    return material;
  }

  /// [shape]'s look as a glTF-style material: colours made linear, blended
  /// when it is not opaque, its texture (as texture 0) repeated
  /// [Primitive3DComponent.tiling] times.
  static Material3DData materialDataOf(Primitive3DComponent shape) {
    final (r, g, b) = LinearColor.of(shape.color);
    final (er, eg, eb) = LinearColor.of(shape.emission);
    final alpha = shape.opacity.clamp(0.0, 1.0) * shape.color.a;
    return Material3DData(
      name: shape.shapeName,
      baseColor: (r, g, b, alpha),
      metallic: shape.metallic.clamp(0.0, 1.0),
      roughness: shape.roughness.clamp(0.0, 1.0),
      emissive: (er, eg, eb),
      emissiveStrength: math.max(shape.emissionStrength, 0.0),
      alphaMode: alpha < 1 ? AlphaMode.blend : AlphaMode.opaque,
      doubleSided: shape.doubleSided,
      unlit: shape.unlit,
      baseColorTexture: shape.texture.isEmpty
          ? null
          : TextureRef(0, scale: (shape.tiling.x, shape.tiling.y)),
    );
  }

  GpuTexture? _texture(String path) {
    final known = _textures[path];
    if (known != null) return known.texture;
    final entry = _textures[path] = _Texture();
    unawaited(
      read(path)
          .then((bytes) => uploader.uploadImage(bytes))
          .then(
            (texture) {
              if (!identical(_textures[path], entry)) return;
              if (texture == null) {
                debugPrint(
                  'just_game_engine: could not decode the texture $path',
                );
                return;
              }
              entry.texture = texture;
              // Materials made without it are made again, with it.
              _forgetMaterials((m) => m.texture == path);
              _revision++;
            },
            onError: (Object error) {
              if (identical(_textures[path], entry)) {
                debugPrint('just_game_engine: no texture $path: $error');
              }
            },
          ),
    );
    return null;
  }

  /// Reads [path]'s texture again (it changed on disk). What it was is
  /// drawn until the new one arrives; then the materials made with it are
  /// made again.
  void reloadTexture(String path) {
    final known = _textures[path];
    if (known == null) return;
    final shown = known.texture;
    if (shown == null) {
      // Still being read the first time: read afresh.
      _textures.remove(path);
      _forgetMaterials((m) => m.texture == path);
      _revision++;
      return;
    }
    final entry = _textures[path] = _Texture()..texture = shown;
    unawaited(
      read(path)
          .then((bytes) => uploader.uploadImage(bytes))
          .then(
            (texture) {
              if (!identical(_textures[path], entry) || texture == null) {
                return;
              }
              entry.texture = texture;
              _forgetMaterials((m) => m.texture == path);
              _revision++;
            },
            onError: (Object error) {
              if (identical(_textures[path], entry)) {
                debugPrint('just_game_engine: no texture $path: $error');
              }
            },
          ),
    );
  }

  void _forgetMaterials(bool Function(_Entry<GpuMaterial> m) test) {
    _materials.removeWhere((_, m) {
      if (!test(m)) return false;
      _materialKeys.remove(m.value);
      return true;
    });
  }

  /// A frame has been drawn: lets go of what its last holder released in
  /// it ([release]) and nothing asked for again; now and then, of what has
  /// not been used for [keepFrames] frames and is not [inUse].
  void endFrame() {
    for (final e in _released) {
      if (e.holders > 0 || e.used >= _frame) continue;
      if (identical(_meshes[e.key]?.value, e.value)) {
        _meshes.remove(e.key);
        _meshKeys.remove(e.value);
      } else if (identical(_materials[e.key]?.value, e.value)) {
        _materials.remove(e.key);
        _materialKeys.remove(e.value);
      }
    }
    _released.clear();
    _frame++;
    if (_frame % 120 != 0) return;
    final old = _frame - keepFrames;
    // Asked for only when something nobody holds may go.
    Set<Object>? live;
    bool unused(_Entry<Object> e) =>
        e.used < old &&
        e.holders <= 0 &&
        !(live ??= Set.identity()..addAll(inUse?.call() ?? const [])).contains(e.value);
    _meshes.removeWhere((_, e) {
      if (!unused(e)) return false;
      _meshKeys.remove(e.value);
      return true;
    });
    _forgetMaterials(unused);
    // What a kept material shows stays, so it can be reloaded.
    final textured = {for (final m in _materials.values) m.texture};
    _textures.removeWhere(
      (path, t) => t.texture != null && !textured.contains(path),
    );
  }

  /// Lets go now, however recently used, of every mesh, material and
  /// texture that nothing [inUse] draws and no user holds ([hold]): asked
  /// for again, it is made again.
  void releaseUnused() {
    final live = Set<Object>.identity()..addAll(inUse?.call() ?? const []);
    _meshes.removeWhere((_, e) {
      if (e.holders > 0 || live.contains(e.value)) return false;
      _meshKeys.remove(e.value);
      return true;
    });
    _forgetMaterials((e) => e.holders <= 0 && !live.contains(e.value));
    final textured = {for (final m in _materials.values) m.texture};
    _textures.removeWhere((path, _) => !textured.contains(path));
    _released.clear();
  }

  /// Lets go of everything.
  void clear() {
    _meshes.clear();
    _materials.clear();
    _meshKeys.clear();
    _materialKeys.clear();
    _released.clear();
    _textures.clear();
    _revision++;
  }
}

final class _Entry<T extends Object> {
  _Entry(this.value, this.used, {required this.key, this.texture = ''});

  final T value;
  int used;

  /// What it is held under.
  final Object key;

  /// How many users count it ([Graphics3DShapes.hold]).
  int holders = 0;

  /// The texture a material was made for.
  final String texture;
}

final class _Texture {
  GpuTexture? texture;
}
