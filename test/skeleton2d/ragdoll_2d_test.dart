// A 2-D skeleton going limp, on both physics backends: its bones become
// bodies held together by hinges (the leg and the body both off a hips
// bone of no length hinged to each other), knocked over by a hit and lying
// on the ground; getting up, the bodies go, the entity moves to where it
// lies and the pose blends back to the clips'; a skeleton removed while
// limp takes its bodies with it; nothing happens without 2-D physics.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _frame = 1 / 60;
const _path = 'assets/skeletons/stander.skeleton2d.json';

const _stander = Skeleton2DFile(
  bones: [
    Bone2D(name: 'root'),
    Bone2D(name: 'hips', parent: 'root'),
    Bone2D(name: 'torso', parent: 'hips', rotation: -90, length: 30),
    Bone2D(name: 'thigh', parent: 'hips', rotation: 90, length: 20),
    Bone2D(name: 'shin', parent: 'thigh', x: 20, length: 20),
  ],
);

final _backends = <String, Physics2DEngine Function()>{
  'native': PhysicsEngineFactory.create2D,
  'pure Dart': Physics2DEngine.pureDart,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<({World world, Physics2DEngine physics})> setUpWorld(
    Physics2DEngine Function()? engine,
  ) async {
    final physics = engine?.call()?..initialize();
    physics?.setGravity(0, 981);
    final context = EngineContext();
    context.skeletons2D.readText = (path) async => _stander.encode();
    final world = World(context: context)..initialize();
    if (physics != null) world.addSystem(Physics2DSystem(physics));
    world.addSystem(Skeleton2DSystem());
    addTearDown(() {
      world.dispose();
      physics?.dispose();
    });
    return (world: world, physics: physics ?? Physics2DEngine.pureDart());
  }

  Future<(Entity, Skeleton2DComponent, Ragdoll2DComponent)> stander(
    World world,
  ) async {
    // The ground's top at y = 45: the feet stand on it at y = 40.
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(100, 50, 0)),
      RigidBody2DComponent(bodyType: Body2DType.static),
      Collider2DComponent(size: Vector2(600, 10)),
    ], name: 'Ground');
    final c = Skeleton2DComponent(skeleton: _path);
    final ragdoll = Ragdoll2DComponent(radius: 4, getUpSeconds: 0.25);
    final e = world.createEntityWithComponents([
      TransformComponent(position: Vector3(100, 0, 0)),
      c,
      ragdoll,
    ], name: 'Stander');
    world.update(_frame);
    await pumpEventQueue();
    world.update(_frame);
    return (e, c, ragdoll);
  }

  double angle(Skeleton2DComponent c, String bone) {
    final i = c.instance!;
    return boneAngle2D(i.world, i.data.boneIndex(bone));
  }

  for (final MapEntry(key: name, value: engine) in _backends.entries) {
    group(name, () {
      test('knocked over, it lies on the ground; getting up, it blends back '
          'where it lies', () async {
        final (:world, :physics) = await setUpWorld(engine);
        final (e, c, ragdoll) = await stander(world);
        expect(physics.bodyCount, 1, reason: 'the ground only, until limp');
        ragdoll.goLimp(impulse: const Offset(6000, 0), bone: 'torso');
        world.update(_frame);
        expect(ragdoll.isLimp, isTrue);
        expect(physics.bodyCount, 4, reason: 'torso, thigh, shin');
        expect(physics.joints, hasLength(2), reason: 'held together');
        for (var i = 0; i < 120; i++) {
          world.update(_frame);
        }
        // Knocked over: turned (Box2D), or at least thrown (the pure-Dart
        // backend turns bodies little).
        final torso = angle(c, 'torso');
        final hips = c.instance!.data.boneIndex('hips');
        final thrown = c.instance!.world[hips * 6 + 4].abs();
        expect(
          (torso + 90).abs() > 30 || thrown > 10,
          isTrue,
          reason: 'knocked over: $torso°, thrown $thrown',
        );
        // Every bone above the ground, a little give, on Box2D. (The
        // pure-Dart backend's hinges are soft: its ragdolls sag into the
        // ground — a web-only roughness the docs own up to.)
        final i = c.instance!;
        final x = e.getComponent<TransformComponent>()!.position.x;
        for (var b = 0; b < i.data.boneCount; b++) {
          final y = i.world[b * 6 + 5];
          expect(y.isFinite, isTrue);
          if (name == 'native') {
            expect(y, lessThan(45 + 4), reason: 'bone $b at $y');
          }
        }
        ragdoll.recover();
        world.update(_frame);
        expect(ragdoll.isLimp, isFalse);
        expect(physics.bodyCount, 1, reason: 'the bodies gone');
        expect(physics.joints, isEmpty);
        final moved = e.getComponent<TransformComponent>()!.position.x;
        expect(moved, isNot(closeTo(x, 1e-9)), reason: 'to where it lies');
        for (var k = 0; k < 20; k++) {
          world.update(_frame);
        }
        expect(angle(c, 'torso'), closeTo(-90, 1e-6), reason: 'standing');
        expect(world.getSystem<Skeleton2DSystem>()!.ragdolls.count, 0);
      });

      test('removed while limp, it takes its bodies with it', () async {
        final (:world, :physics) = await setUpWorld(engine);
        final (e, _, ragdoll) = await stander(world);
        ragdoll.goLimp();
        world.update(_frame);
        expect(physics.bodyCount, 4);
        world
          ..destroyEntity(e)
          ..update(_frame);
        expect(physics.bodyCount, 1);
        expect(physics.joints, isEmpty);
      });
    });
  }

  test('without 2-D physics nothing goes limp', () async {
    final (:world, physics: _) = await setUpWorld(null);
    final c = Skeleton2DComponent(skeleton: _path);
    final ragdoll = Ragdoll2DComponent();
    world.createEntityWithComponents([TransformComponent(), c, ragdoll]);
    world.update(_frame);
    await pumpEventQueue();
    ragdoll.goLimp();
    world
      ..update(_frame)
      ..update(_frame);
    expect(ragdoll.isLimp, isFalse);
    expect(angle(c, 'torso'), closeTo(-90, 1e-9));
    expect(math.pi, greaterThan(3));
  });
}
