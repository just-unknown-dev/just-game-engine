// 2-D skeleton poses: the setup pose's world transforms (a turned parent
// carrying its child, clockwise on screen, +Y down); a clip's keys added
// to the setup pose — linear, stepped, Bézier — slots switching parts and
// tints; blending the short way round, through a mask; adding a clip's
// difference.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

Skeleton2DData _arm() => Skeleton2DData.of(
  const Skeleton2DFile(
    bones: [
      Bone2D(name: 'root'),
      Bone2D(name: 'upper', parent: 'root', x: 10, rotation: 90, length: 30),
      Bone2D(name: 'lower', parent: 'upper', x: 30, length: 20),
    ],
    slots: [
      Slot2D(name: 'hand', bone: 'lower', attachment: 'open'),
      Slot2D(name: 'glow', bone: 'lower', color: 0x00FFFFFF),
    ],
    clips: {
      'swing': Clip2D(
        name: 'swing',
        duration: 1,
        bones: {
          'upper': {
            'rotate': [Key2D(0, 0), Key2D(1, -90)],
            'scaleX': [Key2D(0, 1, curve: Key2DCurve.stepped), Key2D(1, 2)],
          },
          'lower': {
            'rotate': [
              Key2D(
                0,
                0,
                curve: Key2DCurve.bezier,
                c1x: 0,
                c1y: 1,
                c2x: 0,
                c2y: 1,
              ),
              Key2D(1, 40),
            ],
          },
        },
        attachments: {
          'hand': [(0.0, 'open'), (0.5, 'fist')],
        },
        colors: {
          'glow': [(0.0, 0x00FFFFFF), (1.0, 0xFFFFFFFF)],
        },
      ),
    },
  ),
);

(double, double) _at(Float64List world, int bone) =>
    (world[bone * 6 + 4], world[bone * 6 + 5]);

void main() {
  test('the setup pose: a parent turned 90° clockwise carries its child', () {
    final data = _arm();
    final world = Float64List(data.boneCount * 6);
    worldOf2D(Pose2D(data), world);
    expect(_at(world, 1), (10, 0));
    // The upper arm points down the screen (+Y): its child 30 below it.
    final (x, y) = _at(world, 2);
    expect(x, closeTo(10, 1e-9));
    expect(y, closeTo(30, 1e-9));
    expect(world[2 * 6], closeTo(0, 1e-9), reason: 'x axis (0, 1)');
    expect(world[2 * 6 + 2], closeTo(1, 1e-9));
  });

  test("a clip's keys, added to the setup pose; slots switch", () {
    final data = _arm();
    final pose = Pose2D(data)..sample(data.clips['swing']!, 0.5);
    double channel(int bone, int c) =>
        pose.bones[bone * Bone2DChannel.count + c];
    expect(
      channel(1, Bone2DChannel.rotation),
      closeTo(45, 1e-9),
      reason: 'linear',
    );
    expect(channel(1, Bone2DChannel.scaleX), 1, reason: 'stepped: held');
    // A Bézier that rises at once: well past half way at half time.
    expect(channel(2, Bone2DChannel.rotation), greaterThan(30));
    expect(pose.attachments[0], 'fist');
    expect(pose.colors[1], 0x80FFFFFF);
    pose
      ..setSetup()
      ..sample(data.clips['swing']!, 1);
    expect(channel(1, Bone2DChannel.rotation), closeTo(0, 1e-9));
    expect(channel(1, Bone2DChannel.scaleX), 2);
    final world = Float64List(data.boneCount * 6);
    worldOf2D(pose, world);
    // Turned back to point along +X, stretched twice: the child 60 out.
    expect(_at(world, 2).$1, closeTo(70, 1e-9));
  });

  test('blending goes the short way round, through a mask', () {
    final data = _arm();
    final a = Pose2D(data), b = Pose2D(data);
    const r = Bone2DChannel.rotation, n = Bone2DChannel.count;
    a.bones[n + r] = 350;
    b.bones[n + r] = 10;
    b.bones[2 * n + r] = 60;
    a.blendTo(b, 0.5, Float32List.fromList([0, 1, 0]));
    expect(
      a.bones[n + r] % 360,
      closeTo(0, 1e-9),
      reason: 'through 0, not 180',
    );
    expect(a.bones[2 * n + r], 0, reason: 'masked out');
  });

  test("an additive clip adds its difference from a reference", () {
    final data = _arm();
    final base = Pose2D(data), clip = Pose2D(data), reference = Pose2D(data);
    const n = Bone2DChannel.count;
    clip.bones[n + Bone2DChannel.rotation] = 100;
    clip.bones[n + Bone2DChannel.scaleX] = 2;
    base.addFrom(clip, reference, 0.5);
    expect(base.bones[n + Bone2DChannel.rotation], closeTo(95, 1e-9));
    expect(base.bones[n + Bone2DChannel.scaleX], closeTo(1.5, 1e-9));
    expect(data.subtreeOf(1), [1, 2]);
    expect(math.max(data.boneIndex('lower'), data.slotIndex('glow')), 2);
  });
}
