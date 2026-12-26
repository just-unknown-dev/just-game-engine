// Bodies in a saved game: a thrown one flies on from where it was, and a
// fallen one stays down, in a new world and in the one still running.
@Tags(['physics3d'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

final _jolt = JoltPhysicsEngine();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final threeD in [false, true]) {
    test('in ${threeD ? '3-D' : '2-D'}', () async {
      World make() {
        final world = World(extensions: [BuiltInComponents.extension])
          ..initialize();
        if (threeD) {
          Physics3D.registerDefinitions(world.context);
          final physics = _jolt.createWorld(Physics3DWorldSettings());
          world.addSystem(Physics3DSystem(physics));
          addTearDown(physics.dispose);
        } else {
          final physics = Physics2DEngine.pureDart()
            ..initialize()
            ..setGravity(0, 9.81);
          world.addSystem(Physics2DSystem(physics));
          addTearDown(physics.dispose);
        }
        addTearDown(world.dispose);
        world.createEntityWithComponents([
          TransformComponent(position: Vector3(0, -50, 0)),
          SaveIdComponent(),
          if (threeD) ...[
            RigidBody3DComponent(initialVelocity: Vector3(8, -6, 0)),
            Collider3DComponent(),
          ] else ...[
            RigidBody2DComponent(initialVelocity: const Offset(8, -6)),
            Collider2DComponent(size: Vector2(1, 1)),
          ],
        ], name: 'Ball');
        return world;
      }

      Vector3 at(World world) => world
          .findEntityByName('Ball')!
          .getComponent<TransformComponent>()!
          .position;
      void run(World world, int steps) {
        for (var i = 0; i < steps; i++) {
          world.update(1 / 60);
        }
      }

      final world = make();
      run(world, 30);
      final saved =
          jsonDecode(jsonEncode(WorldSnapshot.take(world)))
              as Map<String, dynamic>;
      run(world, 30);
      final then = Vector3.copy(at(world));
      expect(then.x, greaterThan(6), reason: 'it flies');

      final next = make();
      await WorldSnapshot.restore(next, saved);
      run(next, 30);
      expect(at(next).x, closeTo(then.x, 0.05));
      expect(at(next).y, closeTo(then.y, 0.05));

      // On the spot, over the body that flew on.
      await WorldSnapshot.restore(world, saved);
      run(world, 30);
      expect(at(world).x, closeTo(then.x, 0.05));
      expect(at(world).y, closeTo(then.y, 0.05));
    });
  }
}
