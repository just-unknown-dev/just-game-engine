// What saving costs the game: 10,000 entities that are all saved. Taking the
// state happens between two frames, so it is the hitch a player could see;
// writing it out goes on beside the game.
@Tags(['perf'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  World level() {
    final world = World(extensions: [BuiltInComponents.extension])
      ..initialize();
    addTearDown(world.dispose);
    for (var i = 0; i < 10000; i++) {
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(i % 100, 0, i / 100)),
        SaveIdComponent(id: 'thing $i'),
        HealthComponent(maxHealth: 100),
        TagComponent('crate'),
      ]);
    }
    return world;
  }

  test('10k entities: the hitch of a save, and loading it', () async {
    final world = level();
    final saves = SaveGames(world: world, store: MemorySaveStore());
    final hitches = <double>[];
    for (var i = 0; i < 6; i++) {
      final sw = Stopwatch()..start();
      final done = saves.save('s');
      hitches.add(sw.elapsedMicroseconds / 1000);
      await done;
    }
    final text = (await saves.store.read('s'))!.length;
    final sw = Stopwatch()..start();
    await saves.load('s');
    final load = sw.elapsedMilliseconds;
    hitches.removeAt(0); // The JIT's.
    hitches.sort();
    debugPrint(
      'SAVE 10k: hitch ${hitches[2].toStringAsFixed(1)} ms (worst ${hitches.last.toStringAsFixed(1)}), '
      '${text ~/ 1024} KB; loaded in $load ms',
    );
    // 34 ms in a profile build on the same computer (JustOpenCity's
    // systems_bench_test).
    expect(hitches[2], lessThan(400));
  });
}
