// What a level makes as it plays is read while it loads: a component says
// what it will need, SceneLoader.loadAsset reads it before the level's
// entities are there, readers get their share once the prefabs are in, and
// a file that cannot be read holds nothing up.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _enemy = 'enemy.prefab.json';
const _scene = 'assets/scenes/arena.scene.json';

/// Spawns [enemies] as the level plays.
class WaveComponent extends Component {
  WaveComponent({List<String>? enemies}) : enemies = enemies ?? [];

  List<String> enemies;
}

final _wave = ComponentDefinition<WaveComponent>(
  type: 'WaveComponent',
  id: 'wave_needs_test',
  create: WaveComponent.new,
  fields: [
    FieldDefinition(
      name: 'enemies',
      kind: FieldTypes.text,
      read: (c) => (c as WaveComponent).enemies.join(','),
      write: (c, v) => (c as WaveComponent).enemies = '$v'.split(','),
    ),
  ],
);

final class _Bundle extends CachingAssetBundle {
  _Bundle(this.files);

  final Map<String, String> files;

  @override
  Future<ByteData> load(String key) async =>
      ByteData.sublistView(utf8.encode(files[key]!));
}

String _json() => jsonEncode({
  'version': SceneFormat.current,
  'name': 'arena',
  'mode': '3d',
  'entities': [
    {
      'name': 'Waves',
      'components': [
        {
          'type': 'WaveComponent',
          'fields': {'enemies': _enemy},
        },
      ],
    },
  ],
});

void main() {
  late World world;
  late List<String> reads;
  late Completer<void> gate;

  setUp(() {
    world = World(
      context: EngineContext(
        bundle: _Bundle({_scene: _json()}),
        extensions: [BuiltInComponents.extension],
      ),
    );
    addTearDown(world.context.dispose);
    addTearDown(world.dispose);
    world.context.definitions.registerAll([_wave]);
    reads = [];
    gate = Completer();
    world.context.overrideLoaders(
      prefabs: (path) async {
        reads.add(path);
        await gate.future;
        if (path != _enemy) throw StateError('No file $path');
        return PrefabFile(
          name: 'Enemy',
          entities: [
            PrefabEntity(
              id: 'top',
              name: 'Enemy',
              components: const [
                {'type': 'TransformComponent', 'fields': <String, dynamic>{}},
              ],
            ),
          ],
        );
      },
    );
    world.context.sceneNeeds.register<WaveComponent>(
      (wave, needs) => needs.prefabs.addAll(wave.enemies),
    );
  });

  test('a level is there once what it will spawn is read', () async {
    var loaded = false;
    final loading = SceneLoader.loadAsset(
      world,
      _scene,
    ).whenComplete(() => loaded = true);
    await pumpEventQueue();
    expect(reads, [_enemy]);
    expect(loaded, isFalse);
    expect(world.entities, isEmpty, reason: 'whole, or not yet');

    gate.complete();
    expect((await loading).single.name, 'Waves');
    expect(world.context.prefabLibrary.loaded(_enemy), isNotNull);
  });

  test('needs: false makes it without waiting', () async {
    final made = await SceneLoader.loadAsset(world, _scene, needs: false);
    expect(made, hasLength(1));
    expect(reads, isEmpty);
  });

  test('readers get their share after the prefabs', () async {
    final seen = <SceneNeeds>[];
    final needs = world.context.sceneNeeds
      ..addReader('models', (needs) async {
        expect(world.context.prefabLibrary.loaded(_enemy), isNotNull);
        seen.add(needs);
      });
    gate.complete();
    await SceneLoader.loadAsset(world, _scene);
    expect(seen.single.prefabs, {_enemy});

    needs.removeReader('models');
    await SceneLoader.loadAsset(world, _scene);
    expect(seen, hasLength(1));
  });

  test('a missing file holds nothing up', () async {
    gate.complete();
    world.context.sceneNeeds.register<WaveComponent>(
      (wave, needs) => needs.prefabs.add('gone.prefab.json'),
    );
    expect(await SceneLoader.loadAsset(world, _scene), hasLength(1));
    expect(
      world.context.prefabLibrary.errorOf('gone.prefab.json'),
      isNotNull,
    );
  });

  test('a level made in code says the same, switched off or not', () async {
    world.createEntityWithComponents([
      WaveComponent(enemies: [_enemy]),
    ]).isActive = false;
    final needs = world.context.sceneNeeds;
    expect(needs.ofWorld(world).prefabs, {_enemy});
    gate.complete();
    await needs.loadFor(world);
    expect(world.context.prefabLibrary.loaded(_enemy), isNotNull);
  });
}
