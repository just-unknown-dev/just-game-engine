/// Inverse kinematics maths, shared by 2-D and 3-D skeletons: rotations as
/// quaternions in flat lists, positions as flat lists of 2 or 3 numbers.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// A point or a direction in 3-D.
typedef IKVec = (double, double, double);

/// Quaternion helpers on flat lists (x, y, z, w at an offset).
abstract final class IKQuat {
  /// Writes `a · b` into [out] at [o] (any may be the same list).
  static void multiply(
    Float64List a,
    int ao,
    Float64List b,
    int bo,
    Float64List out,
    int o,
  ) {
    final ax = a[ao], ay = a[ao + 1], az = a[ao + 2], aw = a[ao + 3];
    final bx = b[bo], by = b[bo + 1], bz = b[bo + 2], bw = b[bo + 3];
    out
      ..[o] = aw * bx + ax * bw + ay * bz - az * by
      ..[o + 1] = aw * by - ax * bz + ay * bw + az * bx
      ..[o + 2] = aw * bz + ax * by - ay * bx + az * bw
      ..[o + 3] = aw * bw - ax * bx - ay * by - az * bz;
  }

  /// Writes `inverse(a) · b` (unit [a]) into [out] at [o].
  static void multiplyInverse(
    Float64List a,
    int ao,
    Float64List b,
    int bo,
    Float64List out,
    int o,
  ) {
    final ax = -a[ao], ay = -a[ao + 1], az = -a[ao + 2], aw = a[ao + 3];
    final bx = b[bo], by = b[bo + 1], bz = b[bo + 2], bw = b[bo + 3];
    out
      ..[o] = aw * bx + ax * bw + ay * bz - az * by
      ..[o + 1] = aw * by - ax * bz + ay * bw + az * bx
      ..[o + 2] = aw * bz + ax * by - ay * bx + az * bw
      ..[o + 3] = aw * bw - ax * bx - ay * by - az * bz;
  }

  /// Makes the quaternion at [o] unit length (the identity when zero).
  static void normalize(Float64List q, int o) {
    final l = math.sqrt(
      q[o] * q[o] +
          q[o + 1] * q[o + 1] +
          q[o + 2] * q[o + 2] +
          q[o + 3] * q[o + 3],
    );
    if (l < 1e-12) {
      q
        ..[o] = 0
        ..[o + 1] = 0
        ..[o + 2] = 0
        ..[o + 3] = 1;
      return;
    }
    for (var k = 0; k < 4; k++) {
      q[o + k] /= l;
    }
  }

  /// Writes the turn of [angle] radians about the unit [axis] into [out]
  /// at [o].
  static void axisAngle(IKVec axis, double angle, Float64List out, int o) {
    final s = math.sin(angle / 2);
    out
      ..[o] = axis.$1 * s
      ..[o + 1] = axis.$2 * s
      ..[o + 2] = axis.$3 * s
      ..[o + 3] = math.cos(angle / 2);
  }

  /// [v] turned by the quaternion at [o] in [q].
  static IKVec rotate(Float64List q, int o, IKVec v) {
    final qx = q[o], qy = q[o + 1], qz = q[o + 2], qw = q[o + 3];
    final (x, y, z) = v;
    final tx = 2 * (qy * z - qz * y);
    final ty = 2 * (qz * x - qx * z);
    final tz = 2 * (qx * y - qy * x);
    return (
      x + qw * tx + (qy * tz - qz * ty),
      y + qw * ty + (qz * tx - qx * tz),
      z + qw * tz + (qx * ty - qy * tx),
    );
  }

  /// [v] turned by the inverse of the unit quaternion at [o] in [q].
  static IKVec rotateInverse(Float64List q, int o, IKVec v) {
    final c = Float64List.fromList([-q[o], -q[o + 1], -q[o + 2], q[o + 3]]);
    return rotate(c, 0, v);
  }

  /// Writes the shortest turn taking direction [from] to [to] into [out]
  /// at [o]; false (writing the identity) when either is zero.
  static bool between(IKVec from, IKVec to, Float64List out, int o) {
    final a = IKVecs.normalized(from), b = IKVecs.normalized(to);
    if (a == null || b == null) {
      out
        ..[o] = 0
        ..[o + 1] = 0
        ..[o + 2] = 0
        ..[o + 3] = 1;
      return false;
    }
    final dot = IKVecs.dot(a, b);
    if (dot < -1 + 1e-9) {
      // Half a turn about any axis square to [from].
      var axis = IKVecs.cross(a, (1, 0, 0));
      if (IKVecs.length(axis) < 1e-6) axis = IKVecs.cross(a, (0, 1, 0));
      axisAngle(IKVecs.normalized(axis)!, math.pi, out, o);
      return true;
    }
    final c = IKVecs.cross(a, b);
    out
      ..[o] = c.$1
      ..[o + 1] = c.$2
      ..[o + 2] = c.$3
      ..[o + 3] = 1 + dot;
    normalize(out, o);
    return true;
  }

