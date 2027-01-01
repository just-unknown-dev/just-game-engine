// Physics3DSystem and entities that say they stay as they are
// (Static3DComponent): their bodies are made and then left alone, on the
// fake backend and on Jolt; a touch, a changed component, a switch and an
// end reach them all the same; one that isn't a static body is followed as
// ever; thousands cost a step next to nothing.

@Tags(['physics3d'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_physics_engine/testing.dart';

const _dt = 1 / 60;

final _backends = <String, Physics3DWorld Function()>{
  'fake': () => FakePhysics3DWorld(Physics3DWorldSettings()),
  'Jolt': () => JoltPhysicsEngine().createWorld(Physics3DWorldSettings()),
};

({World world, Physics3DWorld physics, Physics3DSystem system}) _setUp(
  Physics3DWorld physics,
) {
  final system = Physics3DSystem(physics);
  final world = World()..initialize();
  world.addSystem(system);
  addTearDown(() {
    world.dispose();
    physics.dispose();
  });
  return (world: world, physics: physics, system: system);
}

/// A block 2 m wide, its top at y = 0 (+Y is down).
Entity _block(World world, {double x = 0, List<Component> more = const []}) =>
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(x, 0.5, 0)),
      Cube3DComponent(width: 2, depth: 2),
      Collider3DComponent(shape: Collider3DShape.matchShape),
      Static3DComponent(),
      ...more,
    ], name: 'Block');

Entity _crate(World world, {double x = 0, double y = -2}) =>
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(x, y, 0)),
      Collider3DComponent(),
      RigidBody3DComponent(canSleep: false),
    ], name: 'Crate');

double _y(Entity e) => e.getComponent<TransformComponent>()!.position.y;

void _run(World world, int frames) {
  for (var i = 0; i < frames; i++) {
    world.update(_dt);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final MapEntry(key: name, value: make) in _backends.entries) {
    group('on $name', () {
      test('a static block holds a crate, and is moved by a touch', () {
        final (:world, :physics, :system) = _setUp(make());
        final block = _block(world);
        final crate = _crate(world);
        _run(world, 90);
        expect(_y(crate), closeTo(-0.5, 0.05));
        final body = system.bodyOf(block);
        expect(body, isNot(0));

        // Moved, but nobody said so: it is where it was.
        block.getComponent<TransformComponent>()!.position.y = 2.5;
        _run(world, 60);
        expect(_y(crate), closeTo(-0.5, 0.05));
        block.getComponent<Static3DComponent>()!.touch();
        _run(world, 120);
        expect(_y(crate), closeTo(1.5, 0.05));
        expect(system.bodyOf(block), body, reason: 'the same body, moved');
      });

      test('its shape follows a touch, and a component put in its place', () {
        final (:world, :physics, :system) = _setUp(make());
        final block = _block(world);
        _run(world, 2);
        final first = system.bodyOf(block);
        (block.getComponent<Primitive3DComponent>()! as Cube3DComponent).height = 3;
        _run(world, 2);
        expect(system.bodyOf(block), first);
        block.getComponent<Static3DComponent>()!.touch();
        _run(world, 2);
        final second = system.bodyOf(block);
        expect(second, isNot(first), reason: 'made again, taller');
        block.addComponent(Cube3DComponent(width: 6, depth: 6));
        _run(world, 2);
        expect(system.bodyOf(block), isNot(second), reason: 'no touch needed');
        final crate = _crate(world, x: 2.5);
        _run(world, 90);
        expect(_y(crate), closeTo(-0.5, 0.05), reason: 'on its new edge');
      });

      test('switched off it is gone, switched on it is there again', () {
        final (:world, :physics, :system) = _setUp(make());
        final block = _block(world);
        final other = _block(world, x: 10);
        _run(world, 2);
        final kept = system.bodyOf(other);
        block.isActive = false;
        _run(world, 2);
        expect(system.bodyOf(block), 0);
        block.isActive = true;
        _run(world, 2);
        expect(system.bodyOf(block), isNot(0));
        world.destroyEntity(block);
        _run(world, 2);
        expect(system.bodyOf(block), 0);
        expect(system.bodyOf(other), kept);
        world.destroyAllEntities();
        _run(world, 2);
        expect(system.bodyOf(other), 0);
        // and a new level's are made
        final next = _block(world);
        _run(world, 2);
        expect(system.bodyOf(next), isNot(0));
      });

      test('no longer static, it is followed as any other', () {
        final (:world, :physics, :system) = _setUp(make());
        final block = _block(world);
        final crate = _crate(world);
        _run(world, 90);
        block.removeComponent<Static3DComponent>();
        block.getComponent<TransformComponent>()!.position.y = 2.5;
        _run(world, 120);
        expect(_y(crate), closeTo(1.5, 0.05));
      });

      test('one whose body moves is not left alone', () {
        final (:world, :physics, :system) = _setUp(make());
        final faller = _block(
          world,
          more: [RigidBody3DComponent(canSleep: false)],
        );
        _run(world, 30);
        expect(_y(faller), greaterThan(1));
        // Made static while it falls, it stops, and can be made to go on.
        final rigid = faller.getComponent<RigidBody3DComponent>()!;
        rigid.bodyType = Body3DType.static;
        _run(world, 2);
        final at = _y(faller);
        _run(world, 30);
        expect(_y(faller), at);
      });

      test('the origin moves: it goes along', () {
        final (:world, :physics, :system) = _setUp(make());
        _block(world, x: 1000);
        _run(world, 2);
        world.floatingOrigin.shift(Vector3(1024, 0, 0));
        final crate = _crate(world, x: -24);
        _run(world, 90);
        expect(_y(crate), closeTo(-0.5, 0.05));
      });
    });
  }

  test('an editor showing the world has every one looked at', () {
    final (:world, :physics, :system) = _setUp(
      FakePhysics3DWorld(Physics3DWorldSettings()),
    );
    final block = _block(world);
    final crate = _crate(world);
    _run(world, 90);
    world.staticTouches.watched = true;
    block.getComponent<TransformComponent>()!.position.y = 2.5;
    _run(world, 120);
    expect(_y(crate), closeTo(1.5, 0.05));
  });

  test('ten thousand of them cost a step next to nothing', () {
    final (:world, :physics, :system) = _setUp(
      JoltPhysicsEngine().createWorld(Physics3DWorldSettings()),
    );
    for (var i = 0; i < 10000; i++) {
      final block = _block(world, x: (i % 100) * 3.0);
      block.getComponent<TransformComponent>()!.position.z = (i ~/ 100) * 3.0;
    }
    final clock = Stopwatch()..start();
    world.update(_dt);
    final first = clock.elapsedMicroseconds;
    _run(world, 20);
    clock.reset();
    _run(world, 200);
    final each = clock.elapsedMicroseconds / 200;
    clock.reset();
    _block(world, x: -10);
    world.update(_dt);
    // ignore: avoid_print
    print(
      '10,000 static bodies: ${each.toStringAsFixed(1)} µs a step, '
      '${first ~/ 1000} ms to make, one more ${clock.elapsedMicroseconds} µs',
    );
    expect(each, lessThan(1000));
  });
}
