/// Putting an animator layer's pose over another's: through a mask of
/// bones, replacing it by a weight or adding to it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_graphics_engine/assets.dart';
import 'package:meta/meta.dart' show internal;

/// Each node's share of a layer, 0 or 1, for a layer that moves [bones] —
/// by node name, each with every node under it when [recursive] — of a
/// model of [data]'s nodes. Null for an empty [bones]: every node.
@internal
Float32List? nodeMask(ModelData data, List<String> bones, bool recursive) {
  if (bones.isEmpty) return null;
  final nodes = data.nodes;
  final mask = Float32List(nodes.length);
  final wanted = bones.toSet();
  void cover(int n, int depth) {
    if (n < 0 || n >= nodes.length || depth > 256) return;
    mask[n] = 1;
    if (!recursive) return;
    for (final c in nodes[n].children) {
      cover(c, depth + 1);
    }
  }

  for (var n = 0; n < nodes.length; n++) {
    if (wanted.contains(nodes[n].name)) cover(n, 0);
  }
  return mask;
}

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
}

/// Writes into [out] at [o] the rotation [t] of the way from [a] to [b]
/// (both at [o]), the short way round, normalised.
void _slerpInto(
  Float32List out,
  int o,
  Float32List a,
  Float32List b,
  double t,
) {
  final u = 1 - t;
  final dot =
      a[o] * b[o] +
      a[o + 1] * b[o + 1] +
      a[o + 2] * b[o + 2] +
      a[o + 3] * b[o + 3];
  final sign = dot < 0 ? -1.0 : 1.0;
  var x = a[o] * u + b[o] * t * sign;
  var y = a[o + 1] * u + b[o + 1] * t * sign;
  var z = a[o + 2] * u + b[o + 2] * t * sign;
  var w = a[o + 3] * u + b[o + 3] * t * sign;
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
