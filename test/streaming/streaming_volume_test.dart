// Sub-levels by volume, in a world with no streamed level: a cave's scene
// loads while the camera is in its box (or within its margin) and goes
// once it has left; placed by a turned volume it is turned with it; an
// entity in it marked to persist comes back as left; loadAround waits for
// a sub-level whose box holds the place.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  final codecs = BuiltInComponents.registry();
  late World world;
  late Vector3 eye;
  late Map<String, String> files;

  Map<String, dynamic> entry(String name, double x, double z, {bool persist = false, String? parent}) => {
    'name': name,
    'parentName': ?parent,
    'components': [
      codecs.encode(TransformComponent(position: Vector3(x, 0, z)))!,
      if (persist) codecs.encode(StreamingComponent(persist: true))!,
    ],
  };

  setUp(() {
    world = World(extensions: [BuiltInComponents.extension]);
    eye = Vector3.zero();
    files = {
      'assets/scenes/cave.scene.json': jsonEncode({
        'version': SceneFormat.current,
        'entities': [
          entry('Rock', 1, 0),
          entry('Chest', 2, 0, persist: true),
          entry('Lid', 2, 0, persist: true, parent: 'Chest'),
        ],
      }),
    };
    world.addSystem(WorldStreamingSystem(read: (path) async => files[path] ?? (throw StateError(path)), camera: () => eye));
  });

  Entity volume({double x = 100, bool relative = false, double turn = 0}) {
    final t = TransformComponent(position: Vector3(x, 0, 0));
    if (turn != 0) t.setRotation(Quaternion.axisAngle(Vector3(0, 1, 0), turn));
    return world.createEntityWithComponents([
      t,
      StreamingVolumeComponent(scene: 'assets/scenes/cave.scene.json', size: Vector3(20, 10, 20), margin: 5, relative: relative),
    ], name: 'Cave');
  }

  Future<void> run(int frames) async {
    for (var i = 0; i < frames; i++) {
      world.update(1 / 60);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
    }
  }

  bool has(String name) => world.findEntityByName(name) != null;

  test('loads in its box and its margin, goes once left', () async {
    volume();
    await run(10);
    expect(has('Rock'), isFalse, reason: 'the camera is 85 m off');
    eye.setValues(87, 0, 0); // 3 m outside: within the margin
    await run(10);
    expect(has('Rock') && has('Chest') && has('Lid'), isTrue);
    expect(world.findEntityByName('Rock')!.getComponent<TransformComponent>()!.position.x, 1, reason: 'where it was made');
    expect(world.findEntityByName('Lid')!.getComponent<ParentComponent>()?.parentId, world.findEntityByName('Chest')!.id);
    eye.setValues(85, 0, 0); // 5 m out: kept (half as far again plus 2 m)
    await run(10);
    expect(has('Rock'), isTrue);
    eye.setValues(0, 0, 0);
    await run(10);
    expect(has('Rock') || has('Chest'), isFalse);
  });

  test('placed as a turned volume', () async {
    volume(relative: true, turn: math.pi / 2);
    eye.setValues(100, 0, 0);
    await run(10);
    final rock = world.findEntityByName('Rock')!.getComponent<TransformComponent>()!.position;
    final expected = Vector3(1, 0, 0);
    Quaternion.axisAngle(Vector3(0, 1, 0), math.pi / 2).rotate(expected);
    expect(rock.x, closeTo(100 + expected.x, 1e-9));
    expect(rock.z, closeTo(expected.z, 1e-9));
    expect(expected.z.abs(), closeTo(1, 1e-9), reason: 'turned a quarter: across x');
  });

  test('what persists in it comes back as left', () async {
    volume();
    eye.setValues(100, 0, 0);
    await run(10);
    world.findEntityByName('Chest')!.getComponent<TransformComponent>()!.position.y = -3;
    world.destroyEntity(world.findEntityByName('Lid')!);
    eye.setValues(0, 0, 0);
    await run(10);
    final store = WorldStreamingSystem.of(world)!.store;
    expect(store.saved.keys, containsAll(['assets/scenes/cave.scene.json#0.1', 'assets/scenes/cave.scene.json#0.2']));
    eye.setValues(100, 0, 0);
    await run(10);
    expect(world.findEntityByName('Chest')!.getComponent<TransformComponent>()!.position.y, -3);
    expect(has('Lid'), isFalse);
  });

  test('loadAround waits for a sub-level holding the place', () async {
    volume();
    await run(3);
    var done = false;
    unawaited(WorldStreamingSystem.of(world)!.store.loadAround(Vector3(100, 0, 0), fast: true).then((_) => done = true));
    await run(1);
    expect(done, isFalse);
    await run(10);
    expect(done, isTrue);
    expect(has('Rock'), isTrue);
  });
}
