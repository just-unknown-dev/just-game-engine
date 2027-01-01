// A hinge on both backends: a pendulum swings about its pivot at the
// length it was hung; limits stop it; a motor turns it; saved and read
// back.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _frame = 1 / 60;

final _backends = <String, Physics2DEngine Function()>{
  'native': PhysicsEngineFactory.create2D,
  'pure Dart': Physics2DEngine.pureDart,
};

void main() {
  for (final MapEntry(key: name, value: engine) in _backends.entries) {
    group(name, () {
      late World world;
      late Physics2DEngine physics;

      HingeJoint2DComponent hang({double gravity = 981}) {
        physics = engine()..initialize();
        physics.setGravity(0, gravity);
        world = World()..initialize();
        world.addSystem(Physics2DSystem(physics));
        addTearDown(() {
          world.dispose();
          physics.dispose();
        });
        final hinge = HingeJoint2DComponent(
          connectedBody: const EntityTarget.name('Bob'),
        );
        world.createEntityWithComponents([
          TransformComponent(),
          RigidBody2DComponent(bodyType: Body2DType.static),
          Collider2DComponent(size: Vector2(4, 4)),
          hinge,
        ], name: 'Pivot');
        // Hung out to the side, 50 away: it swings down.
        world.createEntityWithComponents([
          TransformComponent(position: Vector3(50, 0, 0)),
          RigidBody2DComponent(),
          Collider2DComponent(shape: Collider2DShape.circle, radius: 5),
        ], name: 'Bob');
        return hinge;
      }

      Vector3 bob() => world
          .findEntityByName('Bob')!
          .getComponent<TransformComponent>()!
          .position;

      test('a pendulum swings about its pivot at its length', () {
        hang();
        var lowest = 0.0;
        for (var i = 0; i < 40; i++) {
          world.update(_frame);
          final p = bob();
          expect(
            math.sqrt(p.x * p.x + p.y * p.y),
            closeTo(50, name == 'native' ? 1 : 8),
          );
          lowest = math.max(lowest, p.y);
        }
        expect(lowest, greaterThan(30), reason: 'it swung down');
      });

      test('limits stop it', () {
        hang()
          ..useLimits = true
          ..minAngle = -30
          ..maxAngle = 30;
        for (var i = 0; i < 60; i++) {
          world.update(_frame);
        }
        final p = bob();
        final held = math.atan2(p.y, p.x) * 180 / math.pi;
        expect(held, lessThan(30 + (name == 'native' ? 3 : 15)));
      });

      test('a motor turns it: less than nought, anticlockwise on screen', () {
        hang(gravity: 0)
          ..enableMotor = true
          ..motorMaxTorque = 1e9
          ..motorSpeed = -90;
        for (var i = 0; i < 30; i++) {
          world.update(_frame);
        }
        final p = bob();
        final turned = math.atan2(p.y, p.x) * 180 / math.pi;
        expect(turned, closeTo(-45, name == 'native' ? 5 : 25));
      });
    });
  }

  test('saved and read back', () {
    final definition = Physics2DDefinitions.hingeJoint;
    final hinge = HingeJoint2DComponent(
      connectedBody: const EntityTarget.name('Door'),
      useLimits: true,
      minAngle: -10,
      maxAngle: 100,
      enableMotor: true,
      motorSpeed: 45,
    );
    final json = definition.encode(hinge);
    final back = definition.decode(json);
    expect(back.connectedBody.value, 'Door');
    expect(back.useLimits, isTrue);
    expect(back.maxAngle, 100);
    expect(back.motorSpeed, 45);
  });
}
