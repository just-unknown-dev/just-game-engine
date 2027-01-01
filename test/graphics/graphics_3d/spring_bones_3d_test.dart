// Spring bones on a five-joint chain lying along the world's X: loose, it
// hangs under gravity; stiff, it keeps the clips' pose; drawn, the bones
// point at the swung tips; it swings the same however often it is drawn;
// it stays out of a ball under it; a jump starts it again; and it leaves
// with its component.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, gltfToEngine, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _path = 'assets/models/chain.glb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;
  late GpuModel model;

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({_path: jointChainGlb(5)})),
    );
    await engine.initialize();
    await service.models.load(_path);
    model = service.models.get(_path)!;
  });
  tearDown(() => engine.dispose());

  PoseModifiers3DSystem system() =>
      engine.world.systems.whereType<PoseModifiers3DSystem>().single;

  /// A chain swinging as [spring] says, lying along the world's +X (its
  /// own +Y turned there), with [colliders].
  (Entity, AnimationPlayerComponent, SpringBones3DComponent) chain(
    RigSpring spring, {
    List<RigCollider> colliders = const [],
    String name = 'Chain',
  }) {
    final player = AnimationPlayerComponent(playing: false)
      ..rig = RigFile(springs: [spring], colliders: colliders);
    final springs = SpringBones3DComponent();
    final entity = engine.world.createEntityWithComponents([
      TransformComponent()
        ..setRotation(Quaternion.axisAngle(Vector3(0, 0, 1), math.pi / 2)),
      ModelComponent(model: _path),
      player,
      springs,
    ], name: name);
    return (entity, player, springs);
  }

  SpringBones3DModifier modifierOf(AnimationPlayerComponent p) =>
      p.modifiers!.modifiers.whereType<SpringBones3DModifier>().single;

  /// Node [node]'s place in the world as [player] is drawn at [alpha].
  (double, double, double) drawn(
    Entity entity,
    AnimationPlayerComponent player,
    String node, {
    double alpha = 1,
  }) {
    final world = Matrix4.identity();
    entity.getComponent<TransformComponent>()!.localToWorldInto(world);
    final root = world..multiply(gltfToEngine);
    final pose = Pose.rest(model.data);
    samplePlayer(
      player,
      model,
      pose,
      PlayerScratch(model.data.nodes.length),
      alpha: alpha,
      modelRoot: root,
    );
    final m = Float32List(model.data.nodes.length * 16);
    final t = SkeletonTopology.of(model.data)..evaluate(pose, m);
    final n = t.indexOf(node) * 16;
    final s = root.storage;
    final (x, y, z) = (m[n + 12], m[n + 13], m[n + 14]);
    return (
      s[0] * x + s[4] * y + s[8] * z + s[12],
      s[1] * x + s[5] * y + s[9] * z + s[13],
      s[2] * x + s[6] * y + s[10] * z + s[14],
    );
  }

  const loose = RigSpring(
    name: 'tail',
    start: 'joint 0',
    stiffness: 0,
    gravity: 2,
  );

  test('loose, it hangs under gravity; drawn, the bones follow', () {
    final (entity, player, _) = chain(loose);
    for (var i = 0; i < 180; i++) {
      system().update(1 / 60);
    }
    final mod = modifierOf(player);
    expect(mod.springCount, 1);
    final tip = mod.tipOf(0, 3);
    // Down is the engine's +Y; the chain is 0.4 long.
    expect(tip.$2, greaterThan(0.3), reason: 'hanging');
    expect(tip.$1.abs(), lessThan(0.25));
    final at = drawn(entity, player, 'joint 4');
    expect(at.$1, closeTo(tip.$1, 1e-3));
    expect(at.$2, closeTo(tip.$2, 1e-3));
    expect(at.$3, closeTo(tip.$3, 1e-3));
  });

  test('stiff, it keeps the pose the clips give', () {
    final (_, player, _) = chain(
      const RigSpring(name: 'tail', start: 'joint 0', stiffness: 4),
    );
    for (var i = 0; i < 120; i++) {
      system().update(1 / 60);
    }
    final tip = modifierOf(player).tipOf(0, 3);
    expect(tip.$1, closeTo(0.4, 1e-3));
    expect(tip.$2, closeTo(0, 1e-3));
  });

  test('it swings the same however often it is drawn', () {
    final (a, pa, _) = chain(loose, name: 'A');
    final (b, pb, _) = chain(loose, name: 'B');
    for (var i = 0; i < 90; i++) {
      for (final e in [a, b]) {
        e.getComponent<TransformComponent>()!.position.setValues(
          math.sin(i * 0.2) * 0.3,
          0,
          math.cos(i * 0.15) * 0.2,
        );
      }
      system().update(1 / 60);
      // 30 frames a second against 120.
      if (i.isEven) drawn(a, pa, 'joint 4', alpha: 1);
      for (final alpha in const [0.25, 0.5, 0.75, 1.0]) {
        drawn(b, pb, 'joint 4', alpha: alpha);
      }
    }
    for (var j = 0; j < 4; j++) {
      final ta = modifierOf(pa).tipOf(0, j);
      final tb = modifierOf(pb).tipOf(0, j);
      expect(ta.$1, tb.$1);
      expect(ta.$2, tb.$2);
      expect(ta.$3, tb.$3);
    }
  });

  test('it stays out of a ball under it', () {
    // The chain's own +X is the world's down: a ball 8 cm under its
    // middle.
    const ball = RigCollider(
      bone: 'joint 0',
      offset: (0.08, 0.2, 0),
      radius: 0.05,
    );
    final (_, player, _) = chain(loose, colliders: const [ball]);
    for (var i = 0; i < 180; i++) {
      system().update(1 / 60);
      final mod = modifierOf(player);
      for (var j = 0; j < 4; j++) {
        final t = mod.tipOf(0, j);
        final d = math.sqrt(
          math.pow(t.$1 - 0.2, 2) + math.pow(t.$2 - 0.08, 2) + t.$3 * t.$3,
        );
        expect(d, greaterThan(0.07 - 0.01), reason: 'bone $j at step $i');
      }
    }
  });

  test('a jump starts it again; it leaves with its component', () {
    final (entity, player, springs) = chain(loose);
    for (var i = 0; i < 60; i++) {
      system().update(1 / 60);
    }
    expect(modifierOf(player).tipOf(0, 3).$2, greaterThan(0.1));
    entity.getComponent<TransformComponent>()!.position.setValues(5, 0, 0);
    system().update(1 / 60);
    final tip = modifierOf(player).tipOf(0, 3);
    expect(tip.$1, closeTo(5.4, 1e-6), reason: 'where the clips have it');
    expect(tip.$2, closeTo(0, 1e-6));
    springs.weight = 0;
    system().update(1 / 60);
    expect(drawn(entity, player, 'joint 4').$1, closeTo(5.4, 1e-4));
    entity.removeComponent<SpringBones3DComponent>();
    system().update(1 / 60);
    expect(player.modifiers, isNull);
    expect(system().debugOwners, 0);
  });
}