  /// Writes the turn [t] of the way from the identity to the quaternion
  /// at [o] in [q] back into it (the short way).
  static void scale(Float64List q, int o, double t) {
    if (t >= 1) return;
    if (q[o + 3] < 0) {
      for (var k = 0; k < 4; k++) {
        q[o + k] = -q[o + k];
      }
    }
    for (var k = 0; k < 3; k++) {
      q[o + k] *= t;
    }
    q[o + 3] = q[o + 3] * t + (1 - t);
    normalize(q, o);
  }

  /// The angle, in radians, of the turn at [o] in [q].
  static double angle(Float64List q, int o) =>
      2 * math.acos(q[o + 3].abs().clamp(0.0, 1.0));
}

/// Vector helpers on [IKVec] records.
abstract final class IKVecs {
  /// [a] + [b].
  static IKVec add(IKVec a, IKVec b) => (a.$1 + b.$1, a.$2 + b.$2, a.$3 + b.$3);

  /// [a] − [b].
  static IKVec sub(IKVec a, IKVec b) => (a.$1 - b.$1, a.$2 - b.$2, a.$3 - b.$3);

  /// [a] × [s].
  static IKVec scale(IKVec a, double s) => (a.$1 * s, a.$2 * s, a.$3 * s);

  /// The dot product.
  static double dot(IKVec a, IKVec b) =>
      a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;

  /// The cross product.
  static IKVec cross(IKVec a, IKVec b) => (
    a.$2 * b.$3 - a.$3 * b.$2,
    a.$3 * b.$1 - a.$1 * b.$3,
    a.$1 * b.$2 - a.$2 * b.$1,
  );

  /// The length.
  static double length(IKVec a) => math.sqrt(dot(a, a));

  /// [a] at unit length; null for a zero one.
  static IKVec? normalized(IKVec a) {
    final l = length(a);
    return l < 1e-12 ? null : scale(a, 1 / l);
  }

  /// [a] made [t] of the way to [b].
  static IKVec lerp(IKVec a, IKVec b, double t) => add(a, scale(sub(b, a), t));
}

