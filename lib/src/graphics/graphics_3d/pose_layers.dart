/// Putting an animator layer's pose over another's: through a mask of
/// bones, replacing it by a weight — each bone relative to its parent, or
/// in the model's space — or adding to it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_graphics_engine/assets.dart';
import 'package:meta/meta.dart' show internal;

/// [base] made [weight] of the way to [over], node by node through [mask]
/// (every node when null): what an override layer does.
@internal
void blendOver(Pose base, Pose over, double weight, Float32List? mask) {
  if (weight <= 0) return;
  if (mask == null && weight >= 1) {
    base.setFrom(over);
    return;
  }
  final n = math.min(base.nodeCount, over.nodeCount);
  for (var i = 0; i < n; i++) {
    final t = weight * (mask == null ? 1.0 : (i < mask.length ? mask[i] : 0));
    if (t <= 0) continue;
    final u = 1 - t;
    for (var k = i * 3; k < i * 3 + 3; k++) {
      base.translations[k] =
          base.translations[k] * u + over.translations[k] * t;
      base.scales[k] = base.scales[k] * u + over.scales[k] * t;
    }
    _slerpInto(base.rotations, i * 4, base.rotations, over.rotations, t);
  }
  _blendWeights(base, over, weight, mask);
}

/// [base] made [weight] of the way to [over] through [mask] (every node
/// when null) as [blendOver] does — but rotations blended in the model's
/// space: each masked node turns toward the way [over] faces it in the
/// model, whatever its parents do. An upper body through a mask then keeps
/// the way its own clip faces it while the hips under it sway.
///
/// [globals] holds model-space rotations while it works: 12 floats per
/// node (base, over, result).
@internal
void blendOverMeshSpace(
  Pose base,
  Pose over,
  double weight,
  Float32List? mask,
  SkeletonTopology topology,
  Float32List globals,
) {
  if (weight <= 0) return;
  final count = math.min(base.nodeCount, over.nodeCount);
  final parents = topology.parents;
  final b = base.rotations, o = over.rotations;
  for (final i in topology.order) {
    if (i >= count) continue;
    final p = parents[i];
    final g = i * 12;
    // Base and over in model space: parent's times own.
    if (p < 0 || p >= count) {
      _copy4(globals, g, b, i * 4);
      _copy4(globals, g + 4, o, i * 4);
    } else {
      _mul4(globals, g, globals, p * 12, b, i * 4);
      _mul4(globals, g + 4, globals, p * 12 + 4, o, i * 4);
    }
    final t = weight * (mask == null ? 1.0 : (i < mask.length ? mask[i] : 0));
    if (t <= 0) {
      // Unchanged here: follows its (maybe turned) parent.
      if (p < 0 || p >= count) {
        _copy4(globals, g + 8, b, i * 4);
      } else {
        _mul4(globals, g + 8, globals, p * 12 + 8, b, i * 4);
      }
      continue;
    }
    final u = 1 - t;
    for (var k = i * 3; k < i * 3 + 3; k++) {
      base.translations[k] =
          base.translations[k] * u + over.translations[k] * t;
      base.scales[k] = base.scales[k] * u + over.scales[k] * t;
    }
    // Where it faces in the model, then back under its parent's result.
    _slerpInto(globals, g + 8, globals, globals, t, from: g, to: g + 4);
    if (p < 0 || p >= count) {
      _copy4(b, i * 4, globals, g + 8);
    } else {
      _mulInverse4(b, i * 4, globals, p * 12 + 8, globals, g + 8);
    }
  }
  _blendWeights(base, over, weight, mask);
}

/// [clip]'s difference from [reference] (its first frame), [weight] of it,
/// added to [base] node by node through [mask]: what an additive layer
/// does. Translations add, scales multiply, rotations compose.
@internal
void addOver(
  Pose base,
  Pose clip,
  Pose reference,
  double weight,
  Float32List? mask,
) {
  if (weight <= 0) return;
  final n = math.min(
    base.nodeCount,
    math.min(clip.nodeCount, reference.nodeCount),
  );
  for (var i = 0; i < n; i++) {
    final t = weight * (mask == null ? 1.0 : (i < mask.length ? mask[i] : 0));
    if (t <= 0) continue;
    for (var k = i * 3; k < i * 3 + 3; k++) {
      base.translations[k] +=
          (clip.translations[k] - reference.translations[k]) * t;
      final r = reference.scales[k];
      final ratio = r.abs() > 1e-9 ? clip.scales[k] / r : 1.0;
      base.scales[k] *= 1 + (ratio - 1) * t;
    }
    // delta = inverse(reference) · clip, scaled by t, then base · delta.
    final o = i * 4;
    final rr = reference.rotations, cr = clip.rotations;
    final ix = -rr[o], iy = -rr[o + 1], iz = -rr[o + 2], iw = rr[o + 3];
    var dx = iw * cr[o] + ix * cr[o + 3] + iy * cr[o + 2] - iz * cr[o + 1];
    var dy = iw * cr[o + 1] - ix * cr[o + 2] + iy * cr[o + 3] + iz * cr[o];
    var dz = iw * cr[o + 2] + ix * cr[o + 1] - iy * cr[o] + iz * cr[o + 3];
    var dw = iw * cr[o + 3] - ix * cr[o] - iy * cr[o + 1] - iz * cr[o + 2];
    // Toward identity by 1 - t.
    if (dw < 0) {
      dx = -dx;
      dy = -dy;
      dz = -dz;
      dw = -dw;
    }
    dx *= t;
    dy *= t;
    dz *= t;
    dw = dw * t + (1 - t);
    final len = math.sqrt(dx * dx + dy * dy + dz * dz + dw * dw);
    if (len > 1e-12) {
      dx /= len;
      dy /= len;
      dz /= len;
      dw /= len;
    }
    final br = base.rotations;
    final bx = br[o], by = br[o + 1], bz = br[o + 2], bw = br[o + 3];
    br[o] = bw * dx + bx * dw + by * dz - bz * dy;
    br[o + 1] = bw * dy - bx * dz + by * dw + bz * dx;
    br[o + 2] = bw * dz + bx * dy - by * dx + bz * dw;
    br[o + 3] = bw * dw - bx * dx - by * dy - bz * dz;
  }
  // Morph weights add their difference too.
  if (base.weights.isEmpty ||
      clip.weights.length != base.weights.length ||
      reference.weights.length != base.weights.length) {
    return;
  }
  _eachWeighted(base, weight, mask, (k, t) {
    base.weights[k] += (clip.weights[k] - reference.weights[k]) * t;
  });
}

