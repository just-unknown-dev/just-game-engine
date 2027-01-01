/// Mirrored clips: a clip baked with left and right swapped.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

/// Bakes a model's clips with left and right swapped, as Unity's Mirror
/// and Unreal's mirror data tables do: a left punch becomes a right one.
///
/// Each bone takes its twin's pose across the body ([twinsOf]), seen in a
/// mirror through the plane the model's sideways axis (its rig's up ×
/// forward; glTF's X) is square to: `bone = M(twin) · M(twinRest)⁻¹ ·
/// boneRest`, where `M` reflects a turn — so a skeleton whose two sides'
/// rests differ still lands on its own rest. The root's travel across the
/// body turns round with it.
///
/// The result is plain animation data at [rate] keys a second, as a
/// retargeted clip is.
abstract final class Mirror3D {
  /// Each node of [model]'s twin across the body, by index: [rig]'s mirror
  /// pairs, its humanoid bones' (`leftHand` with `rightHand`), else what
  /// the names say ([MirrorNames]: `hand.L` with `hand.R`), else itself.
  static Int32List twinsOf(ModelData model, RigFile? rig) {
    final t = SkeletonTopology.of(model);
    final explicit = <String, String>{...?rig?.mirror};
    if (rig != null) {
      for (final b in HumanoidBone.values) {
        final twin = b.mirror;
        if (twin == b) continue;
        final mine = rig.boneOf(b), theirs = rig.boneOf(twin);
        if (mine != null && theirs != null) explicit[mine] = theirs;
      }
    }
    return Int32List.fromList(
      MirrorNames.pairs([
        for (var n = 0; n < t.nodeCount; n++) t.nameOf(n),
      ], explicit: explicit),
    );
  }

