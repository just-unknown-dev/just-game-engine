// IK on 2-D skeletons: a two-bone arm's hand put on its target, bending
// the way it is told, half way at half mix, as near as it reaches when it
// is too far; one bone aiming at a target.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

Skeleton2DData _arm({
  bool bendPositive = true,
  double mix = 1,
  int bones = 2,
}) => Skeleton2DData.of(
  Skeleton2DFile(
    bones: const [
      Bone2D(name: 'root'),
      Bone2D(name: 'upper', parent: 'root', length: 30),
      Bone2D(name: 'lower', parent: 'upper', x: 30, length: 30),
      Bone2D(name: 'target', parent: 'root', x: 30, y: 30),
    ],
    ik: [
      Ik2DConstraint(
        name: 'arm',
        bones: bones == 2 ? const ['upper', 'lower'] : const ['upper'],
        target: 'target',
        bendPositive: bendPositive,
        mix: mix,
      ),
    ],
  ),
);

/// Bone [b]'s tip: its length along its x axis.
(double, double) _tip(Pose2D pose, Float64List world, int b) {
  final length = pose.data.file.bones[b].length;
  return (
    world[b * 6 + 4] + world[b * 6] * length,
    world[b * 6 + 5] + world[b * 6 + 2] * length,
  );
}

void main() {
  test("a two-bone arm's hand on its target, bending as told", () {
    for (final bend in [true, false]) {
      final data = _arm(bendPositive: bend);
      final pose = Pose2D(data);
      final world = Float64List(data.boneCount * 6);
      solveIk2D(pose, world);
      final (x, y) = _tip(pose, world, 2);
      expect(x, closeTo(30, 1e-6), reason: 'bend $bend');
      expect(y, closeTo(30, 1e-6), reason: 'bend $bend');
      // The elbow on one side of the line to the target, or the other.
      final ex = world[2 * 6 + 4], ey = world[2 * 6 + 5];
      final side = 30 * ey - 30 * ex;
      expect(side > 0, bend ? isFalse : isTrue, reason: 'bend $bend');
    }
  });

  test('half way at half mix; as near as it reaches when too far', () {
    final half = _arm(mix: 0.5);
    final pose = Pose2D(half);
    final world = Float64List(half.boneCount * 6);
    solveIk2D(pose, world);
    final (x, y) = _tip(pose, world, 2);
    expect(
      math.sqrt((x - 30) * (x - 30) + (y - 30) * (y - 30)),
      greaterThan(1),
    );
    expect(y, greaterThan(0));

    final far = Skeleton2DData.of(
      half.file.copyWith(
        bones: [
          ...half.file.bones.take(3),
          const Bone2D(name: 'target', parent: 'root', x: 0, y: 200),
        ],
        ik: [half.file.ik.single.copyWith(mix: 1)],
      ),
    );
    final reach = Pose2D(far);
    final w2 = Float64List(far.boneCount * 6);
    solveIk2D(reach, w2);
    final (fx, fy) = _tip(reach, w2, 2);
    expect(fx, closeTo(0, 0.1));
    expect(fy, closeTo(60, 0.1), reason: 'straight toward it, full length');
  });

  test('one bone aims at its target', () {
    final data = _arm(bones: 1);
    final pose = Pose2D(data);
    final world = Float64List(data.boneCount * 6);
    solveIk2D(pose, world);
    final angle = math.atan2(world[1 * 6 + 2], world[1 * 6]);
    expect(angle, closeTo(math.pi / 4, 1e-9));
  });
}
