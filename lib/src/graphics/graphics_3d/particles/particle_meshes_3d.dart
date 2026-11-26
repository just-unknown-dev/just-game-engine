import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart'
    show Material3DData, ParticleMesh;
import 'package:just_graphics_engine/renderer.dart'
    show GpuMaterial, GpuModel, GpuPrimitive, ModelUploader;

import 'particle_effects_3d.dart' show srgbToLinear;

/// One part of a mesh particles are drawn as: a primitive, its material,
/// and how many metres across it is at its largest (a particle's size is
/// how large across it is drawn).
typedef ParticleMeshPart3D = ({
  GpuPrimitive primitive,
  GpuMaterial material,
  double across,
});

/// The meshes mesh particles are drawn as ([ParticleRenderSpec.mesh]),
/// made on a renderer's device: the built-in ones ([ParticleMesh]) made in
/// code the first time asked, each in a material made from the spec's
/// colour, metalness and roughness; a model's mesh in its own material
/// once the model is loaded ([loadModel]).
final class ParticleMeshes3D {
  /// Meshes made with [uploader]; model meshes loaded by [loadModel] (none
  /// without it).
  ParticleMeshes3D(this.uploader, {this.loadModel});

  /// Where meshes and materials are made.
  final ModelUploader uploader;

  /// Loads a model file onto [uploader]'s device; null where models are not
  /// drawn.
  final Future<GpuModel> Function(String path)? loadModel;

  final Map<ParticleMesh, GpuPrimitive> _builtIn = {};
  final Map<(int, double, double), GpuMaterial> _materials = {};
  final Map<String, GpuModel> _models = {};
  final Set<String> _loading = {};
  final Map<String, Object> _failed = {};
  final Map<String, List<ParticleMeshPart3D>> _parts = {};

  /// The parts [spec] is drawn as; null while its model loads (started the
  /// first time asked) or when it cannot be.
  List<ParticleMeshPart3D>? partsOf(ParticleMeshSpec spec) {
    if (spec.isBuiltIn) return _builtInParts(spec);
    final model = _models[spec.model];
    if (model == null) {
      _load(spec.model);
      return null;
    }
    return _parts['${spec.model}#${spec.mesh}'] ??= _modelParts(model, spec);
  }

  /// Why [model] could not be loaded, or null.
  Object? errorOf(String model) => _failed[model];

  List<ParticleMeshPart3D> _builtInParts(ParticleMeshSpec spec) {
    final kind = ParticleMesh.named(spec.mesh) ?? ParticleMesh.chunk;
    final key =
        '#${kind.name}#${spec.color}#${spec.metallic}#'
        '${spec.roughness}';
    return _parts[key] ??= [
      (
        primitive: _builtIn[kind] ??= uploader.uploadPrimitive(
          kind.build().toPrimitive(),
        ),
        material: _materialOf(spec),
        across: 1.0,
      ),
    ];
  }

  GpuMaterial _materialOf(ParticleMeshSpec spec) {
    final c = spec.color;
    return _materials[(c, spec.metallic, spec.roughness)] ??= uploader.material(
      Material3DData(
        name: 'particle mesh',
        baseColor: (
          srgbToLinear(((c >> 16) & 0xFF) / 255),
          srgbToLinear(((c >> 8) & 0xFF) / 255),
          srgbToLinear((c & 0xFF) / 255),
          1,
        ),
        metallic: spec.metallic,
        roughness: spec.roughness,
      ),
    );
  }

  static List<ParticleMeshPart3D> _modelParts(
    GpuModel model,
    ParticleMeshSpec spec,
  ) {
    final meshes = model.data.meshes;
    if (meshes.isEmpty) return const [];
    var index = 0;
    for (var i = 0; i < meshes.length; i++) {
      if (meshes[i].name == spec.mesh) {
        index = i;
        break;
      }
    }
    return [
      for (final p in model.meshes[index])
        (primitive: p, material: model.materialOf(p), across: _across(p)),
    ];
  }

  static double _across(GpuPrimitive p) {
    final b = p.bounds;
    if (b.isEmpty) return 1;
    final largest = math.max(
      b.max.x - b.min.x,
      math.max(b.max.y - b.min.y, b.max.z - b.min.z),
    );
    return largest > 1e-9 ? largest : 1;
  }

  Future<void> _load(String path) async {
    final load = loadModel;
    if (load == null || _failed.containsKey(path) || !_loading.add(path)) {
      return;
    }
    try {
      _models[path] = await load(path);
    } on Object catch (e) {
      _failed[path] = e;
      debugPrint('just_game_engine: particle mesh model "$path": $e');
    } finally {
      _loading.remove(path);
    }
  }

  /// Forgets [path], so it is loaded again the next time asked.
  void reload(String path) {
    _models.remove(path);
    _failed.remove(path);
    _parts.removeWhere((key, _) => key.startsWith('$path#'));
  }
}
