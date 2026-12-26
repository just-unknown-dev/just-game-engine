// What thinking costs a frame: 200 guards with eyes, ears, a squad and a
// tree that patrols, goes after what it sees and takes turns to attack.
@Tags(['perf'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

BtNode _guard() => BtSelector()
  ..children = [
    BtSequence()
      ..decorators = [BtCompare('target', takesOver: true)]
      ..services = [BtMeasure('targetAt', 'far')]
      ..children = [
        BtMoveTo('targetAt', speed: 4, within: 8),
        BtFace('targetAt'),
        BtWait(0.4)..decorators = [BtToken('attack', most: 3)],
      ],
    BtSequence()
      ..children = [
        BtFindPlace('place', radius: 12),
        BtMoveTo('place', speed: 2),
        BtWait(1, spread: 2),
      ],
  ];

void main() {
  for (final near in [true, false]) {
    test('200 agents, ${near ? 'all near' : 'spread over 600 m'}', () {
      final world = World(extensions: [BuiltInComponents.extension])
        ..sceneMode = SceneMode.threeD
        ..initialize();
      addTearDown(world.dispose);
      final trees = BehaviorTreeSystem(focus: Vector3.zero);
      final senses = SensesSystem();
      world
        ..addSystem(trees)
        ..addSystem(senses);
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0, 5)),
        TagComponent('player'),
      ]);
      final apart = near ? 4.0 : 30.0;
      for (var i = 0; i < 200; i++) {
        world.createEntityWithComponents([
          TransformComponent(
            position: Vector3(
              (i % 20 - 10) * apart,
              0,
              (i ~/ 20 - 5) * apart * 2,
            ),
          ),
          SensesComponent(),
          SquadComponent(squad: 'squad ${i ~/ 6}'),
          BehaviorTreeComponent.of(_guard(), seed: i + 1),
        ]);
      }
      double step() {
        final sw = Stopwatch()..start();
        senses.update(1 / 60);
        trees.update(1 / 60);
        return sw.elapsedMicroseconds / 1000;
      }

      for (var i = 0; i < 600; i++) {
        step();
      }
      final times = [for (var i = 0; i < 600; i++) step()]..sort();
      final middle = times[300], worst = times[594];
      debugPrint(
        'AI 200 agents ${near ? 'near' : 'spread'}: '
        '${middle.toStringAsFixed(2)} ms a step, worst in a hundred '
        '${worst.toStringAsFixed(2)}',
      );
      // Well under a millisecond here. The room is for a busy computer.
      expect(middle, lessThan(2));
    });
  }
}
