// Gameplay IK and springs on 2-D skeletons: a leg reaching a goal entity
// below the skeleton (mirrored when it faces left; nothing at weight 0); a
// tail following bait; a head looking, the neck sharing the turn, clamped;
// feet on a step and over a dip (the hips dropping); a tail lagging as the
// skeleton moves, springing back, starting over after a teleport; a clip
// mirrored onto the twin bones.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _path = 'assets/skeletons/critter.skeleton2d.json';

const _critter = Skeleton2DFile(
  bones: [
    Bone2D(name: 'root'),
    Bone2D(name: 'hips', parent: 'root'),
    Bone2D(name: 'thigh', parent: 'hips', rotation: 90, length: 30),
    Bone2D(name: 'shin', parent: 'thigh', x: 30, length: 30),
    Bone2D(name: 'neck', parent: 'root', rotation: -90, length: 10),
    Bone2D(name: 'head', parent: 'neck', x: 10, length: 10),
    Bone2D(name: 'tail1', parent: 'root', rotation: 180, length: 10),
    Bone2D(name: 'tail2', parent: 'tail1', x: 10, length: 10),
    Bone2D(name: 'tail3', parent: 'tail2', x: 10, length: 10),
    Bone2D(name: 'arm.L', parent: 'root', length: 10),
    Bone2D(name: 'arm.R', parent: 'root', length: 10),
  ],
  clips: {
    'wave': Clip2D(
      name: 'wave',
      bones: {
        'arm.L': {
          'rotate': [Key2D(0, -45)],
        },
      },
    ),
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late World world;
  late Physics2DEngine physics;

  setUp(() {
    physics = PhysicsEngineFactory.create2D()..initialize();
    physics.setGravity(0, 0);
    final context = EngineContext();
    context.skeletons2D.readText = (path) async => _critter.encode();
    world = World(context: context)..initialize();
    world
      ..addSystem(Physics2DSystem(physics))
      ..addSystem(Skeleton2DSystem());
  });
  tearDown(() {
    world.dispose();
    physics.dispose();
  });

  Future<(Entity, Skeleton2DComponent)> critter({double x = 100}) async {
    final c = Skeleton2DComponent(skeleton: _path);
    final e = world.createEntityWithComponents([
      TransformComponent(position: Vector3(x, 50, 0)),
      c,
    ], name: 'Critter');
    world.update(1 / 60);
    await pumpEventQueue();
    world.update(1 / 60);
    return (e, c);
  }

  /// Bone [name]'s tip in the skeleton now.
  (double, double) tip(Skeleton2DComponent c, String name) {
    final i = c.instance!;
    final b = i.data.boneIndex(name);
    final len = i.data.file.bones[b].length;
    final w = i.world;
    return (w[b * 6 + 4] + w[b * 6] * len, w[b * 6 + 5] + w[b * 6 + 2] * len);
  }

  test(
    'a leg reaches a goal below the skeleton, mirrored facing left',
    () async {
      final (e, c) = await critter();
      final ik = TwoBoneIK2DComponent(bone: 'shin');
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(120, 90, 0)),
        ParentComponent(parentId: e.id),
        ik,
      ], name: 'Foot goal');
      world.update(1 / 60);
      var (x, y) = tip(c, 'shin');
      expect(x, closeTo(20, 0.5));
      expect(y, closeTo(40, 0.5));
      c.flipX = true;
      world.update(1 / 60);
      (x, y) = tip(c, 'shin');
      expect(x, closeTo(-20, 0.5), reason: 'the goal, in a mirrored skeleton');
      ik.weight = 0;
      world.update(1 / 60);
      (x, y) = tip(c, 'shin');
      expect(x, closeTo(0, 1e-6));
      expect(y, closeTo(60, 1e-6));
    },
  );

  test(
    'a tail follows bait; a head looks, clamped, the neck sharing',
    () async {
      final (e, c) = await critter();
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(100, 50 - 25, 0)),
      ], name: 'Bait');
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(100 + 30, 50 - 10, 0)),
      ], name: 'Fly');
      e
        ..addComponent(
          ChainIK2DComponent(
            rootBone: 'tail1',
            tipBone: 'tail3',
            target: const EntityTarget.name('Bait'),
          ),
        )
        ..addComponent(
          LookAt2DComponent(
            bones: ['neck', 'head'],
            target: const EntityTarget.name('Fly'),
          ),
        );
      world.update(1 / 60);
      final (x, y) = tip(c, 'tail3');
      expect(math.sqrt(x * x + (y + 25) * (y + 25)), lessThan(1));
      final w = c.instance!.world;
      final data = c.instance!.data;
      double angle(String bone) => boneAngle2D(w, data.boneIndex(bone));
      // The fly is level with the head: 90° to turn, clamped to 60 — a third
      // on the neck, two on the head.
      expect(angle('head'), closeTo(-30, 1e-6));
      expect(angle('neck'), closeTo(-70, 1e-6));
    },
  );

  test('feet on a step; over a dip the hips drop', () async {
    // The foot rests at (0, 60) in the skeleton: (100, 110) in the world.
    final ground = world.createEntityWithComponents([
      TransformComponent(position: Vector3(100, 105, 0)),
      RigidBody2DComponent(bodyType: Body2DType.static),
      Collider2DComponent(size: Vector2(200, 10)),
    ], name: 'Ground');
    final (e, c) = await critter();
    e.addComponent(FootPlacement2DComponent(feet: ['shin'], hips: 'hips'));
    world.update(1 / 60);
    var (x, y) = tip(c, 'shin');
    expect(y, closeTo(50, 0.05), reason: 'on the step, 10 up');
    expect(x.abs(), lessThan(1e-6));
    ground.getComponent<TransformComponent>()!.position.y = 125;
    world
      ..update(1 / 60)
      ..update(1 / 60);
    (x, y) = tip(c, 'shin');
    expect(y, closeTo(70, 0.05), reason: 'down in the dip');
    final hips = c.instance!.data.boneIndex('hips');
    expect(c.instance!.world[hips * 6 + 5], closeTo(10, 0.05));
  });

  test('a tail lags as the skeleton moves, springs back, starts over after '
      'a teleport', () async {
    final (e, c) = await critter();
    e.addComponent(
      SpringBones2DComponent(chains: ['tail1'], stiffness: 0.2, drag: 0.1),
    );
    final at = e.getComponent<TransformComponent>()!.position;
    world.update(1 / 60);
    expect(tip(c, 'tail3').$2, closeTo(0, 1e-6), reason: 'at rest');
    for (var i = 0; i < 6; i++) {
      at.y -= 5;
      world.update(1 / 60);
    }
    expect(tip(c, 'tail3').$2, greaterThan(2), reason: 'lagging below');
    for (var i = 0; i < 240; i++) {
      world.update(1 / 60);
    }
    expect(tip(c, 'tail3').$2.abs(), lessThan(0.5), reason: 'sprung back');
    for (var i = 0; i < 3; i++) {
      at.y -= 5;
      world.update(1 / 60);
    }
    at.y -= 1000;
    world.update(1 / 60);
    expect(tip(c, 'tail3').$2, closeTo(0, 1e-6), reason: 'started over');
  });

  test('a clip mirrored onto the twin bones', () {
    final data = Skeleton2DData.of(_critter);
    expect(_critter.twinOf('arm.L'), 'arm.R');
    expect(_critter.twinOf('tail1'), isNull);
    final mirrored = data.clipNamed('wave~mirror')!;
    expect(identical(mirrored, data.clipNamed('wave~mirror')), isTrue);
    final pose = Pose2D(data)..sample(mirrored, 0);
    const n = Bone2DChannel.count, r = Bone2DChannel.rotation;
    expect(pose.bones[data.boneIndex('arm.R') * n + r], -45);
    expect(pose.bones[data.boneIndex('arm.L') * n + r], 0);
    expect(data.clipNamed('nothing~mirror'), isNull);
    final world = Float64List(data.boneCount * 6);
    worldOf2D(pose, world);
    expect(boneAngle2D(world, data.boneIndex('arm.R')), closeTo(-45, 1e-9));
  });
}