/// The two turns that bring a two-bone limb's tip to a target — a leg's
/// foot to the ground, an arm's hand to a ledge — by the law of cosines
/// (Daniel Holden's two-joint IK).
///
/// The limb's root is [a], its middle joint [b] and its tip [c], in one
/// space; [aGlobal] and [bGlobal] are the root's and middle's turns in that
/// space (quaternions at 0). It writes into [aTurn] and [bTurn] (at 0) the
/// turns to put after each joint's own (`local · turn`): the root's aims
/// the limb, the middle's bends it. The limb bends in the plane holding
/// [pole] (a point it bends toward — a knee's hint in front of the leg),
/// its middle joint on the pole's side, else the plane it bends in now. A
/// target out of reach is reached toward, the limb stretched straight —
/// or, with [maxStretch] above 1, lengthened up to that much (not done
/// here: the caller scales).
///
/// The triangle is solved in the plane the limb bends in now (where its
/// angles are measured), the tip aimed at the target, and then, with a
/// pole, the limb swung about the line from the root to the target until
/// the middle joint is in the plane of the root, the target and the pole:
/// a target in reach is reached wherever the pole is.
///
/// Returns how far the tip stays from the target after the turns.
double solveTwoBone({
  required IKVec a,
  required IKVec b,
  required IKVec c,
  required IKVec target,
  required Float64List aGlobal,
  required Float64List bGlobal,
  required Float64List aTurn,
  required Float64List bTurn,
  IKVec? pole,
  double eps = 1e-4,
}) {
  final lab = IKVecs.length(IKVecs.sub(b, a));
  final lcb = IKVecs.length(IKVecs.sub(b, c));
  final lat = IKVecs.length(
    IKVecs.sub(target, a),
  ).clamp(eps, math.max(eps, lab + lcb - eps));
  double angleOf(IKVec u, IKVec v) {
    final nu = IKVecs.normalized(u), nv = IKVecs.normalized(v);
    if (nu == null || nv == null) return 0;
    return math.acos(IKVecs.dot(nu, nv).clamp(-1.0, 1.0));
  }

  final acAb0 = angleOf(IKVecs.sub(c, a), IKVecs.sub(b, a));
  final baBc0 = angleOf(IKVecs.sub(a, b), IKVecs.sub(c, b));
  final acAt0 = angleOf(IKVecs.sub(c, a), IKVecs.sub(target, a));
  final acAb1 = math.acos(
    ((lcb * lcb - lab * lab - lat * lat) / (-2 * lab * lat)).clamp(-1.0, 1.0),
  );
  final baBc1 = math.acos(
    ((lat * lat - lab * lab - lcb * lcb) / (-2 * lab * lcb)).clamp(-1.0, 1.0),
  );
  // The bend turns about the normal of the plane the limb is in now: the
  // angles above are measured in it, so they change by just what they
  // turn. Straight, that plane is any holding the limb: the pole's, else
  // any square to the limb.
  final along = IKVecs.sub(c, a);
  var axis0 = IKVecs.normalized(IKVecs.cross(along, IKVecs.sub(b, a)));
  if (axis0 == null && pole != null) {
    axis0 = IKVecs.normalized(IKVecs.cross(along, IKVecs.sub(pole, a)));
  }
  axis0 ??=
      IKVecs.normalized(IKVecs.cross(along, (1, 0, 0))) ??
      IKVecs.normalized(IKVecs.cross(along, (0, 0, 1))) ??
      (1.0, 0.0, 0.0);
  final axis1 =
      IKVecs.normalized(IKVecs.cross(along, IKVecs.sub(target, a))) ?? axis0;
  // The turns in the world: R0 bends at the root (keeping the tip on its
  // line as R1 bends the middle), R2 aims the tip at the target.
  final w0 = Float64List(4), w2 = Float64List(4);
  IKQuat.axisAngle(axis0, acAb1 - acAb0, w0, 0);
  IKQuat.axisAngle(axis1, acAt0, w2, 0);
  final r0 = Float64List(4), r1 = Float64List(4), r2 = Float64List(4);
  IKQuat.axisAngle(
    IKQuat.rotateInverse(aGlobal, 0, axis0),
    acAb1 - acAb0,
    r0,
    0,
  );
  IKQuat.axisAngle(
    IKQuat.rotateInverse(bGlobal, 0, axis0),
    baBc1 - baBc0,
    r1,
    0,
  );
  IKQuat.axisAngle(IKQuat.rotateInverse(aGlobal, 0, axis1), acAt0, r2, 0);
  // In the world the bend comes first, then the aim: R2 · R0, which under
  // the root's own turn is r2 · r0.
  IKQuat.multiply(r2, 0, r0, 0, aTurn, 0);
  bTurn.setAll(0, r1);
  // Toward the pole: R3 swings the limb about the line from the root to
  // the target (the tip, on that line, stays) until the middle joint is
  // on the pole's side of it, in the plane the three make.
  final toTarget = IKVecs.normalized(IKVecs.sub(target, a));
  if (pole != null && toTarget != null) {
    IKVec across(IKVec d) =>
        IKVecs.sub(d, IKVecs.scale(toTarget, IKVecs.dot(d, toTarget)));
    final elbow = across(
      IKQuat.rotate(w2, 0, IKQuat.rotate(w0, 0, IKVecs.sub(b, a))),
    );
    final hint = across(IKVecs.sub(pole, a));
    final scale = lab + lcb;
    if (IKVecs.length(elbow) > 1e-9 * scale &&
        IKVecs.length(hint) > 1e-9 * scale) {
      final swing = math.atan2(
        IKVecs.dot(toTarget, IKVecs.cross(elbow, hint)),
        IKVecs.dot(elbow, hint),
      );
      final r3 = Float64List(4);
      IKQuat.axisAngle(
        IKQuat.rotateInverse(aGlobal, 0, toTarget),
        swing,
        r3,
        0,
      );
      // R3 · R2 · R0 in the world: r3 · r2 · r0 under the root's turn.
      IKQuat.multiply(r3, 0, aTurn, 0, aTurn, 0);
    }
  }
  return (IKVecs.length(IKVecs.sub(target, a)) - lat).abs();
}

