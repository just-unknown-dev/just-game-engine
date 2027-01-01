// The models and material files a level will draw with as it plays — what
// its prefabs are made of, the ones they hold among them, and what is named
// outright — are on the GPU once SceneLoader.loadAsset returns, and stay
// there when what is not drawn is let go.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show NullGpuDevice, rendererNullShaders;

import 'fixtures.dart';

const _wheelModel = 'assets/models/wheel.glb';
const _person = 'assets/models/person.glb';
const _paint = 'assets/materials/paint.material.json';
const _shirt = 'assets/materials/shirt.material.json';
const _car = 'assets/prefabs/car.prefab.json';
const _wheel = 'assets/prefabs/wheel.prefab.json';
const _scene = 'assets/scenes/city.scene.json';

/// Stands for a kit's settings: what it spawns is in the test.
class SpawnerComponent extends Component {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List text(String text) => utf8.encode(text);

  test("a level's cars and people are loaded with it, and kept", () async {
    final files = <String, Uint8List>{
      cubePath: cubeGlb(),
      _wheelModel: cubeGlb(),
      _person: cubeGlb(),
      _paint: text(const Material3DFile(color: 0xFFFF0000).encode()),
      _shirt: text(const Material3DFile(color: 0xFF00FF00).encode()),
    };
    final engine = Engine(
      config: EngineConfig(
        services: [
          Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders)),
        ],
      ),
      context: EngineContext(bundle: TestBundle(files)),
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    final context = engine.context;
    context.definitions.registerAll([
      ComponentDefinition<SpawnerComponent>(
        type: 'SpawnerComponent',
        id: 'spawner_models_test',
        create: SpawnerComponent.new,
        fields: const [],
      ),
    ]);
    Map<String, dynamic> encoded(Component c) => context.definitions.encode(c)!;
    files[_wheel] = text(
      PrefabFile(
        name: 'Wheel',
        entities: [
          PrefabEntity(
            id: 'top',
            name: 'Wheel',
            components: [
              encoded(TransformComponent()),
              encoded(ModelComponent(model: _wheelModel)),
            ],
          ),
        ],
      ).encode(),
    );
    files[_car] = text(
      PrefabFile(
        name: 'Car',
        entities: [
          PrefabEntity(
            id: 'top',
            name: 'Car',
            components: [
              encoded(TransformComponent()),
              encoded(ModelComponent(model: cubePath, materials: {'*': _paint})),
            ],
          ),
          PrefabEntity(
            id: 'wheel',
            name: 'Wheel',
            parent: 'top',
            prefab: PrefabInstance(path: _wheel),
          ),
        ],
      ).encode(),
    );
    files[_scene] = text(
      jsonEncode(
        sceneJson(context, {
          'Traffic': [SpawnerComponent()],
        }),
      ),
    );
    context.sceneNeeds.register<SpawnerComponent>((_, needs) {
      needs.prefabs.add(_car);
      needs.models.addAll([_person, 'assets/models/gone.glb']);
      needs.materials.add(_shirt);
    });

    await SceneLoader.loadAsset(engine.world, _scene);
    final graphics = engine.graphics3D!;
    final models = graphics.models;
    for (final path in [cubePath, _wheelModel, _person]) {
      expect(models.get(path), isNotNull, reason: path);
    }
    expect(models.errorOf('assets/models/gone.glb'), isNotNull);
    final materials = graphics.sceneRenderer.materials;
    expect(materials.fileOf(_paint)?.color, 0xFFFF0000);
    expect(materials.fileOf(_shirt)?.color, 0xFF00FF00);

    // Nothing of it is drawn yet; the level will.
    engine.releaseUnused();
    expect(models.get(_person), isNotNull);
    expect(models.get(_wheelModel), isNotNull);

    engine.world.destroyAllEntities();
    engine.releaseUnused();
    expect(models.get(_person), isNull);
    expect(models.get(_wheelModel), isNull);
  });
}
