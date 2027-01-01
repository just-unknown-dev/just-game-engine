// Bone masks on a model: weights per node from a mask file — bones, body
// parts and humanoid bones through a rig, blend depth, later rules over
// earlier ones — and a layer through a mask file or in mesh space.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show
        ModelData,
        NullGpuDevice,
        Pose,
        SkeletonTopology,
        loadModelData,
        rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

/// The mannequin's bones as humanoid bones.
const _rig = RigFile(
  humanoid: {
    HumanoidBone.hips: 'hips',
    HumanoidBone.spine: 'spine',
    HumanoidBone.chest: 'chest',
    HumanoidBone.head: 'head',
    HumanoidBone.leftUpperArm: 'upper_arm.L',
    HumanoidBone.leftLowerArm: 'forearm.L',
    HumanoidBone.leftHand: 'hand.L',
    HumanoidBone.rightUpperArm: 'upper_arm.R',
    HumanoidBone.rightLowerArm: 'forearm.R',
    HumanoidBone.rightHand: 'hand.R',
    HumanoidBone.leftUpperLeg: 'thigh.L',
    HumanoidBone.leftLowerLeg: 'shin.L',
    HumanoidBone.leftFoot: 'foot.L',
    HumanoidBone.rightUpperLeg: 'thigh.R',
    HumanoidBone.rightLowerLeg: 'shin.R',
    HumanoidBone.rightFoot: 'foot.R',
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ModelData mannequin;
  late SkeletonTopology topology;

  setUpAll(() async {
    mannequin = await loadModelData(mannequinGlb(), name: 'mannequin');
    topology = SkeletonTopology.of(mannequin);
  });

  Map<String, double> weights(BoneMaskFile mask, {RigFile? rig = _rig}) {
    final out = resolveBoneMask(
      mask,
      topology,
      rig == null ? null : RigBinding.of(mannequin, rig),
    );
    return {
      for (var n = 0; n < topology.nodeCount; n++)
        if (topology.isJoint[n] == 1) topology.nameOf(n)!: out[n],
    };
  }

  test('a bone covers what hangs below it; not recursive, only itself', () {
    final w = weights(
      const BoneMaskFile(entries: [BoneMaskEntry(bone: 'upper_arm.L')]),
    );
    expect(w['upper_arm.L'], 1);
    expect(w['forearm.L'], 1);
    expect(w['hand.L'], 1);
    expect(w['upper_arm.R'], 0);
    expect(w['chest'], 0);
    final one = weights(
      const BoneMaskFile(
        entries: [BoneMaskEntry(bone: 'upper_arm.L', recursive: false)],
      ),
    );
    expect((one['upper_arm.L'], one['forearm.L']), (1.0, 0.0));
  });

  test('a body part stops where another part starts', () {
    final w = weights(
      const BoneMaskFile(entries: [BoneMaskEntry(group: 'body')]),
    );
    expect((w['hips'], w['spine'], w['chest']), (1.0, 1.0, 1.0));
    expect(w['head'], 0, reason: 'the head part');
    expect(w['upper_arm.L'], 0, reason: 'an arm part');
    expect(w['thigh.R'], 0, reason: 'a leg part');
    final arm = weights(
      const BoneMaskFile(entries: [BoneMaskEntry(group: 'leftArm')]),
    );
    expect((arm['upper_arm.L'], arm['forearm.L']), (1.0, 1.0));
    expect(arm['hand.L'], 0, reason: 'the hand is a part of its own');
  });

  test('a humanoid bone is found through the rig; without one, nothing', () {
    final w = weights(
      const BoneMaskFile(entries: [BoneMaskEntry(group: 'leftUpperArm')]),
    );
    expect(w['hand.L'], 1);
    final none = weights(
      const BoneMaskFile(entries: [BoneMaskEntry(group: 'leftUpperArm')]),
      rig: null,
    );
    expect(none.values.every((v) => v == 0), isTrue);
  });

  test('later rules win; the default covers the rest; depth ramps', () {
    final w = weights(
      const BoneMaskFile(
        defaultWeight: 1,
        entries: [
          BoneMaskEntry(group: 'leftLeg', weight: 0),
          BoneMaskEntry(bone: 'shin.L', weight: 0.5),
        ],
      ),
    );
    expect((w['thigh.L'], w['shin.L'], w['foot.L']), (0.0, 0.5, 0.5));
    expect(w['thigh.R'], 1);
    final ramp = weights(
      const BoneMaskFile(
        entries: [BoneMaskEntry(bone: 'spine', blendDepth: 2)],
      ),
    );
    expect(ramp['spine'], closeTo(1 / 3, 1e-6));
    expect(ramp['chest'], closeTo(2 / 3, 1e-6));
    expect(ramp['head'], 1);
  });

  test('an inline list is all or nothing, by name', () {
    final mask = resolveBoneList(['chest'], true, topology)!;
    expect(mask[topology.indexOf('head')], 1);
    expect(mask[topology.indexOf('spine')], 0);
    expect(resolveBoneList(const [], true, topology), isNull);
  });

  group('a layer through a mask file', () {
    late Engine engine;
    late Graphics3D service;
    const path = 'assets/models/mannequin.glb';

    setUp(() async {
      service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      engine = Engine(
        config: EngineConfig(services: [service]),
        context: EngineContext(bundle: TestBundle({path: mannequinGlb()})),
      );
      await engine.initialize();
      await service.models.load(path);
    });
    tearDown(() => engine.dispose());

    double turnOf(Pose pose, String bone) {
      final o = topology.indexOf(bone) * 4;
      final r = pose.rotations;
      return 2 * math.acos(r[o + 3].abs().clamp(0.0, 1.0));
    }

    test('moves only what the file lets through', () {
      final model = service.models.get(path)!;
      final upper = AnimationLayerPlayback('Upper')
        ..weight = 1
        ..presence = 1
        ..presenceTarget = 1
        ..maskFile = const BoneMaskFile(
          entries: [BoneMaskEntry(group: 'rightArm')],
        );
      upper.player.play('walk', fade: 0);
      final player = AnimationPlayerComponent(clip: 'idle', playing: false)
        ..rig = _rig
        ..layers.add(upper);
      final walkTime = 0.3;
      upper.player.time = walkTime;
      final pose = Pose.rest(model.data);
      samplePlayer(player, model, pose, PlayerScratch(model.data.nodes.length));
      final walk = Pose.rest(model.data);
      model.clips['walk']!.sample(walkTime, walk);
      final idle = Pose.rest(model.data);
      model.clips['idle']!.sample(0, idle);
      expect(
        turnOf(pose, 'upper_arm.R'),
        closeTo(turnOf(walk, 'upper_arm.R'), 1e-4),
      );
      expect(
        turnOf(pose, 'upper_arm.L'),
        closeTo(turnOf(idle, 'upper_arm.L'), 1e-4),
      );
    });

    test('an animator reads the rig and the mask files its layers name, '
        'before it plays', () async {
      final bundle = TestBundle({
        path: mannequinGlb(),
        '$path.rig.json': Uint8List.fromList(utf8.encode(_rig.encode())),
        'assets/masks/arm.bonemask.json': Uint8List.fromList(
          utf8.encode(
            const BoneMaskFile(
              entries: [BoneMaskEntry(group: 'rightArm')],
            ).encode(),
          ),
        ),
      });
      final g = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      final e = Engine(
        config: EngineConfig(services: [g]),
        context: EngineContext(bundle: bundle),
      );
      addTearDown(e.dispose);
      await e.initialize();
      await g.models.load(path);
      final animators = AnimatorSystem(
        loader: (_) async => const AnimatorGraph(
          entry: 'idle',
          states: [AnimatorState(name: 'idle', clip: 'idle')],
          layers: [
            AnimatorLayer(
              name: 'Arm',
              mask: AnimatorMask(asset: 'assets/masks/arm.bonemask.json'),
              machine: AnimatorMachine(
                entry: 'walk',
                states: [AnimatorState(name: 'walk', clip: 'walk')],
              ),
            ),
          ],
        ),
      );
      e.world.addSystem(animators);
      final player = AnimationPlayerComponent();
      final figure = e.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: path),
        player,
        AnimatorComponent(graphPath: 'figure.animator.json'),
      ], name: 'Figure');
      animators.update(1 / 60);
      await pumpEventQueue();
      expect(animators.graphOf(figure), isNotNull);
      expect(player.rig, _rig);
      animators.update(1 / 60);
      final layer = player.layers.single;
      expect(layer.maskPending, isFalse);
      expect(layer.maskFile!.entries.single.group, 'rightArm');
    });

    test(
      'a model with no rig file gets its humanoid bones found by name',
      () async {
        final animators = AnimatorSystem(
          loader: (_) async => const AnimatorGraph(
            entry: 'idle',
            states: [AnimatorState(name: 'idle', clip: 'idle')],
          ),
        );
        engine.world.addSystem(animators);
        final player = AnimationPlayerComponent();
        final figure = engine.world.createEntityWithComponents([
          TransformComponent(),
          ModelComponent(model: path),
          player,
          AnimatorComponent(graphPath: 'figure.animator.json'),
        ], name: 'Figure');
        animators.update(1 / 60);
        for (var i = 0; i < 5 && animators.graphOf(figure) == null; i++) {
          await pumpEventQueue();
        }
        expect(animators.graphOf(figure), isNotNull);
        expect(player.rig!.boneOf(HumanoidBone.leftLowerArm), 'forearm.L');
        expect(
          identical(
            service.skeletons.autoRigOf(path, service.models.get(path)!.data),
            player.rig,
          ),
          isTrue,
          reason: 'found once per model',
        );
      },
    );

    test('a mask file not read yet shows nothing of the layer', () {
      final model = service.models.get(path)!;
      final upper = AnimationLayerPlayback('Upper')
        ..weight = 1
        ..presence = 1
        ..presenceTarget = 1
        ..maskPending = true;
      upper.player.play('walk', fade: 0);
      upper.player.time = 0.3;
      final player = AnimationPlayerComponent(clip: 'idle', playing: false)
        ..layers.add(upper);
      final pose = Pose.rest(model.data);
      samplePlayer(player, model, pose, PlayerScratch(model.data.nodes.length));
      final idle = Pose.rest(model.data);
      model.clips['idle']!.sample(0, idle);
      for (var i = 0; i < pose.rotations.length; i++) {
        expect(pose.rotations[i], closeTo(idle.rotations[i], 1e-6));
      }
    });
  });
}