  /// [clip] of [model] with left and right swapped, called [name] (the
  /// clip's own with `~mirror` when null), keyed [rate] times a second.
  static AnimationData clip(
    ModelData model,
    AnimationData clip, {
    RigFile? rig,
    String? name,
    double rate = 30,
  }) {
    final t = SkeletonTopology.of(model);
    final count = t.nodeCount;
    final twins = twinsOf(model, rig);
    // The plane's normal: the model's sideways axis, up × forward.
    final (fx, fy, fz) = (rig?.forward ?? RigAxis.positiveZ).vector;
    final (ux, uy, uz) = (rig?.up ?? RigAxis.positiveY).vector;
    final nx = (uy * fz - uz * fy).toDouble();
    final ny = (uz * fx - ux * fz).toDouble();
    final nz = (ux * fy - uy * fx).toDouble();

    // Rest, in model space: turns, places, and each node's scale.
    final rest = t.restModelSpace;
    final restRot = Float64List(count * 4);
    final restPos = Float64List(count * 3);
    final restScale = Float64List(count);
    for (var n = 0; n < count; n++) {
      _rotationOf(rest, n * 16, restRot, n * 4);
      restPos
        ..[n * 3] = rest[n * 16 + 12]
        ..[n * 3 + 1] = rest[n * 16 + 13]
        ..[n * 3 + 2] = rest[n * 16 + 14];
      restScale[n] = math.max(
        1e-9,
        math.sqrt(
          rest[n * 16] * rest[n * 16] +
              rest[n * 16 + 1] * rest[n * 16 + 1] +
              rest[n * 16 + 2] * rest[n * 16 + 2],
        ),
      );
    }
    // Each node's fixed part: M(twinRest)⁻¹ · boneRest.
    final fix = Float64List(count * 4);
    final q = Float64List(4);
    for (var n = 0; n < count; n++) {
      _reflect(restRot, twins[n] * 4, q, nx, ny, nz);
      _conjugate(q);
      _multiply(q, 0, restRot, n * 4, fix, n * 4);
    }

    // Which channels each node gets: those its twin has.
    final rotated = <int>{}, moved = <int>{};
    final scaledFrom = <int, int>{};
    for (final c in clip.channels) {
      if (c.node < 0 || c.node >= count) continue;
      for (var n = 0; n < count; n++) {
        if (twins[n] != c.node) continue;
        switch (c.path) {
          case AnimationPath.rotation:
            rotated.add(n);
          case AnimationPath.translation:
            moved.add(n);
          case AnimationPath.scale:
            scaledFrom[n] = c.sampler;
          default:
            break;
        }
      }
    }

    final duration = clip.duration;
    final frames = math.max(2, (duration * rate).ceil() + 1);
    final times = Float32List(frames);
    for (var i = 0; i < frames; i++) {
      times[i] = duration * i / (frames - 1);
    }
    final rotations = {for (final n in rotated) n: Float32List(frames * 4)};
    final translations = {for (final n in moved) n: Float32List(frames * 3)};

    final sampled = AnimationClip(clip);
    final pose = Pose(count);
    final m = Float32List(count * 16);
    final rot = Float64List(count * 4), pos = Float64List(count * 3);
    final local = Float64List(4), parent = Float64List(4);
    for (var i = 0; i < frames; i++) {
      pose.setRest(model);
      sampled.sample(times[i], pose);
      t.evaluate(pose, m);
      for (var n = 0; n < count; n++) {
        final a = twins[n];
        // The turn: the twin's, reflected, onto this bone's rest.
        _rotationOf(m, a * 16, q, 0);
        _reflect(q, 0, q, nx, ny, nz);
        _multiply(q, 0, fix, n * 4, rot, n * 4);
        // The place: the twin's travel from its rest, reflected.
        final dx = m[a * 16 + 12] - restPos[a * 3];
        final dy = m[a * 16 + 13] - restPos[a * 3 + 1];
        final dz = m[a * 16 + 14] - restPos[a * 3 + 2];
        final d = 2 * (dx * nx + dy * ny + dz * nz);
        pos
          ..[n * 3] = restPos[n * 3] + dx - d * nx
          ..[n * 3 + 1] = restPos[n * 3 + 1] + dy - d * ny
          ..[n * 3 + 2] = restPos[n * 3 + 2] + dz - d * nz;
      }
      for (final n in rotated) {
        final p = t.parents[n];
        if (p < 0) {
          for (var k = 0; k < 4; k++) {
            local[k] = rot[n * 4 + k];
          }
        } else {
          for (var k = 0; k < 4; k++) {
            parent[k] = rot[p * 4 + k];
          }
          _conjugate(parent);
          _multiply(parent, 0, rot, n * 4, local, 0);
        }
        _normalize(local);
        final out = rotations[n]!;
        if (i > 0) {
          final dot =
              out[(i - 1) * 4] * local[0] +
              out[(i - 1) * 4 + 1] * local[1] +
              out[(i - 1) * 4 + 2] * local[2] +
              out[(i - 1) * 4 + 3] * local[3];
          if (dot < 0) {
            for (var k = 0; k < 4; k++) {
              local[k] = -local[k];
            }
          }
        }
        for (var k = 0; k < 4; k++) {
          out[i * 4 + k] = local[k];
        }
      }
      for (final n in moved) {
        final p = t.parents[n];
        final out = translations[n]!;
        if (p < 0) {
          out
            ..[i * 3] = pos[n * 3]
            ..[i * 3 + 1] = pos[n * 3 + 1]
            ..[i * 3 + 2] = pos[n * 3 + 2];
          continue;
        }
        // Into the parent's space: its turn undone, its scale divided out.
        for (var k = 0; k < 4; k++) {
          parent[k] = rot[p * 4 + k];
        }
        _conjugate(parent);
        final s = restScale[p];
        final v = _rotate(
          parent,
          pos[n * 3] - pos[p * 3],
          pos[n * 3 + 1] - pos[p * 3 + 1],
          pos[n * 3 + 2] - pos[p * 3 + 2],
        );
        out
          ..[i * 3] = v.$1 / s
          ..[i * 3 + 1] = v.$2 / s
          ..[i * 3 + 2] = v.$3 / s;
      }
    }

    final samplers = <AnimationSamplerData>[];
    final channels = <AnimationChannelData>[];
    void add(int node, AnimationPath path, AnimationSamplerData sampler) {
      channels.add(
        AnimationChannelData(sampler: samplers.length, node: node, path: path),
      );
      samplers.add(sampler);
    }

    for (final n in t.order) {
      if (rotations[n] case final out?) {
        add(
          n,
          AnimationPath.rotation,
          AnimationSamplerData(
            input: times,
            output: out,
            interpolation: AnimationInterpolation.linear,
            width: 4,
          ),
        );
      }
      if (translations[n] case final out?) {
        add(
          n,
          AnimationPath.translation,
          AnimationSamplerData(
            input: times,
            output: out,
            interpolation: AnimationInterpolation.linear,
            width: 3,
          ),
        );
      }
      if (scaledFrom[n] case final s?) {
        add(n, AnimationPath.scale, clip.samplers[s]);
      }
    }
    return AnimationData(
      name: name ?? ClipRef.mirrorKey(clip.name),
      channels: channels,
      samplers: samplers,
      duration: duration,
    );
  }
}

