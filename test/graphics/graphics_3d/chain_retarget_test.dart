// Retargeting by named chains (Unreal's IK Rig chains): a chain of three
// joints onto a chain of five — each joint turning as the source's at the
// same share of the length, the tip going the same way; with IK on, the
// end exactly where the source's is, scaled, so a planted foot stays
// planted; chains matched by name or by a map; and a clip from a humanoid
// found for a model that only names chains.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';

const _three = RigFile(
  chains: [RigChain(name: 'body', start: 'joint 0', end: 'joint 2')],
);

RigFile _five({bool ik = false, String name = 'body'}) => RigFile(
  chains: [RigChain(name: name, start: 'joint 0', end: 'joint 4', ik: ik)],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ModelData three;
  late ModelData five;
  late AnimationData wave;

  setUpAll(() async {
    three = await loadModelData(jointChainGlb(3), name: 'three');
    five = await loadModelData(jointChainGlb(5), name: 'five');
    wave = three.animations.singleWhere((a) => a.name == 'wave');
  });

  /// Where [node] of [model] is in [clip] at [time], in the model's space.
  List<double> at(
    ModelData model,
    AnimationData clip,
    double time,
    String node,
  ) {
    final t = SkeletonTopology.of(model);
    final pose = Pose.rest(model);
    AnimationClip(clip).sample(time, pose);
    final m = Float32List(t.nodeCount * 16);
    t.evaluate(pose, m);
    final n = t.indexOf(node) * 16;
    return [m[n + 12], m[n + 13], m[n + 14]];
  }

  List<double> unit(List<double> a, List<double> b) {
    final d = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
    final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    return [d[0] / l, d[1] / l, d[2] / l];
  }

  double degreesBetween(List<double> a, List<double> b) =>
      math.acos((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0)) *
      180 /
      math.pi;

  test('a chain of three onto five: every joint turns, the tip the same '
      'way', () {
    final baked = Retarget3D.chains(
      source: three,
      sourceRig: _three,
      target: five,
      targetRig: _five(),
      clip: wave,
    )!;
    final ft = SkeletonTopology.of(five);
    expect(
      {
        for (final c in baked.channels)
          if (c.path == AnimationPath.rotation) c.node,
      },
      {for (var j = 0; j < 5; j++) ft.indexOf('joint $j')},
    );
    final source = unit(
      at(three, wave, 0.5, 'joint 0'),
      at(three, wave, 0.5, 'joint 2'),
    );
    final target = unit(
      at(five, baked, 0.5, 'joint 0'),
      at(five, baked, 0.5, 'joint 4'),
    );
    expect(degreesBetween(source, [0, 1, 0]), greaterThan(5), reason: 'bent');
    expect(degreesBetween(source, target), lessThan(3));
  });

  test('with IK the end is where the source\'s is, scaled by the lengths', () {
    final baked = Retarget3D.chains(
      source: three,
      sourceRig: _three,
      target: five,
      targetRig: _five(ik: true),
      clip: wave,
    )!;
    for (final time in const [0.0, 0.25, 0.5, 0.75, 1.0]) {
      final s = at(three, wave, time, 'joint 2');
      final t = at(five, baked, time, 'joint 4');
      for (var k = 0; k < 3; k++) {
        expect(t[k], closeTo(s[k] * 2, 1e-3), reason: 'at $time');
      }
    }
  });

  test('a planted foot stays planted with IK, and slides without', () {
    // The three-joint chain as a leg: its root (the hip) swaying along X
    // while its end (the foot) stays at (0, 0.18, 0); keys where the bake
    // puts its own, 30 a second.
    final ft = SkeletonTopology.of(three);
    const frames = 31;
    final times = Float32List(frames);
    final hips = Float32List(frames * 3);
    final thigh = Float32List(frames * 4);
    final shin = Float32List(frames * 4);
    final foot = Float32List(frames * 4);
    void turn(Float32List out, int i, double angle) {
      out
        ..[i * 4 + 2] = math.sin(angle / 2)
        ..[i * 4 + 3] = math.cos(angle / 2);
    }

    for (var i = 0; i < frames; i++) {
      times[i] = i / (frames - 1);
      final hx = -0.05 + 0.1 * times[i];
      final ex = -hx, ey = 0.18;
      final d = math.sqrt(ex * ex + ey * ey);
      final bend = math.acos(d / 0.2);
      final aim = math.atan2(-ex, ey);
      // Turning by a about Z takes +Y to (-sin a, cos a).
      final a0 = aim + bend;
      final kx = hx - 0.1 * math.sin(a0), ky = 0.1 * math.cos(a0);
      final a1 = math.atan2(-(0 - kx), 0.18 - ky);
      hips[i * 3] = hx;
      turn(thigh, i, a0);
      turn(shin, i, a1 - a0);
      turn(foot, i, -a1);
    }
    AnimationSamplerData keys(Float32List out, int width) =>
        AnimationSamplerData(
          input: times,
          output: out,
          interpolation: AnimationInterpolation.linear,
          width: width,
        );
    final step = AnimationData(
      name: 'step',
      channels: [
        AnimationChannelData(
          sampler: 0,
          node: ft.indexOf('joint 0'),
          path: AnimationPath.translation,
        ),
        AnimationChannelData(
          sampler: 1,
          node: ft.indexOf('joint 0'),
          path: AnimationPath.rotation,
        ),
        AnimationChannelData(
          sampler: 2,
          node: ft.indexOf('joint 1'),
          path: AnimationPath.rotation,
        ),
        AnimationChannelData(
          sampler: 3,
          node: ft.indexOf('joint 2'),
          path: AnimationPath.rotation,
        ),
      ],
      samplers: [keys(hips, 3), keys(thigh, 4), keys(shin, 4), keys(foot, 4)],
      duration: 1,
    );
    // The source's foot is planted.
    for (var i = 0; i < frames; i += 5) {
      final f = at(three, step, times[i], 'joint 2');
      expect(f[0], closeTo(0, 1e-4));
      expect(f[1], closeTo(0.18, 1e-4));
    }

    double slide({required bool ik}) {
      final baked = Retarget3D.chains(
        source: three,
        sourceRig: _three,
        target: five,
        targetRig: _five(ik: ik),
        clip: step,
      )!;
      var most = 0.0;
      for (var i = 0; i < frames; i++) {
        final f = at(five, baked, times[i], 'joint 4');
        // Twice as long a leg: its foot planted twice as high.
        final dx = f[0], dy = f[1] - 0.36, dz = f[2];
        most = math.max(most, math.sqrt(dx * dx + dy * dy + dz * dz));
      }
      return most;
    }

    expect(slide(ik: true), lessThan(2e-3));
    expect(slide(ik: false), greaterThan(0.02));
  });

  test('chains pair by name, or by the map asked for', () {
    expect(
      Retarget3D.chains(
        source: three,
        sourceRig: _three,
        target: five,
        targetRig: _five(name: 'tail'),
        clip: wave,
      ),
      isNull,
    );
    expect(
      Retarget3D.chains(
        source: three,
        sourceRig: _three,
        target: five,
        targetRig: _five(name: 'tail'),
        clip: wave,
        options: const Retarget3DOptions(chainMap: {'tail': 'body'}),
      ),
      isNotNull,
    );
  });

  test(
    'a humanoid\'s clip is found for a model that only names chains',
    () async {
      const anims = 'assets/anims/mannequin.glb';
      const snake = 'assets/models/snake.glb';
      final files = <String, Uint8List>{
        anims: mannequinGlb(),
        snake: jointChainGlb(5),
        '$anims.rig.json': utf8.encode(
          const RigFile(
            chains: [RigChain(name: 'body', start: 'hips', end: 'head')],
          ).encode(),
        ),
        '$snake.rig.json': utf8.encode(_five().encode()),
      };
      final sources = ClipSources3D(
        (path) async => files[path]!,
        Skeletons3D((path) async => files[path]),
      );
      final mannequin = (await sources.sourceData(anims))!;
      final target = (await sources.sourceData(snake))!;
      final walk = mannequin.animations.singleWhere((a) => a.name == 'walk');
      final baked = await sources.bake(
        source: mannequin,
        sourcePath: anims,
        target: target,
        targetPath: snake,
        clip: walk,
        name: '$anims#walk',
      );
      expect(baked, isNotNull);
      expect(baked!.name, '$anims#walk');
      final tt = SkeletonTopology.of(target);
      expect(baked.channels.map((c) => c.node).toSet(), {
        for (var j = 0; j < 5; j++) tt.indexOf('joint $j'),
      });
    },
  );
}