/// [base]'s morph target weights [weight] of the way to [over]'s, node by
/// node through [mask].
void _blendWeights(Pose base, Pose over, double weight, Float32List? mask) {
  if (base.weights.isEmpty || over.weights.length != base.weights.length) {
    return;
  }
  _eachWeighted(base, weight, mask, (k, t) {
    base.weights[k] += (over.weights[k] - base.weights[k]) * t;
  });
}

/// Calls [apply] with each of [pose]'s morph weights (by index) and its
/// node's share: [weight] times its [mask] entry (1 with none).
void _eachWeighted(
  Pose pose,
  double weight,
  Float32List? mask,
  void Function(int k, double t) apply,
) {
  final offsets = pose.morphOffsets, counts = pose.morphCounts;
  for (var i = 0; i < offsets.length; i++) {
    final at = offsets[i];
    if (at < 0) continue;
    final t = weight * (mask == null ? 1.0 : (i < mask.length ? mask[i] : 0));
    if (t <= 0) continue;
    for (var k = at; k < at + counts[i]; k++) {
      apply(k, t);
    }
  }
}

/// Writes into [out] at [o] the rotation [t] of the way from [a] to [b]
/// (at [from] and [to], else both at [o]), the short way round,
/// normalised.
void _slerpInto(
  Float32List out,
  int o,
  Float32List a,
  Float32List b,
  double t, {
  int? from,
  int? to,
}) {
  final ao = from ?? o, bo = to ?? o;
  final u = 1 - t;
  final dot =
      a[ao] * b[bo] +
      a[ao + 1] * b[bo + 1] +
      a[ao + 2] * b[bo + 2] +
      a[ao + 3] * b[bo + 3];
  final sign = dot < 0 ? -1.0 : 1.0;
  var x = a[ao] * u + b[bo] * t * sign;
  var y = a[ao + 1] * u + b[bo + 1] * t * sign;
  var z = a[ao + 2] * u + b[bo + 2] * t * sign;
  var w = a[ao + 3] * u + b[bo + 3] * t * sign;
  final length = math.sqrt(x * x + y * y + z * z + w * w);
  if (length > 1e-12) {
    x /= length;
    y /= length;
    z /= length;
    w /= length;
  }
  out[o] = x;
  out[o + 1] = y;
  out[o + 2] = z;
  out[o + 3] = w;
}

/// Copies the rotation at [ao] in [a] to [o] in [out].
void _copy4(Float32List out, int o, Float32List a, int ao) {
  out[o] = a[ao];
  out[o + 1] = a[ao + 1];
  out[o + 2] = a[ao + 2];
  out[o + 3] = a[ao + 3];
}

/// Writes `a · b` (rotations at [ao] and [bo]) to [o] in [out].
void _mul4(
  Float32List out,
  int o,
  Float32List a,
  int ao,
  Float32List b,
  int bo,
) {
  final ax = a[ao], ay = a[ao + 1], az = a[ao + 2], aw = a[ao + 3];
  final bx = b[bo], by = b[bo + 1], bz = b[bo + 2], bw = b[bo + 3];
  out[o] = aw * bx + ax * bw + ay * bz - az * by;
  out[o + 1] = aw * by - ax * bz + ay * bw + az * bx;
  out[o + 2] = aw * bz + ax * by - ay * bx + az * bw;
  out[o + 3] = aw * bw - ax * bx - ay * by - az * bz;
}

/// Writes `inverse(a) · b` (unit rotations at [ao] and [bo]) to [o] in
/// [out].
void _mulInverse4(
  Float32List out,
  int o,
  Float32List a,
  int ao,
  Float32List b,
  int bo,
) {
  final ax = -a[ao], ay = -a[ao + 1], az = -a[ao + 2], aw = a[ao + 3];
  final bx = b[bo], by = b[bo + 1], bz = b[bo + 2], bw = b[bo + 3];
  out[o] = aw * bx + ax * bw + ay * bz - az * by;
  out[o + 1] = aw * by - ax * bz + ay * bw + az * bx;
  out[o + 2] = aw * bz + ax * by - ay * bx + az * bw;
  out[o + 3] = aw * bw - ax * bx - ay * by - az * bz;
}
