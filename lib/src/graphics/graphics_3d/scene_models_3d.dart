import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show PrefabExpander, PrefabFile;
import 'package:meta/meta.dart' show internal;

import '../../ecs/ecs.dart';
import '../../scenes/prefabs_context.dart';
import '../../scenes/scene_needs.dart';
import 'graphics_3d_models.dart';
import 'materials/material_3d_library.dart';
import 'model_components.dart';

/// The models and material files a level's needs ([SceneNeeds]) come to:
/// the ones they name, and the ones their prefabs are drawn with.
@internal
final class SceneModels3D {
  /// Reading with [models] and [materials].
  SceneModels3D(this.models, this.materials);

  /// Where models are loaded.
  final Graphics3DModels models;

  /// Where material files are loaded.
  final Material3DLibrary materials;

  // What each prefab file is drawn with, worked out once for a read of it.
  final Map<String, (PrefabFile, List<ModelComponent>)> _drawn = {};

  /// Adds what [needs] come to to [modelPaths] and [materialPaths]. A prefab
  /// that has not been read adds nothing. The prefabs and the component
  /// definitions are [context]'s.
  void addTo(
    EngineContext context,
    SceneNeeds needs,
    Set<String> modelPaths,
    Set<String> materialPaths,
  ) {
    modelPaths.addAll(needs.models);
    materialPaths.addAll(needs.materials);
    for (final prefab in needs.prefabs) {
      for (final model in _modelsOf(context, prefab)) {
        modelPaths.add(model.model);
        materialPaths.addAll(model.materials.values);
      }
    }
    modelPaths.remove('');
    materialPaths.remove('');
  }

  /// Loads them all, onto the GPU; one that cannot be loaded is passed over
  /// (the library it is in says why).
  Future<void> load(EngineContext context, SceneNeeds needs) async {
    final modelPaths = <String>{}, materialPaths = <String>{};
    addTo(context, needs, modelPaths, materialPaths);
    await Future.wait([
      for (final path in modelPaths)
        models.load(path).then<void>((_) {}, onError: (Object _) {}),
      for (final path in materialPaths) materials.load(path),
    ]);
  }

  List<ModelComponent> _modelsOf(EngineContext context, String path) {
    final library = context.prefabLibrary;
    final file = library.loaded(path);
    if (file == null) return const [];
    final known = _drawn[path];
    if (known != null && identical(known.$1, file)) return known.$2;
    // As an instance of it is made: the prefabs inside it too.
    final entries = PrefabExpander.expandScene([
      {
        'name': file.name,
        'prefab': {'path': path},
      },
    ], library.loaded);
    final drawn = [
      for (final entry in entries)
        if (entry['components'] case final List<Object?> components)
          for (final json in components)
            if (json case {'type': 'ModelComponent'})
              if (context.definitions.decode(json.cast<String, dynamic>())
                  case final ModelComponent model)
                model,
    ];
    _drawn[path] = (file, drawn);
    return drawn;
  }
}
