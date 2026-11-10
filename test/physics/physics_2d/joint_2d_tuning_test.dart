// A joint's motor, spring and limits change on the joint as it is, on both
// backends: they once made the joint again, where its bodies were at that
// moment, so a wheel hanging on its spring took its sagged place as the
// spring's rest each time (a car driven with the keys sank, a little more
// at every press) and a slider's limits moved with it.

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _frame = 1 / 60;

final _backends = <String, Physics2DEngine Function()>{
  'native': PhysicsEngineFactory.create2D,
  'pure Dart': Physics2DEngine.pureDart,
};

({World world, Physics2DEngine physics}) _setUp(
  Physics2DEngine engine, {
  double gravityY = 981,
}) {
  final physics = engine..initialize();
  physics.setGravity(0, gravityY);
  final world = World()..initialize();
  world.addSystem(Physics2DSystem(physics));
  addTearDown(() {
    world.dispose();
    physics.dispose();
  });
  return (world: world, physics: physics);
}

void _step(World world, [int frames = 1]) {
  for (var i = 0; i < frames; i++) {
    world.update(_frame);
  }
}

TransformComponent _t(Entity e) => e.getComponent<TransformComponent>()!;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final MapEntry(key: name, value: make) in _backends.entries) {
    group('on $name', () {
      /// A wheel hanging on a soft spring under a fixed frame.
      ({World world, WheelJoint2DComponent joint, Entity wheel}) hanging({
        double gravityY = 981,
      }) {
        final (:world, physics: _) = _setUp(make(), gravityY: gravityY);
        final joint = WheelJoint2DComponent(
          connectedBody: const EntityTarget.name('Wheel'),
          stiffness: 3,
          damping: 1,
          enableMotor: false,
          motorSpeed: 0,
          motorMaxTorque: 1e6,
        );
        world.createEntityWithComponents([
          TransformComponent(),
          RigidBody2DComponent(bodyType: Body2DType.static),
          Collider2DComponent(size: Vector2(10, 10)),
          joint,
        ], name: 'Frame');
        final wheel = world.createEntityWithComponents([
          TransformComponent(position: Vector3(0, 40, 0)),
          RigidBody2DComponent(linearDamping: 0, canSleep: false),
          Collider2DComponent(shape: Collider2DShape.circle, radius: 10),
        ], name: 'Wheel');
        return (world: world, joint: joint, wheel: wheel);
      }

      test('a wheel whose motor changes keeps its spring where it was', () {
        final (:world, :joint, :wheel) = hanging();
        _step(world, 180);
        final settled = _t(wheel).position.y;
        expect(settled, greaterThan(41), reason: 'it hangs on the spring');

        // Driven back and forth, as keys do, then let go.
        for (var i = 0; i < 20; i++) {
          joint
            ..enableMotor = true
            ..motorSpeed = i.isEven ? 3 : -3;
          _step(world, 6);
        }
        joint.enableMotor = false;
        _step(world, 180);
        expect(_t(wheel).position.y, closeTo(settled, 1.5));
      });

      test('a wheel whose spring changes keeps its rest', () {
        final (:world, :joint, :wheel) = hanging();
        _step(world, 180);
        final settled = _t(wheel).position.y;
        for (var i = 0; i < 10; i++) {
          joint.damping = i.isEven ? 0.9 : 1.0;
          _step(world, 6);
        }
        _step(world, 180);
        expect(_t(wheel).position.y, closeTo(settled, 1.5));
      });

      test(
        'a motor changed while it runs turns the wheel at its new speed',
        () {
          final (:world, :joint, :wheel) = hanging(gravityY: 0);
          final rigid = wheel.getComponent<RigidBody2DComponent>()!;
          joint
            ..enableMotor = true
            ..motorSpeed = 2;
          _step(world, 30);
          expect(rigid.angularVelocity, closeTo(2, 0.1));
          joint.motorSpeed = -5;
          _step(world, 30);
          expect(rigid.angularVelocity, closeTo(-5, 0.1));
          joint.enableMotor = false;
          rigid.setAngularVelocity(1);
          _step(world, 30);
          expect(rigid.angularVelocity, closeTo(1, 0.1), reason: 'free');
        },
      );

      test('a slider whose motor changes keeps its limits', () {
        final (:world, physics: _) = _setUp(make(), gravityY: 0);
        final slider = SliderJoint2DComponent(
          connectedBody: const EntityTarget.name('Car'),
          useLimits: true,
          minPosition: -20,
          maxPosition: 20,
          enableMotor: true,
          motorSpeed: 200,
          motorMaxForce: 1e6,
        );
        world.createEntityWithComponents([
          TransformComponent(),
          RigidBody2DComponent(bodyType: Body2DType.static),
          Collider2DComponent(size: Vector2(10, 10)),
          slider,
        ], name: 'Rail');
        final car = world.createEntityWithComponents([
          TransformComponent(position: Vector3(0, 40, 0)),
          RigidBody2DComponent(linearDamping: 0, canSleep: false),
          Collider2DComponent(size: Vector2(10, 10)),
        ], name: 'Car');
        // Pushed to the far end, then pushed on harder and harder: the
        // limit stays where it was.
        for (var i = 0; i < 20; i++) {
          slider.motorSpeed = 200 + i * 10.0;
          _step(world, 6);
        }
        expect(_t(car).position.x, closeTo(20, 1.5));
        slider.motorSpeed = -200;
        _step(world, 60);
        expect(_t(car).position.x, closeTo(-20, 1.5));
      });
    });
  }
}
