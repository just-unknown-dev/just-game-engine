// A streamed level saved: what the player changed in cells that are loaded,
// in ones that went, and in ones never seen, is there in another session —
// and a game loaded over a running one takes back what was done since.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  final codecs = BuiltInComponents.registry();

  /// A crate with a save ID every 100 m along x, and the player.
  StreamingCut cut() => StreamingBuild.cut(
    scene: 'town',
    header: const {'name': 'town'},
    codecs: codecs,
    groups: [
      StreamingGroup([
        {
          'name': 'Player',
          'components': [
            codecs.encode(TransformComponent()),
            codecs.encode(SaveIdComponent()),
            {
              'type': 'StreamingComponent',
              'fields': {
                'mode': 'alwaysLoaded',
                'layer': '',
                'persist': false,
                'key': '',
              },
            },
          ],
        },
      ], position: Vector3.zero()),
      for (var i = 0; i < 20; i++)
        StreamingGroup(
          [
            {
              'name': 'Crate $i',
              'components': [
                codecs.encode(
                  TransformComponent(position: Vector3(i * 100.0 + 1, 0, 1)),
                ),
                codecs.encode(SaveIdComponent()),
              ],
            },
          ],
          bounds: Aabb3.minMax(
            Vector3(i * 100.0, -1, 0),
            Vector3(i * 100.0 + 2, 0, 2),
          ),
        ),
    ],
  );

  final built = cut();

  /// A session: a world with the level streaming around the player.
  (World, SaveGames, Future<void> Function(double x)) session(SaveStore store) {
    final world = World(extensions: [BuiltInComponents.extension])
      ..initialize();
    addTearDown(world.dispose);
    final eye = Vector3.zero();
    world.addSystem(
      WorldStreamingSystem(
        read: (path) async =>
            jsonEncode(built.cells[path] ?? (throw StateError('no $path'))),
        camera: () => eye,
      ),
    );
    final saves = SaveGames(world: world, store: store)
      ..level = 'town'
      ..openLevel = (world, level) async {
        world.destroyAllEntities();
        SceneLoader.load(world, built.world);
      };
    SceneLoader.load(world, built.world);
    return (
      world,
      saves,
      (x) async {
        eye.x = x;
        for (var i = 0; i < 40; i++) {
          world.update(1 / 60);
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        }
      },
    );
  }

  double? y(World world, int crate) => world
      .findEntityByName('Crate $crate')
      ?.getComponent<TransformComponent>()
      ?.position
      .y;
  void lift(World world, int crate) =>
      world
              .findEntityByName('Crate $crate')!
              .getComponent<TransformComponent>()!
              .position
              .y =
          -5;

  test('saved in one session, quit, loaded in another', () async {
    final store = MemorySaveStore();
    final (world, saves, go) = session(store);
    await go(0);
    lift(world, 0);
    world.destroyEntity(world.findEntityByName('Crate 1')!);
    await go(1500); // Crates 0 and 1 are gone with their cells.
    expect(world.findEntityByName('Crate 0'), isNull);
    expect(world.saveIds.destroyed, {
      'Crate 1',
    }, reason: 'a cell that goes destroys nothing');
    lift(world, 15);
    world.destroyEntity(world.findEntityByName('Crate 14')!);
    world
            .findEntityByName('Player')!
            .getComponent<TransformComponent>()!
            .position
            .x =
        1500;
    await saves.save('s');

    final (next, again, goThere) = session(store);
    await again.load('s');
    expect(
      next
          .findEntityByName('Player')!
          .getComponent<TransformComponent>()!
          .position
          .x,
      1500,
    );
    await goThere(1500);
    expect(y(next, 15), -5);
    expect(next.findEntityByName('Crate 14'), isNull);
    expect(y(next, 16), 0);
    await goThere(0);
    expect(y(next, 0), -5);
    expect(next.findEntityByName('Crate 1'), isNull);
    expect(
      y(next, 0) != null && next.findEntityByName('Crate 15') == null,
      isTrue,
    );
  });

  test(
    'a try again without opening the level: what was done since is taken back',
    () async {
      final (world, saves, go) = session(MemorySaveStore());
      await go(0);
      lift(world, 0);
      final before = saves.capture();
      world
              .findEntityByName('Crate 0')!
              .getComponent<TransformComponent>()!
              .position
              .y =
          -9;
      world.destroyEntity(world.findEntityByName('Crate 1')!);
      await saves.restore(before, reopen: false);
      await go(0);
      expect(y(world, 0), -5);
      expect(y(world, 1), 0, reason: 'its cell loaded again');
      // And one that was destroyed then stays so.
      world.destroyEntity(world.findEntityByName('Crate 1')!);
      final without = saves.capture();
      await go(1500);
      await saves.restore(without, reopen: false);
      await go(0);
      expect(world.findEntityByName('Crate 1'), isNull);
      expect(y(world, 0), -5);
    },
  );
}
