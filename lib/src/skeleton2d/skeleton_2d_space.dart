/// The way between a 2-D skeleton's space and the world.
library;

import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:meta/meta.dart' show internal;

import 'skeleton_2d_component.dart';

/// The way between a skeleton's space and the world: its entity's
/// transform, its facing and its scale.
@internal
final class Skeleton2DSpace {
  /// The space of [c]'s skeleton on an entity whose world matrix is [m].
  Skeleton2DSpace(Float64List m, Skeleton2DComponent c)
    : a = m[0],
      b = m[4],
      c = m[1],
      d = m[5],
      tx = m[12],
      ty = m[13],
      fx = (c.facesLeft ? -1.0 : 1.0) / (c.scale == 0 ? 1.0 : c.scale),
      fy = 1 / (c.scale == 0 ? 1.0 : c.scale);

  final double a, b, c, d, tx, ty, fx, fy;

  /// The point at ([x], [y]) in the skeleton, in the world.
  Offset toWorld(double x, double y) {
    final sx = x * fx, sy = y * fy;
    return Offset(a * sx + b * sy + tx, c * sx + d * sy + ty);
  }

  /// The world point ([x], [y]) in the skeleton.
  Offset toSkeleton(double x, double y) => directionToSkeleton(x - tx, y - ty);

  /// The world direction ([x], [y]) in the skeleton.
  Offset directionToSkeleton(double x, double y) {
    final det = a * d - b * c;
    if (det.abs() < 1e-12) return Offset.zero;
    final lx = (d * x - b * y) / det, ly = (-c * x + a * y) / det;
    return Offset(lx / fx, ly / fy);
  }
}
