// Ragdolls on the mannequin, over the fake 3-D physics: nothing in the
// world until it goes limp; then thirteen parts from its humanoid bones,
// pushed, and the pose falls with them; it gets up — the ragdoll gone,
// the entity where the hips lie, the animator told which way up — and
// the pose goes back to the clips'. Without 3-D physics nothing goes limp.
// On Jolt, over a floor, its feet lie on it, with toe bones or without.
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
  }

  /// Where [node] of [entity]'s model is drawn, in the world, or what is at
  /// [offset] in the node's own space.
  (double, double, double) drawn(
    Entity entity,
    String node, [
    (double, double, double) offset = (0, 0, 0),
  ]) {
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
    final n = t.indexOf(node) * 16;
    final s = root.storage;
    final (ox, oy, oz) = offset;
    double on(int k) =>
        m[n + k] * ox + m[n + 4 + k] * oy + m[n + 8 + k] * oz + m[n + 12 + k];
    final (x, y, z) = (on(0), on(1), on(2));
    return (
      s[0] * x + s[4] * y + s[8] * z + s[12],
      s[1] * x + s[5] * y + s[9] * z + s[13],
      s[2] * x + s[6] * y + s[10] * z + s[14],
    );
  }

  Entity figure(Ragdoll3DComponent ragdoll) =>
      engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _path),
        AnimationPlayerComponent(playing: false),
        AnimatorComponent(),
        ragdoll,
      ], name: 'Figure');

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
    expect(fallen.$2, greaterThan(standing.$2 + 0.5), reason: 'fell');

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
