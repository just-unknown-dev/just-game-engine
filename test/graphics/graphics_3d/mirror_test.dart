// Mirrored clips: the mannequin's twins found by name; its left arm raised
// becomes its right arm raised, the left left alone; the hips' travel
// across turned round; mirrored twice, the clip as made; and in a game, a
// mirrored state playing its clip baked once, before it plays.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show NullGpuDevice, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';
import 'retarget_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ModelData mannequin;
  late SkeletonTopology topology;

  setUpAll(() async {
    mannequin = await loadModelData(mannequinGlb(), name: 'mannequin');
    topology = SkeletonTopology.of(mannequin);
  });

  /// Every node's model-space matrix in [clip] at [time].
  Float32List posed(AnimationData clip, double time) {
    final pose = Pose.rest(mannequin);
    AnimationClip(clip).sample(time, pose);
    final m = Float32List(topology.nodeCount * 16);
    topology.evaluate(pose, m);
    return m;
  }

  List<double> at(Float32List m, String node) {
    final n = topology.indexOf(node) * 16;
    return [m[n + 12], m[n + 13], m[n + 14]];
  }

  List<double> direction(Float32List m, String from, String to) {
    final a = at(m, from), b = at(m, to);
    final d = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
    final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    return [d[0] / l, d[1] / l, d[2] / l];
  }

  AnimationData raise() {
    final hips = mannequin.nodes[topology.indexOf('hips')].translation!;
    return raiseArm(topology.indexOf, [hips.x, hips.y, hips.z]);
  }

  test('twins are found by name; the middle is its own', () {
    final twins = Mirror3D.twinsOf(mannequin, null);
    int twin(String name) => twins[topology.indexOf(name)];
    expect(twin('upper_arm.L'), topology.indexOf('upper_arm.R'));
    expect(twin('foot.R'), topology.indexOf('foot.L'));
    expect(twin('hips'), topology.indexOf('hips'));
  });

  test('the left arm raised becomes the right arm raised', () {
    final mirrored = Mirror3D.clip(mannequin, raise());
    expect(mirrored.name, 'raise~mirror');
    final m = posed(mirrored, 1);
    // The clip raises the left arm to point forward (+Z).
    final right = direction(m, 'upper_arm.R', 'forearm.R');
    expect(right[2], closeTo(1, 1e-3), reason: 'the right arm forward');
    final left = direction(m, 'upper_arm.L', 'forearm.L');
    final rest = direction(posed(raise(), 0), 'upper_arm.L', 'forearm.L');
    for (var k = 0; k < 3; k++) {
      expect(left[k], closeTo(rest[k], 1e-3), reason: 'the left at rest');
    }
    // The hips still rise.
    expect(
      at(m, 'hips')[1] - at(posed(mirrored, 0), 'hips')[1],
      closeTo(0.1, 1e-4),
    );
  });

  test('the hips\' travel across turns round; twice is as made', () {
    final hips = topology.indexOf('hips');
    final rest = mannequin.nodes[hips].translation!;
    final clip = AnimationData(
      name: 'sway',
      channels: [
        AnimationChannelData(
          sampler: 0,
          node: hips,
          path: AnimationPath.translation,
        ),
      ],
      samplers: [
        AnimationSamplerData(
          input: Float32List.fromList([0, 1]),
          output: Float32List.fromList([
            rest.x,
            rest.y,
            rest.z,
            rest.x + 0.2,
            rest.y,
            rest.z + 0.1,
          ]),
          interpolation: AnimationInterpolation.linear,
          width: 3,
        ),
      ],
      duration: 1,
    );
    final once = Mirror3D.clip(mannequin, clip);
    final moved = at(posed(once, 1), 'hips');
    expect(moved[0], closeTo(rest.x - 0.2, 1e-4), reason: 'across: turned');
    expect(moved[2], closeTo(rest.z + 0.1, 1e-4), reason: 'forward: kept');

    final made = raise();
    final twice = Mirror3D.clip(mannequin, Mirror3D.clip(mannequin, made));
    for (final time in const [0.0, 0.5, 1.0]) {
      final a = posed(made, time), b = posed(twice, time);
      for (final bone in const ['upper_arm.L', 'forearm.L', 'hips', 'head']) {
        final p = at(a, bone), q = at(b, bone);
        for (var k = 0; k < 3; k++) {
          expect(q[k], closeTo(p[k], 1e-3), reason: '$bone at $time');
        }
      }
    }
  });

  test(
    'a mirrored state plays its clip mirrored, baked before it plays',
    () async {
      const path = 'assets/models/mannequin.glb';
      final service = Graphics3D(
        device: NullGpuDevice(shaders: rendererNullShaders),
      );
      final engine = Engine(
        config: EngineConfig(services: [service]),
        context: EngineContext(bundle: TestBundle({path: mannequinGlb()})),
      );
      addTearDown(engine.dispose);
      await engine.initialize();
      await service.models.load(path);
      final animators = AnimatorSystem(
        loader: (_) async => const AnimatorGraph(
          entry: 'walk',
          states: [AnimatorState(name: 'walk', mirror: true)],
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
      for (var i = 0; i < 20 && animators.graphOf(figure) == null; i++) {
        await pumpEventQueue();
      }
      final model = service.models.get(path)!;
      expect(model.clips.has('walk~mirror'), isTrue);
      expect(
        model.clips['walk~mirror']!.duration,
        model.clips['walk']!.duration,
      );
      animators.update(1 / 60);
      expect(player.playingClip, 'walk~mirror');
    },
  );
}
