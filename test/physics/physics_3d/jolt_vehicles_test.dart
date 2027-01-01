// Wheeled vehicles through Physics3DSystem on Jolt: a car entity (a body, a
// collider and a WheeledVehicle3DComponent) settles on its wheels, drives
// where its throttle and steering say, reads back its speed and gear, puts
// its wheel entities on its wheels, is made again when a setting changes,
// and goes with its body.

@Tags(['physics3d'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

const _dt = 1 / 60;
final _backend = JoltPhysicsEngine();

World _world() {
  final physics = _backend.createWorld(Physics3DWorldSettings());
  final world = World()..initialize();
  world.addSystem(Physics3DSystem(physics));
  addTearDown(() {
    world.dispose();
    physics.dispose();
  });
  // The ground, its top at y = 0 (+Y is down).
  world.createEntityWithComponents([
    TransformComponent(position: Vector3(0, 0.5, 0)),
    Collider3DComponent(size: Vector3(200, 1, 200)),
    RigidBody3DComponent(bodyType: Body3DType.static, friction: 1),
  ], name: 'Ground');
  return world;
}

/// A 1200 kg car facing -Z, its body 1 m above the ground, and its four
/// wheels' entities under it.
(Entity, WheeledVehicle3DComponent, List<Entity>) _car(World world) {
  final vehicle = WheeledVehicle3DComponent(
    frontWheel: Vector3(0.9, 0, -1.4),
    rearWheel: Vector3(0.9, 0, 1.4),
    frontWheelRadius: 0.35,
    rearWheelRadius: 0.35,
    suspensionMinLength: 0.3,
    suspensionMaxLength: 0.5,
    centerOfMassOffset: Vector3(0, 0.2, 0),
  );
  final car = world.createEntityWithComponents([
    TransformComponent(position: Vector3(0, -1, 0)),
    Collider3DComponent(size: Vector3(1.8, 0.5, 4)),
    RigidBody3DComponent(mass: 1200, canSleep: false),
    vehicle,
  ], name: 'Car');
  final wheels = [
    for (var i = 0; i < 4; i++)
      world.createEntityWithComponents([
        TransformComponent(),
        ParentComponent(parentId: car.id),
        VehicleWheel3DComponent(wheel: i),
      ], name: 'Wheel $i'),
  ];
  return (car, vehicle, wheels);
}

void _run(World world, int frames, [void Function()? each]) {
  for (var i = 0; i < frames; i++) {
    each?.call();
    world.update(_dt);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('it settles on its wheels and drives where it is told', () {
    final world = _world();
    final (car, vehicle, wheels) = _car(world);
    _run(world, 90);
    expect(vehicle.vehicle, isNot(0));
    expect(vehicle.wheelsOnGround, 4);
    expect(vehicle.state.wheels, hasLength(4));
    final t = car.getComponent<TransformComponent>()!;
    final start = Vector3.copy(t.position);

    _run(world, 180, () => vehicle.throttle = 1);
    expect(vehicle.forwardSpeed, greaterThan(5));
    expect(vehicle.gear, greaterThanOrEqualTo(1));
    expect(vehicle.rpm, greaterThan(1000));
    expect(t.position.z, lessThan(start.z - 5), reason: 'forward is -Z');

    final before = Vector3.copy(t.position);
    _run(world, 120, () {
      vehicle
        ..throttle = 0.6
        ..steering = 1;
    });
    expect(t.position.x, lessThan(before.x - 1), reason: 'its right is -X');

    // Each wheel's entity sits on its wheel: the left ones on +X of the car.
    for (var i = 0; i < 4; i++) {
      final w = wheels[i].getComponent<TransformComponent>()!;
      final wheel = vehicle.state.wheels[i];
      expect(w.position.x, closeTo(wheel.position.x, 1e-4));
      expect(w.position.z, closeTo(wheel.position.z, 1e-4));
      expect(w.position.y, greaterThan(t.position.y - 0.1), reason: 'low');
    }
  });

  test('brakes stop it; a reset stops its engine', () {
    final world = _world();
    final (_, vehicle, _) = _car(world);
    _run(world, 150, () => vehicle.throttle = 1);
    expect(vehicle.forwardSpeed, greaterThan(3));
    _run(world, 240, () {
      vehicle
        ..throttle = 0
        ..brake = 1;
    });
    expect(vehicle.forwardSpeed.abs(), lessThan(0.5));
    vehicle
      ..brake = 0
      ..reset();
    _run(world, 1);
    expect(vehicle.resetPending, isFalse);
    expect(vehicle.rpm, lessThan(1100));
  });

  test('a changed setting makes it again; it goes with its body', () {
    final world = _world();
    final (car, vehicle, _) = _car(world);
    _run(world, 10);
    final first = vehicle.vehicle;
    expect(first, isNot(0));
    vehicle.engineTorque = 800;
    _run(world, 1);
    expect(vehicle.vehicle, isNot(0));
    expect(vehicle.vehicle, isNot(first));

    car.removeComponent<RigidBody3DComponent>();
    car.removeComponent<Collider3DComponent>();
    _run(world, 1);
    expect(vehicle.vehicle, 0);
    expect(vehicle.state.wheels, isEmpty);
  });
}
