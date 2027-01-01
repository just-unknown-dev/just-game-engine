// A camera kept out of walls: pulled in front of one between it and its
// target, eased back out once the wall goes, its target's own body never
// in the way.
@Tags(['physics3d'])
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_physics_engine/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late World world;
  late CameraBrain brain;
  late Entity camera;

  setUp(() {
    final physics = FakePhysics3DWorld(Physics3DWorldSettings());
    world = World()..initialize();
    // What tells a car from a wall.
    Physics3D().install(world.context);
    world.addSystem(Physics3DSystem(physics));
    addTearDown(() {
      world.dispose();
      physics.dispose();
    });
    world.createEntityWithComponents([
      TransformComponent(position: Vector3.zero()),
      Collider3DComponent(shape: Collider3DShape.capsule, radius: 0.3, height: 1.8),
      RigidBody3DComponent(bodyType: Body3DType.kinematic),
    ], name: 'Player');
    camera = world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, -3, -8)),
      VirtualCameraComponent(
        follow: const EntityTarget.name('Player'),
        projection: CameraProjection.perspective,
      ),
      OrbitFollowComponent(distance: 8, pitch: 0, yaw: 0, pivot: Vector3(0, -1.5, 0)),
      CameraCollision3DComponent(radius: 0.2, recover: 0.5),
    ], name: 'Cam');
    brain = CameraBrain(OutputCamera(position: Offset.zero, viewportSize: const Size(800, 600)));
    brain.stages.register(const CameraCollision3DStage());
  });

  double cameraZ({double dt = 1 / 60, bool snap = false}) {
    world.update(1 / 60);
    brain.evaluate(world, dt, snap: snap);
    return brain.stateOf(camera)!.z;
  }

  test('clear, the camera stays where the orbit puts it', () {
    expect(cameraZ(snap: true), closeTo(-8, 1e-6));
  });

  test('a wall between pulls it in front of the wall, and it eases back out', () {
    final wall = world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, -1.5, -4)),
      Collider3DComponent(size: Vector3(6, 6, 0.5)),
    ], name: 'Wall');
    final z = cameraZ(snap: true);
    expect(z, greaterThan(-3.75), reason: 'in front of the wall face at -3.75');
    expect(z, lessThan(-3), reason: 'but not on top of the player');

    world.destroyEntity(wall);
    final first = cameraZ();
    expect(first, lessThan(z), reason: 'moving back out');
    expect(first, greaterThan(-8), reason: 'gently, not at once');
    var last = first, most = 0.0;
    for (var i = 0; i < 120; i++) {
      final next = cameraZ();
      most = math.max(most, last - next);
      last = next;
    }
    expect(most, lessThan(0.4), reason: 'and with no jump');
    expect(last, closeTo(-8, 0.01));
  });

  test('it eases the same at 30 and at 144 frames a second', () {
    double after(int frames, double dt) {
      final wall = world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, -1.5, -4)),
        Collider3DComponent(size: Vector3(6, 6, 0.5)),
      ], name: 'Wall');
      cameraZ(snap: true);
      world.destroyEntity(wall);
      var z = 0.0;
      for (var i = 0; i < frames; i++) {
        z = cameraZ(dt: dt);
      }
      return z;
    }

    expect(after(6, 1 / 30), closeTo(after(24, 1 / 120), 0.02));
  });

  test('a target running off pulls it in only when something is in the way', () {
    // The orbit's pivot trails its running target, so the way from the
    // target to the camera lengthens by itself: that is no wall, and the
    // camera stays where the orbit puts it — as a twin with no collision
    // shows.
    camera.getComponent<OrbitFollowComponent>()!.damping = 0.3;
    final twin = world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, -3, -8)),
      VirtualCameraComponent(
        follow: const EntityTarget.name('Player'),
        projection: CameraProjection.perspective,
        // Below the camera tested, which stays live; run all the same.
        priority: -1,
        standbyUpdate: CameraStandbyUpdate.always,
      ),
      OrbitFollowComponent(distance: 8, pitch: 0, yaw: 0, pivot: Vector3(0, -1.5, 0), damping: 0.3),
    ], name: 'Twin');
    final player = world.findEntityByName('Player')!.getComponent<TransformComponent>()!;
    cameraZ(snap: true);
    for (var i = 0; i < 60; i++) {
      player.position.z = 5 * (i + 1) / 60;
      final z = cameraZ(dt: i.isEven ? 1 / 144 : 1 / 48);
      expect(z, closeTo(brain.stateOf(twin)!.z, 1e-9), reason: 'frame $i');
    }
    expect(player.position.z, 5, reason: 'it did run');
  });

  Entity put(String name, Vector3 at, Vector3 size, {bool moves = false}) =>
      world.createEntityWithComponents([
        TransformComponent(position: at),
        Collider3DComponent(size: size),
        if (moves) RigidBody3DComponent(bodyType: Body3DType.kinematic),
      ], name: name);

  test('a car driving through the shot leaves the camera where it is', () {
    cameraZ(snap: true);
    final car = put('Car', Vector3(0, -1.5, -4), Vector3(4, 2, 2), moves: true);
    for (var i = 0; i < 18; i++) {
      expect(cameraZ(), closeTo(-8, 1e-6), reason: 'frame $i');
    }
    world.destroyEntity(car);
    for (var i = 0; i < 60; i++) {
      expect(cameraZ(), closeTo(-8, 1e-6), reason: 'after it, frame $i');
    }
  });

  test('a car that stops there brings it in, a little each frame', () {
    cameraZ(snap: true);
    put('Car', Vector3(0, -1.5, -4), Vector3(4, 2, 2), moves: true);
    var last = -8.0, most = 0.0;
    for (var i = 0; i < 120; i++) {
      final z = cameraZ();
      expect(z, greaterThanOrEqualTo(last - 1e-9), reason: 'only ever in');
      most = math.max(most, z - last);
      last = z;
    }
    expect(last, closeTo(-2.8, 0.05), reason: 'in front of the car');
    expect(most, lessThan(0.4), reason: 'five metres, and no jump among them');
  });

  test('a lamp post the view turns past does not move it; a wall does', () {
    cameraZ(snap: true);
    final post = put('Post', Vector3(0, -1.5, -3), Vector3(0.2, 6, 0.2));
    for (var i = 0; i < 18; i++) {
      expect(cameraZ(), closeTo(-8, 1e-6), reason: 'frame $i');
    }
    world.destroyEntity(post);
    for (var i = 0; i < 30; i++) {
      cameraZ();
    }
    put('Wall', Vector3(0, -1.5, -4), Vector3(6, 6, 0.5));
    expect(cameraZ(), greaterThan(-3.75), reason: 'at once');
  });

  test('the corner of a wall brings it in without a jump', () {
    cameraZ(snap: true);
    // Ends 0.3 m past the way to the camera.
    put('Wall', Vector3(-2.7, -1.5, -4), Vector3(6, 6, 0.5));
    final first = cameraZ();
    expect(first, greaterThan(-8));
    expect(first, lessThan(-6), reason: 'on its way, not there yet');
    for (var i = 0; i < 20; i++) {
      cameraZ();
    }
    expect(cameraZ(), greaterThan(-3.85));
  });

  test('behind a car that passes, a wall still holds the camera', () {
    put('Wall', Vector3(0, -1.5, -6), Vector3(6, 6, 0.5));
    final z = cameraZ(snap: true);
    expect(z, greaterThan(-5.75));
    final car = put('Car', Vector3(0, -1.5, -3), Vector3(4, 2, 1), moves: true);
    for (var i = 0; i < 12; i++) {
      expect(cameraZ(), closeTo(z, 1e-6), reason: 'frame $i');
    }
    world.destroyEntity(car);
    expect(cameraZ(), closeTo(z, 1e-6));
  });

  test("its target's own body is not in the way", () {
    // The orbit circles a point inside the player's capsule.
    camera.getComponent<OrbitFollowComponent>()!.pivot.setValues(0, -0.9, 0);
    expect(cameraZ(snap: true), closeTo(-8, 1e-6));
  });

  test('registered for every brain of an engine by the extension', () {
    final context = EngineContext();
    Physics3D().install(context);
    expect(context.cameraRegistries.stages.stageFor(CameraCollision3DComponent()), isA<CameraCollision3DStage>());
    expect(context.definitions.definitionFor(CameraCollision3DComponent()), isNotNull);
  });
}
