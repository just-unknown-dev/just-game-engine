/// IK on 2-D skeletons: a bone aiming at a target, or a two-bone limb
/// reaching it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'skeleton_2d_data.dart';

/// Solves [pose]'s skeleton's IK constraints (the file's `ik`, in order)
/// at their mixes ([Pose2D.ikMix]): one bone turns to point its x axis at
/// the target bone; two bones — a parent and its child — bend to put the
/// child's tip on it, the way [Ik2DConstraint.bendPositive] says. Turns
/// only: places and lengths stay. [world] is worked out again as it goes
/// (see [worldOf2D]) and is the pose's when it returns.
void solveIk2D(Pose2D pose, Float64List world) {
  final data = pose.data;
  final file = data.file;
  if (file.ik.isEmpty) return;
  worldOf2D(pose, world);
  for (var i = 0; i < file.ik.length; i++) {
    final c = file.ik[i];
    final mix = pose.ikMix[i];
    if (mix <= 0 || c.bones.isEmpty) continue;
    final target = data.boneIndex(c.target);
    if (target < 0) continue;
    final tx = world[target * 6 + 4], ty = world[target * 6 + 5];
    if (c.bones.length == 1) {
      final b = data.boneIndex(c.bones.first);
      if (b < 0) continue;
      aimBone2D(pose, world, b, tx, ty, mix);
    } else {
      final parent = data.boneIndex(c.bones[0]);
      final child = data.boneIndex(c.bones[1]);
      if (parent < 0 || child < 0 || data.parents[child] != parent) continue;
      twoBoneIk2D(pose, world, parent, child, tx, ty, c.bendPositive, mix);
    }
    worldOf2D(pose, world);
  }
}

/// The world angle of bone [b]'s x axis, radians.
double _angleOf(Float64List world, int b) =>
    math.atan2(world[b * 6 + 2], world[b * 6]);

/// [degrees] brought into −180…180.
double _wrap(double degrees) {
  var d = degrees % 360;
  if (d > 180) d -= 360;
  return d;
}

/// Turns bone [b] (its local rotation) so its x axis points at ([tx],
/// [ty]) (skeleton space), [mix] of the way. [world] is [pose]'s, and is
/// not worked out again.
void aimBone2D(
  Pose2D pose,
  Float64List world,
  int b,
  double tx,
  double ty,
  double mix,
) {
  final want = math.atan2(ty - world[b * 6 + 5], tx - world[b * 6 + 4]);
  final turn = _wrap((want - _angleOf(world, b)) * 180 / math.pi);
  pose.bones[b * Bone2DChannel.count + Bone2DChannel.rotation] += turn * mix;
}

/// Bends [parent] and [child] so the child's tip — its length along its x
/// axis — reaches ([tx], [ty]) (skeleton space; or as near as their
/// lengths allow), the joint bending one way or the other by
/// [bendPositive], [mix] of the way. [world] is [pose]'s on the way in;
/// on the way out it is worked out only as far as the parent's turn.
void twoBoneIk2D(
  Pose2D pose,
  Float64List world,
  int parent,
  int child,
  double tx,
  double ty,
  bool bendPositive,
  double mix,
) {
  const n = Bone2DChannel.count, r = Bone2DChannel.rotation;
  final px = world[parent * 6 + 4], py = world[parent * 6 + 5];
  final cx = world[child * 6 + 4], cy = world[child * 6 + 5];
  // The child's tip, in the world: its length along its x axis.
  final length = pose.data.file.bones[child].length;
  final ex = cx + world[child * 6] * length;
  final ey = cy + world[child * 6 + 2] * length;
  final l1 = math.sqrt((cx - px) * (cx - px) + (cy - py) * (cy - py));
  final l2 = math.sqrt((ex - cx) * (ex - cx) + (ey - cy) * (ey - cy));
  if (l1 < 1e-9 || l2 < 1e-9) {
    aimBone2D(pose, world, parent, tx, ty, mix);
    return;
  }
  final dx = tx - px, dy = ty - py;
  final d = math
      .sqrt(dx * dx + dy * dy)
      .clamp((l1 - l2).abs() + 1e-6, l1 + l2 - 1e-6);
  // The angle at the parent's joint between the target and the upper bone.
  final cosA = ((l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)).clamp(-1.0, 1.0);
  final a = math.acos(cosA) * (bendPositive ? 1 : -1);
  final toTarget = math.atan2(dy, dx);
  // The upper bone along toTarget turned by a; the lower toward the target
  // from the elbow that makes.
  final upper = toTarget - a;
  // Where the parent's x axis must point for the elbow (the child's
  // origin) to lie along `upper`: the child's origin may sit off the
  // parent's axis.
  final offset = math.atan2(cy - py, cx - px) - _angleOf(world, parent);
  final parentTurn = _wrap(
    (upper - offset - _angleOf(world, parent)) * 180 / math.pi,
  );
  pose.bones[parent * n + r] += parentTurn * mix;
  worldOf2D(pose, world);
  final ex2 = world[child * 6 + 4], ey2 = world[child * 6 + 5];
  final lower = math.atan2(ty - ey2, tx - ex2);
  final childTurn = _wrap((lower - _angleOf(world, child)) * 180 / math.pi);
  pose.bones[child * n + r] += childTurn * mix;
}

/// Turns the bones of [chain] (indices, root first, each the next's
/// parent) so the last one's tip reaches ([tx], [ty]) (skeleton space),
/// cyclic coordinate descent: [iterations] passes from the tip back, each
/// bone turning its tip toward the target — [mix] of the way in the end.
/// [world] is [pose]'s on the way in and out.
void ccdIk2D(
  Pose2D pose,
  Float64List world,
  List<int> chain,
  double tx,
  double ty, {
  int iterations = 10,
  double mix = 1,
  double tolerance = 0.5,
}) {
  if (chain.isEmpty || mix <= 0) return;
  const n = Bone2DChannel.count, r = Bone2DChannel.rotation;
  final start = [for (final b in chain) pose.bones[b * n + r]];
  final tip = chain.last;
  final length = pose.data.file.bones[tip].length;
  for (var pass = 0; pass < iterations; pass++) {
    for (var k = chain.length - 1; k >= 0; k--) {
      final b = chain[k];
      final ex = world[tip * 6 + 4] + world[tip * 6] * length;
      final ey = world[tip * 6 + 5] + world[tip * 6 + 2] * length;
      final ox = world[b * 6 + 4], oy = world[b * 6 + 5];
      final from = math.atan2(ey - oy, ex - ox);
      final to = math.atan2(ty - oy, tx - ox);
      pose.bones[b * n + r] += _wrap((to - from) * 180 / math.pi);
      worldOf2D(pose, world);
    }
    final ex = world[tip * 6 + 4] + world[tip * 6] * length;
    final ey = world[tip * 6 + 5] + world[tip * 6 + 2] * length;
    if ((ex - tx) * (ex - tx) + (ey - ty) * (ey - ty) <=
        tolerance * tolerance) {
      break;
    }
  }
  if (mix < 1) {
    for (var k = 0; k < chain.length; k++) {
      final o = chain[k] * n + r;
      pose.bones[o] = start[k] + _wrap(pose.bones[o] - start[k]) * mix;
    }
    worldOf2D(pose, world);
  }
}

/// The world angle of bone [b]'s x axis in [world], degrees.
double boneAngle2D(Float64List world, int b) =>
    _angleOf(world, b) * 180 / math.pi;