/// Moves [points] — [count] joints, [stride] (2 or 3) numbers each — so
/// the last reaches [target], each bone keeping its length
/// ([lengths], `count - 1` of them) and the first staying put: FABRIK
/// (Aristidou and Lasenby). Out of reach, the chain stretches toward it.
/// Stops after [iterations], or within [tolerance] of the target.
///
/// Returns how far the tip stays from the target.
double solveFabrik(
  Float64List points,
  int stride,
  int count,
  Float64List lengths,
  List<double> target, {
  int iterations = 12,
  double tolerance = 1e-4,
}) {
  double distance(int i, List<double> p) {
    var s = 0.0;
    for (var k = 0; k < stride; k++) {
      final d = points[i * stride + k] - p[k];
      s += d * d;
    }
    return math.sqrt(s);
  }

  // Place joint [i] [length] from joint [j], toward where [i] is now.
  void place(int i, int j, double length) {
    var s = 0.0;
    for (var k = 0; k < stride; k++) {
      final d = points[i * stride + k] - points[j * stride + k];
      s += d * d;
    }
    final l = math.sqrt(s);
    final f = l < 1e-12 ? 0.0 : length / l;
    for (var k = 0; k < stride; k++) {
      final from = points[j * stride + k];
      points[i * stride + k] = from + (points[i * stride + k] - from) * f;
    }
  }

  if (count < 2) return 0;
  var total = 0.0;
  for (var i = 0; i < count - 1; i++) {
    total += lengths[i];
  }
  final root = [for (var k = 0; k < stride; k++) points[k]];
  if (distance(0, target) >= total) {
    // Out of reach: straight toward it.
    for (var i = 1; i < count; i++) {
      for (var k = 0; k < stride; k++) {
        points[i * stride + k] = target[k];
      }
      place(i, i - 1, lengths[i - 1]);
    }
    return distance(count - 1, target);
  }
  for (var it = 0; it < iterations; it++) {
    if (distance(count - 1, target) <= tolerance) break;
    // Backward: the tip on the target, each joint toward the next.
    for (var k = 0; k < stride; k++) {
      points[(count - 1) * stride + k] = target[k];
    }
    for (var i = count - 2; i >= 0; i--) {
      place(i, i + 1, lengths[i]);
    }
    // Forward: the root back home, each joint toward the last.
    for (var k = 0; k < stride; k++) {
      points[k] = root[k];
    }
    for (var i = 1; i < count; i++) {
      place(i, i - 1, lengths[i - 1]);
    }
  }
  return distance(count - 1, target);
}

/// One step of cyclic coordinate descent in 3-D: for each joint from the
/// tip's parent back to the root, the turn aiming the tip at [target]
/// about that joint, [weight] of it, at most [maxAngle] radians.
///
/// [positions] holds the [count] joints (3 numbers each, root first, tip
/// last); each turn is written into [turns] (4 numbers per joint, the tip's
/// left as the identity) and applied to the positions below it, so the
/// next joint sees where the tip went. Returns the tip's distance to the
/// target after the pass.
double ccdPass3D(
  Float64List positions,
  int count,
  IKVec target,
  Float64List turns, {
  double weight = 1,
  double maxAngle = math.pi,
}) {
  final q = Float64List(4);
  for (var i = 0; i < count * 4; i += 4) {
    turns
      ..[i] = 0
      ..[i + 1] = 0
      ..[i + 2] = 0
      ..[i + 3] = 1;
  }
  IKVec at(int i) =>
      (positions[i * 3], positions[i * 3 + 1], positions[i * 3 + 2]);
  for (var i = count - 2; i >= 0; i--) {
    final joint = at(i);
    final tip = at(count - 1);
    if (!IKQuat.between(
      IKVecs.sub(tip, joint),
      IKVecs.sub(target, joint),
      q,
      0,
    )) {
      continue;
    }
    IKQuat.scale(q, 0, weight);
    final angle = IKQuat.angle(q, 0);
    if (angle > maxAngle) IKQuat.scale(q, 0, maxAngle / angle);
    turns.setAll(i * 4, q);
    for (var j = i + 1; j < count; j++) {
      final p = IKQuat.rotate(q, 0, IKVecs.sub(at(j), joint));
      positions
        ..[j * 3] = joint.$1 + p.$1
        ..[j * 3 + 1] = joint.$2 + p.$2
        ..[j * 3 + 2] = joint.$3 + p.$3;
    }
  }
  final tip = at(count - 1);
  return IKVecs.length(IKVecs.sub(target, tip));
}
