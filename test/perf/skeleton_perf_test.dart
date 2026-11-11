// What a model's skeleton work costs to sample: 20 characters of 65 joints,
// each with a masked layer, two two-bone limbs and a look at, against the
// same characters with none of it. Prints what it measured and fails only
// when something is badly wrong (see performance_test.dart). Tagged
// `perf`: `flutter test --tags perf --run-skipped`.
@Tags(['perf'])
library;

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, Renderer3D, gltfToEngine, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

int _median(List<int> samples) {
  final sorted = [...samples]..sort();
  return sorted[sorted.length ~/ 2];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('20 characters of 65 joints: masks, IK and a look at', () async {
    final renderer = await Renderer3D.create(
      NullGpuDevice(shaders: rendererNullShaders),
    );
    final GpuModel model = await renderer.uploader.upload(
      await loadModelData(jointChainGlb(65), name: 'chain'),
    );
    final topology = SkeletonTopology.of(model.data);
    final joints = model.data.skins.single.joints;

    AnimationPlayerComponent character({required bool rigged}) {
      final p = AnimationPlayerComponent(clip: 'wave');
      if (!rigged) return p;
      final upper = AnimationLayerPlayback('Upper')
        ..weight = 1
        ..presence = 1
        ..presenceTarget = 1
        ..bones = [topology.nameOf(joints[32])!];
      upper.player.play('wave', fade: 0);
      p.layers.add(upper);
      final a = TwoBoneIK3DModifier()
        ..tip = joints[20]
        ..middle = joints[19]
        ..root = joints[18];
      a.goal.take(Vector3(0.1, -1.8, 0));
      final b = TwoBoneIK3DModifier()
        ..tip = joints[50]
        ..middle = joints[49]
        ..root = joints[48];
      b.goal.take(Vector3(-0.2, -5, 0.1));
      final look = LookAt3DModifier()
        ..bones = [joints[60], joints[62], joints[64]]
        ..shares = const [1 / 6, 2 / 6, 3 / 6];
      look.goal.take(Vector3(3, -6, 2));
      p.modifiers = PoseModifierStack3D()
        ..modifiers.addAll([look, a, b]);
      return p;
    }

    int run(bool rigged) {
      final players = [for (var i = 0; i < 20; i++) character(rigged: rigged)];
      final scratch = [
        for (var i = 0; i < 20; i++) PlayerScratch(model.data.nodes.length),
      ];
      final poses = [for (var i = 0; i < 20; i++) Pose.rest(model.data)];
      final matrices = Float32List(model.data.nodes.length * 16);
      final root = Matrix4.identity()..multiply(gltfToEngine);
      final samples = <int>[];
      for (var frame = 0; frame < 60; frame++) {
        for (final p in players) {
          Animation3DSystem.advancePlayer(p, model, 1 / 60);
        }
        final watch = Stopwatch()..start();
        for (var i = 0; i < 20; i++) {
          samplePlayer(
            players[i],
            model,
            poses[i],
            scratch[i],
            modelRoot: root,
          );
          topology.evaluate(poses[i], matrices);
        }
        samples.add(watch.elapsedMicroseconds);
      }
      return _median(samples.skip(10).toList());
    }

    final plain = run(false);
    final rigged = run(true);
    debugPrint(
      'skeleton work, 20 × 65 joints: $plain µs plain, $rigged µs with a '
      'masked layer, two limbs and a look at each',
    );
    // Generous: ten times what a busy machine measures.
    expect(rigged, lessThan(60000));
  });
}
