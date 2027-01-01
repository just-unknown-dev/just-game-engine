// Ragdolls on the mannequin, over the fake 3-D physics: nothing in the
// world until it goes limp; then thirteen parts from its humanoid bones,
// pushed, and the pose falls with them; it gets up — the ragdoll gone,
// the entity where the hips lie, the animator told which way up — and
// the pose goes back to the clips'. Without 3-D physics nothing goes limp.
// On Jolt, over a floor, its feet lie on it, with toe bones or without, and
// its knees and elbows bend one way only.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, gltfToEngine, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';
import 'package:just_physics_engine/testing.dart';

import 'fixtures.dart';

const _path = 'assets/models/mannequin.glb';

/// The mannequin with a `toe.L` and a `toe.R` bone, at the ball of each foot.
Uint8List _withToes() {
  final glb = mannequinGlb();
  final head = ByteData.sublistView(glb);
  final length = head.getUint32(12, Endian.little);
  final json =
      jsonDecode(utf8.decode(glb.sublist(20, 20 + length)))
          as Map<String, dynamic>;
  final nodes = json['nodes'] as List;
  for (final side in ['L', 'R']) {
    final foot =
        nodes.firstWhere((n) => (n as Map)['name'] == 'foot.$side') as Map;
    foot['children'] = [...?foot['children'] as List?, nodes.length];
    nodes.add({
      'name': 'toe.$side',
      'translation': [0.0, -0.05, 0.1],
    });
  }
  var text = jsonEncode(json);
  while (utf8.encode(text).length % 4 != 0) {
    text += ' ';
  }
  final bytes = utf8.encode(text);
  final rest = glb.sublist(20 + length);
  final out = BytesBuilder()
    ..add(glb.sublist(0, 20))
    ..add(bytes)
    ..add(rest);
  final made = out.toBytes();
  ByteData.sublistView(made)
    ..setUint32(8, made.length, Endian.little)
    ..setUint32(12, bytes.length, Endian.little);
  return made;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late GpuModel model;
  late Skeletons3D skeletons;

  Future<void> start({
    bool physics = true,
    bool jolt = false,
    bool toes = false,
  }) async {
    final graphics = Graphics3D(
      device: NullGpuDevice(shaders: rendererNullShaders),
    );
    engine = Engine(
      config: EngineConfig(
        services: [
          graphics,
          if (physics) Physics3D(engine: jolt ? null : FakePhysics3DEngine()),
        ],
      ),
      context: EngineContext(
        bundle: TestBundle({_path: toes ? _withToes() : mannequinGlb()}),
      ),
    );
    addTearDown(engine.dispose);
    await engine.initialize();
    await graphics.models.load(_path);
    model = graphics.models.get(_path)!;
    skeletons = graphics.skeletons;
  }

  /// Where a node of [entity]'s model is drawn, in the world, or what is at
  /// an offset in the node's own space.
  (double, double, double) Function(
    String node, [
    (double, double, double) offset,
  ])
  posed(Entity entity) {
    final player = entity.getComponent<AnimationPlayerComponent>()!;
    final world = Matrix4.identity();
    entity.getComponent<TransformComponent>()!.localToWorldInto(world);
    final root = world..multiply(gltfToEngine);
    final pose = Pose.rest(model.data);
    samplePlayer(
      player,
      model,
      pose,
      PlayerScratch(model.data.nodes.length),
      modelRoot: root,
    );
    final m = Float32List(model.data.nodes.length * 16);
    final t = SkeletonTopology.of(model.data)..evaluate(pose, m);
    final s = root.storage;
    return (node, [offset = (0, 0, 0)]) {
      final n = t.indexOf(node) * 16;
      final (ox, oy, oz) = offset;
      double on(int k) =>
          m[n + k] * ox + m[n + 4 + k] * oy + m[n + 8 + k] * oz + m[n + 12 + k];
      final (x, y, z) = (on(0), on(1), on(2));
      return (
        s[0] * x + s[4] * y + s[8] * z + s[12],
        s[1] * x + s[5] * y + s[9] * z + s[13],
        s[2] * x + s[6] * y + s[10] * z + s[14],
      );
    };
  }

  /// Where [node] of [entity]'s model is drawn now ([posed]).
  (double, double, double) drawn(
    Entity entity,
    String node, [
    (double, double, double) offset = (0, 0, 0),
  ]) => posed(entity)(node, offset);

  Entity figure(Ragdoll3DComponent ragdoll) =>
      engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _path),
        AnimationPlayerComponent(playing: false),
        AnimatorComponent(),
        ragdoll,
      ], name: 'Figure');

  Vector3 between((double, double, double) a, (double, double, double) b) =>
      Vector3(b.$1 - a.$1, b.$2 - a.$2, b.$3 - a.$3)..normalize();

  /// How far [entity]'s knees and elbows are bent, degrees: 0 straight, less
  /// than 0 the wrong way; and how far its knees are bent sideways.
  Map<String, double> bends(Entity entity) {
    final at = posed(entity);
    double bend(String upper, String lower, String end, double hinge) {
      final along = between(at(upper), at(upper, (0, -1, 0)));
      final to = between(at(lower), at(end));
      // It bends about the model's side: a shin back, a forearm forward.
      final axis = between(at(upper), at(upper, (hinge, 0, 0)));
      return math.atan2(along.cross(to).dot(axis), along.dot(to)) *
          180 /
          math.pi;
    }

    double sideways(String side) =>
        math.asin(
          between(at('shin.$side'), at('foot.$side'))
              .dot(between(at('thigh.$side'), at('thigh.$side', (1, 0, 0))))
              .abs()
              .clamp(0, 1),
        ) *
        180 /
        math.pi;

    return {
      for (final side in ['L', 'R']) ...{
        'sideways $side': sideways(side),
        'knee $side': bend('thigh.$side', 'shin.$side', 'foot.$side', 1),
        'elbow $side': bend(
          'upper_arm.$side',
          'forearm.$side',
          'hand.$side',
          -1,
        ),
      },
    };
  }

  void steps(int n) {
    for (var i = 0; i < n; i++) {
      engine.world.update(1 / 60);
    }
  }

  test('it goes limp, falls with its ragdoll, and gets up', () async {
    await start();
    final ragdoll = Ragdoll3DComponent(
      recoverTrigger: 'getUp',
      faceUpParam: 'faceUp',
      getUpSeconds: 0.5,
    );
    final entity = figure(ragdoll);
    steps(2);
    final physics = engine.physics3D!.world as FakePhysics3DWorld;
    expect(physics.ragdolls, isEmpty, reason: 'nothing until it falls');
    final standing = drawn(entity, 'hips');
    expect(standing.$2, closeTo(-0.95, 0.01), reason: 'the engine is +Y down');

    ragdoll.goLimp(impulse: Vector3(0, 0, 200), bone: 'chest');
    steps(1);
    expect(ragdoll.isLimp, isTrue);
    expect(physics.ragdolls.values.single, hasLength(13));
    steps(30);
    final fallen = drawn(entity, 'hips');
    // Its parts knock each other in the fake world, which slows its fall.
    expect(fallen.$2, greaterThan(standing.$2 + 0.4), reason: 'fell');

    ragdoll.recover();
    steps(1);
    expect(ragdoll.isLimp, isFalse);
    expect(physics.ragdolls, isEmpty);
    final t = entity.getComponent<TransformComponent>()!.position;
    expect(t.x, closeTo(fallen.$1, 0.05), reason: 'moved to the hips');
    expect(t.z, closeTo(fallen.$3, 0.2), reason: 'moved to the hips');
    final animator = entity.getComponent<AnimatorComponent>()!;
    expect(animator.parameters['getUp'], isTrue);
    expect(animator.parameters['faceUp'], isA<bool>());
    // Halfway up: between where it fell and the clips' pose.
    steps(15);
    final rising = drawn(entity, 'hips');
    expect(rising.$2, lessThan(fallen.$2));
    steps(30);
    final up = drawn(entity, 'hips');
    expect(up.$2, closeTo(-0.95, 0.01), reason: 'the clips have it again');
    expect(
      entity.getComponent<AnimationPlayerComponent>()!.modifiers,
      isNotNull,
    );
  });

  test('a limp figure destroyed takes its ragdoll out of physics', () async {
    await start();
    final ragdoll = Ragdoll3DComponent();
    final entity = figure(ragdoll);
    steps(2);
    final physics = engine.physics3D!.world as FakePhysics3DWorld;
    ragdoll.goLimp(impulse: Vector3(0, 0, 200), bone: 'chest');
    steps(3);
    expect(physics.ragdolls, hasLength(1));
    engine.world.destroyEntity(entity);
    steps(1);
    expect(physics.ragdolls, isEmpty, reason: 'gone with its figure');
  });

  test('a ragdoll taken off a limp figure leaves physics', () async {
    await start();
    final ragdoll = Ragdoll3DComponent();
    final entity = figure(ragdoll)..addComponent(LookAt3DComponent());
    steps(2);
    final physics = engine.physics3D!.world as FakePhysics3DWorld;
    ragdoll.goLimp();
    steps(3);
    expect(physics.ragdolls, hasLength(1));
    entity.removeComponent<Ragdoll3DComponent>();
    steps(1);
    expect(physics.ragdolls, isEmpty, reason: 'its stack stays, for the look-at');
  });

  for (final toes in [true, false]) {
    test('a limp figure\'s feet lie on the floor, '
        '${toes ? 'with' : 'without'} toe bones', () async {
      await start(jolt: true, toes: toes);
      expect(SkeletonTopology.of(model.data).indexOf('toe.L') >= 0, toes);
      // The engine is +Y down: the floor's top is at 0.
      engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0.5, 0)),
        Collider3DComponent(size: Vector3(80, 1, 20)),
      ], name: 'Floor');
      final pushes = [
        Vector3(0, 0, 200),
        Vector3(0, 0, -200),
        Vector3(200, 0, 0),
        Vector3(-120, -150, 120),
        Vector3(90, -260, -160),
      ];
      final figures = <Entity>[];
      for (var i = 0; i < pushes.length; i++) {
        final entity = figure(Ragdoll3DComponent());
        entity.getComponent<TransformComponent>()!
          ..position.x = (i - 2) * 8
          ..settlePrevious();
        figures.add(entity);
      }
      steps(2);
      for (var i = 0; i < pushes.length; i++) {
        figures[i].getComponent<Ragdoll3DComponent>()!.goLimp(
          impulse: pushes[i],
          bone: 'chest',
        );
      }
      // The whole fall, and lying still.
      final deepest = <String, double>{};
      for (var step = 0; step < 240; step++) {
        steps(1);
        if (step % 4 != 0) continue;
        for (var i = 0; i < figures.length; i++) {
          for (final side in ['L', 'R']) {
            // The middle of the front of its foot, 4 cm from its sole.
            final (_, y, _) = drawn(figures[i], 'foot.$side', (0, -0.04, 0.16));
            final key = '$i $side';
            deepest[key] = math.max(deepest[key] ?? -9, y);
          }
        }
      }
      for (var i = 0; i < figures.length; i++) {
        expect(drawn(figures[i], 'hips').$2, greaterThan(-0.4), reason: 'fell');
      }
      expect(
        deepest.values.reduce(math.max),
        lessThan(0.03),
        reason: 'metres under the floor: $deepest',
      );
    }, tags: 'physics3d');
  }

  test('a limp body that falls on its own feet does not press them in', () async {
    await start(jolt: true);
    engine.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0.5, 0)),
      Collider3DComponent(size: Vector3(160, 1, 40)),
    ], name: 'Floor');
    // Let go where they stand, pushed a little, each its own way.
    final figures = [
      for (var i = 0; i < 16; i++)
        engine.world.createEntityWithComponents([
          TransformComponent(position: Vector3((i - 7.5) * 9, 0, 0))
            ..settlePrevious(),
          ModelComponent(model: _path),
          AnimationPlayerComponent(clip: 'idle'),
          Ragdoll3DComponent(),
        ], name: 'Figure $i'),
    ];
    steps(5);
    for (var i = 0; i < figures.length; i++) {
      final way = i * math.pi / 8;
      figures[i].getComponent<Ragdoll3DComponent>()!.goLimp(
        impulse: Vector3(math.sin(way) * 40, 0, math.cos(way) * 40),
        bone: 'chest',
      );
    }
    final deepest = List.filled(figures.length, -9.0);
    for (var step = 0; step < 180; step++) {
      steps(1);
      for (var i = 0; i < figures.length; i++) {
        final at = posed(figures[i]);
        for (final side in ['L', 'R']) {
          deepest[i] = math.max(
            deepest[i],
            at('foot.$side', (0, -0.05, 0.18)).$2,
          );
        }
      }
    }
    expect(
      deepest.reduce(math.max),
      lessThan(0.03),
      reason: 'metres under the floor: $deepest',
    );
  }, tags: 'physics3d');

  test('getting up, its hands and feet do not swing through the floor', () async {
    await start(jolt: true);
    engine.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0.5, 0)),
      Collider3DComponent(size: Vector3(160, 1, 40)),
    ], name: 'Floor');
    final figures = [
      for (var i = 0; i < 12; i++)
        engine.world.createEntityWithComponents([
          TransformComponent(position: Vector3((i - 5.5) * 9, 0, 0))
            ..settlePrevious(),
          ModelComponent(model: _path),
          AnimationPlayerComponent(clip: 'idle'),
          Ragdoll3DComponent(getUpSeconds: 0.4),
        ], name: 'Figure $i'),
    ];
    steps(5);
    for (var i = 0; i < figures.length; i++) {
      final way = i * math.pi / 6;
      figures[i].getComponent<Ragdoll3DComponent>()!.goLimp(
        impulse: Vector3(math.sin(way) * 160, -60, math.cos(way) * 160),
        bone: 'chest',
      );
    }
    steps(150);
    // How far the lowest hand, heel or toe end is into the floor (it is +Y
    // down).
    double deepest(Entity e) {
      final at = posed(e);
      return [
        for (final side in ['L', 'R']) ...[
          at('hand.$side').$2,
          at('foot.$side').$2,
          at('foot.$side', (0, -0.05, 0.18)).$2,
        ],
      ].reduce(math.max);
    }

    final lying = [for (final e in figures) deepest(e)];
    for (final e in figures) {
      e.getComponent<Ragdoll3DComponent>()!.recover();
    }
    final between = List.filled(figures.length, -9.0);
    for (var step = 0; step < 30; step++) {
      steps(1);
      for (var i = 0; i < figures.length; i++) {
        between[i] = math.max(between[i], deepest(figures[i]));
      }
    }
    for (var i = 0; i < figures.length; i++) {
      expect(
        between[i],
        lessThan(math.max(lying[i], 0) + 0.01),
        reason: 'figure $i, metres under the floor',
      );
    }
  }, tags: 'physics3d');

  test("a hip's limits are from how it stands, however it falls", () async {
    await start();
    final modifier = Ragdoll3DModifier()
      ..configure(model.data, skeletons.autoRigOf(_path, model.data));
    final topology = SkeletonTopology.of(model.data);
    final clip = AnimationClip(
      model.data.animations.firstWhere((a) => a.name == 'walk'),
    );
    // How each part lies as it starts, [time] into a step, and in the middle
    // of its limits.
    List<(Vector3, Vector3)> lies(double time) {
      final pose = Pose.rest(model.data);
      clip.sample(time, pose);
      final m = Float32List(model.data.nodes.length * 16);
      topology.evaluate(pose, m);
      Vector3 along(Quaternion q) {
        final v = Vector3(0, 1, 0);
        q.rotate(v);
        return v;
      }

      return [
        for (final p in modifier.start(m, Matrix4.identity(), 70))
          (along(p.rotation), along(p.middleRotation)),
      ];
    }

    double degrees(Vector3 a, Vector3 b) =>
        math.acos(a.dot(b).clamp(-1, 1)) * 180 / math.pi;
    final a = lies(0), b = lies(clip.duration / 2);
    // Hips, chest, head, two parts an arm, then three a leg.
    for (final thigh in [7, 10]) {
      expect(degrees(a[thigh].$1, b[thigh].$1), greaterThan(20));
      expect(degrees(a[thigh].$2, b[thigh].$2), lessThan(5));
    }
  });

  test('nothing touching it, a limp body stays as it was', () async {
    await start(jolt: true);
    engine.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 60, 0)),
      Collider3DComponent(size: Vector3(20, 1, 20)),
    ], name: 'Floor');
    final entity = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _path),
      AnimationPlayerComponent(clip: 'walk'),
      Ragdoll3DComponent(),
    ], name: 'Figure');
    steps(12);
    entity.getComponent<Ragdoll3DComponent>()!.goLimp();
    steps(1);
    final began = bends(entity);
    final (_, from, _) = drawn(entity, 'hips');
    steps(30);
    final (_, to, _) = drawn(entity, 'hips');
    expect(to, greaterThan(from + 1), reason: 'it falls');
    // Its joints are within their limits: none springs.
    bends(entity).forEach((joint, angle) {
      expect(angle, closeTo(began[joint]!, 3), reason: joint);
    });
  }, tags: 'physics3d');

  test('limp knees and elbows do not bend the wrong way', () async {
    await start(jolt: true);
    engine.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0.5, 0)),
      Collider3DComponent(size: Vector3(160, 1, 40)),
    ], name: 'Floor');
    // Which bone, and how hard ahead, up and to its left.
    const pushes = [
      ('chest', 240.0, 0.0, 0.0),
      ('chest', -240.0, 300.0, 0.0),
      ('chest', 150.0, 500.0, 150.0),
      ('chest', -200.0, 700.0, -100.0),
      ('leftLowerLeg', 60.0, 0.0, 0.0),
      ('rightLowerLeg', 90.0, 30.0, 0.0),
      ('leftLowerLeg', -70.0, 0.0, 0.0),
      ('leftLowerArm', -25.0, 0.0, 0.0),
      ('rightLowerArm', -35.0, 10.0, 0.0),
      ('rightLowerArm', 30.0, 0.0, 0.0),
    ];
    final figures = <Entity>[];
    for (var i = 0; i < pushes.length; i++) {
      // In mid-stride, each a little further on.
      final entity = engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3((i - 4.5) * 9, 0, 0)),
        ModelComponent(model: _path),
        AnimationPlayerComponent(clip: 'walk'),
        Ragdoll3DComponent(),
      ], name: 'Figure $i');
      entity.getComponent<TransformComponent>()!.settlePrevious();
      figures.add(entity);
      steps(5);
    }
    final at = posed(figures.first);
    final ahead = between(at('hips'), at('hips', (0, 0, 1)));
    final left = between(at('hips'), at('hips', (1, 0, 0)));
    for (var i = 0; i < pushes.length; i++) {
      final (bone, forward, up, side) = pushes[i];
      final walking = bends(figures[i]);
      expect(walking.values.reduce(math.min), greaterThanOrEqualTo(-1));
      figures[i].getComponent<Ragdoll3DComponent>()!.goLimp(
        impulse: ahead * forward + left * side + Vector3(0, -up, 0),
        bone: bone,
      );
    }
    final least = <String, double>{}, most = <String, double>{};
    for (var step = 0; step < 80; step++) {
      steps(3);
      for (var i = 0; i < figures.length; i++) {
        bends(figures[i]).forEach((joint, angle) {
          final key = '${pushes[i].$1} $i, $joint';
          least[key] = math.min(least[key] ?? 180, angle);
          most[key] = math.max(most[key] ?? -180, angle);
        });
      }
    }
    final wrong = {
      for (final e in least.entries)
        if (e.value < -20) e.key: e.value.round(),
    };
    expect(wrong, isEmpty, reason: 'degrees; straight is 0');
    double furthest(String joint) => [
      for (final e in most.entries)
        if (e.key.contains(joint)) e.value,
    ].reduce(math.max);
    expect(furthest('sideways'), lessThan(30));
    // They still bend, and not through themselves.
    expect(furthest('knee'), inInclusiveRange(90, 170));
    expect(furthest('elbow'), inInclusiveRange(90, 170));
  }, tags: 'physics3d');

  test('without 3-D physics nothing goes limp', () async {
    await start(physics: false);
    final ragdoll = Ragdoll3DComponent();
    figure(ragdoll);
    steps(1);
    ragdoll.goLimp();
    steps(2);
    expect(ragdoll.isLimp, isFalse);
  });
}