/// The turn at [from] of [q], seen in the mirror whose normal is
/// ([nx], [ny], [nz]), into [out] (which may be [q] at 0).
void _reflect(
  Float64List q,
  int from,
  Float64List out,
  double nx,
  double ny,
  double nz,
) {
  final x = q[from], y = q[from + 1], z = q[from + 2], w = q[from + 3];
  // A turn's axis is a pseudo-vector: reflected and negated.
  final d = 2 * (x * nx + y * ny + z * nz);
  out
    ..[0] = -x + d * nx
    ..[1] = -y + d * ny
    ..[2] = -z + d * nz
    ..[3] = w;
}

/// The rotation of the column-major matrix at [o] in [m] (maybe scaled)
/// into [out] at [to].
void _rotationOf(Float32List m, int o, Float64List out, int to) {
  double len(int c) => math.sqrt(
    m[o + c] * m[o + c] +
        m[o + c + 1] * m[o + c + 1] +
        m[o + c + 2] * m[o + c + 2],
  );
  final sx = math.max(len(0), 1e-12);
  final sy = math.max(len(4), 1e-12);
  final sz = math.max(len(8), 1e-12);
  final m00 = m[o] / sx, m10 = m[o + 1] / sx, m20 = m[o + 2] / sx;
  final m01 = m[o + 4] / sy, m11 = m[o + 5] / sy, m21 = m[o + 6] / sy;
  final m02 = m[o + 8] / sz, m12 = m[o + 9] / sz, m22 = m[o + 10] / sz;
  final trace = m00 + m11 + m22;
  double x, y, z, w;
  if (trace > 0) {
    final s = math.sqrt(trace + 1) * 2;
    w = 0.25 * s;
    x = (m21 - m12) / s;
    y = (m02 - m20) / s;
    z = (m10 - m01) / s;
  } else if (m00 > m11 && m00 > m22) {
    final s = math.sqrt(1 + m00 - m11 - m22) * 2;
    w = (m21 - m12) / s;
    x = 0.25 * s;
    y = (m01 + m10) / s;
    z = (m02 + m20) / s;
  } else if (m11 > m22) {
    final s = math.sqrt(1 + m11 - m00 - m22) * 2;
    w = (m02 - m20) / s;
    x = (m01 + m10) / s;
    y = 0.25 * s;
    z = (m12 + m21) / s;
  } else {
    final s = math.sqrt(1 + m22 - m00 - m11) * 2;
    w = (m10 - m01) / s;
    x = (m02 + m20) / s;
    y = (m12 + m21) / s;
    z = 0.25 * s;
  }
  final l = math.sqrt(x * x + y * y + z * z + w * w);
  out
    ..[to] = x / l
    ..[to + 1] = y / l
    ..[to + 2] = z / l
    ..[to + 3] = w / l;
}

/// `a · b` into [out] at [o] (any of them may be the same list).
void _multiply(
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

void _conjugate(Float64List q) {
  q
    ..[0] = -q[0]
    ..[1] = -q[1]
    ..[2] = -q[2];
}

void _normalize(Float64List q) {
  final l = math.sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
  if (l < 1e-12) {
    q
      ..[0] = 0
      ..[1] = 0
      ..[2] = 0
      ..[3] = 1;
    return;
  }
  for (var k = 0; k < 4; k++) {
    q[k] /= l;
  }
}

/// ([x], [y], [z]) turned by [q].
(double, double, double) _rotate(Float64List q, double x, double y, double z) {
  final qx = q[0], qy = q[1], qz = q[2], qw = q[3];
  final tx = 2 * (qy * z - qz * y);
  final ty = 2 * (qz * x - qx * z);
  final tz = 2 * (qx * y - qy * x);
  return (
    x + qw * tx + (qy * tz - qz * ty),
    y + qw * ty + (qz * tx - qx * tz),
    z + qw * tz + (qx * ty - qy * tx),
  );
}
