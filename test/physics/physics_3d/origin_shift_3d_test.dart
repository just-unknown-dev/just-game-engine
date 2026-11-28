@Tags(['physics3d'])
library;

// 3-D physics through a shift of the world's origin, on Jolt: a box asleep
// on a floor stays asleep where it is; a platform moved by gameplay is not
// flung across the shift; a weight held to the world by a joint stays held
// at the shifted anchor; a body flying goes on at its own speed, not a
// millimetre gained or lost.
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

const _dt = 1 / 60;
final _backend = JoltPhysicsEngine();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bodies move with the world, asleep, unflung, still held', () {
    final physics = _backend.createWorld(Physics3DWorldSettings());
    final world = World()..initialize();
    world.addSystem(Physics3DSystem(physics));
    addTearDown(() {
      world.dispose();
      physics.dispose();
    });
    // a floor (its top at y = 0; +Y is down), a box on it
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0.5, 0)),
      Collider3DComponent(size: Vector3(40, 1, 40)),
    ], name: 'Floor');
    final box = world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, -0.5, 0)),
      Collider3DComponent(),
      RigidBody3DComponent(),
    ], name: 'Box');
    final platform = world.createEntityWithComponents([
      TransformComponent(position: Vector3(8, -3, 0)),
      Collider3DComponent(size: Vector3(2, 0.2, 2)),
      RigidBody3DComponent(bodyType: Body3DType.kinematic),
    ], name: 'Platform');
    final weight = world.createEntityWithComponents([
      TransformComponent(position: Vector3(-6, -5, 0)),
      Collider3DComponent(size: Vector3(0.5, 0.5, 0.5)),
      RigidBody3DComponent(canSleep: false),
      PointJoint3DComponent(),
    ], name: 'Weight');
    final dart = world.createEntityWithComponents([
      TransformComponent(position: Vector3(1020, -20, -500)), // a kilometre out: the shift brings it home
      Collider3DComponent(size: Vector3(0.2, 0.2, 0.2)),
      RigidBody3DComponent(gravityScale: 0, linearDamping: 0, canSleep: false, initialVelocity: Vector3(3, 0, -2)),
    ], name: 'Dart');
    final p = platform.getComponent<TransformComponent>()!;
    void run(int frames) {
      for (var i = 0; i < frames; i++) {
        p.position.x += _dt; // gameplay moves it, a metre a second
        world.update(_dt);
      }
    }

    run(150);
    final boxT = box.getComponent<TransformComponent>()!;
    final rigid = box.getComponent<RigidBody3DComponent>()!;
    expect(rigid.isAwake, isFalse, reason: 'it came to rest');
    final rest = Vector3.copy(boxT.position);
    final held = Vector3.copy(weight.getComponent<TransformComponent>()!.position);

    final flying = Vector3.copy(dart.getComponent<TransformComponent>()!.position);

    final by = Vector3(1024, 0, -512);
    world.floatingOrigin.shift(by);
    run(1);
    expect(rigid.isAwake, isFalse, reason: 'not woken by the shift');
    expect(boxT.position.x, closeTo(rest.x - 1024, 1e-3));
    expect(boxT.position.z, closeTo(rest.z + 512, 1e-3));
    final v = platform.getComponent<RigidBody3DComponent>()!.linearVelocity;
    expect(v.length, lessThan(2), reason: 'the platform keeps its own speed, not the shift as one');
    run(59);
    final d = dart.getComponent<TransformComponent>()!.position;
    expect(d.x, closeTo(flying.x - 1024 + 3, 1e-4), reason: 'a second on at 3 m/s along x');
    expect(d.z, closeTo(flying.z + 512 - 2, 1e-4));
    expect(dart.getComponent<RigidBody3DComponent>()!.linearVelocity.x, closeTo(3, 1e-4));
    expect(boxT.position.x, closeTo(rest.x - 1024, 1e-3), reason: 'it stays put');
    expect(boxT.position.y, closeTo(rest.y, 1e-3));
    final w = weight.getComponent<TransformComponent>()!.position;
    expect(w.x, closeTo(held.x - 1024, 0.05), reason: 'held at the anchor, shifted');
    expect(w.y, closeTo(held.y, 0.05));
    expect(w.z, closeTo(held.z + 512, 0.05));
  });
}
