/// Root motion: how far a skeleton's root bone travels in its clips, and
/// that travel taken out of the pose drawn.
library;

import 'dart:typed_data';

import 'package:just_dart/just_dart.dart'
    show Matrix4, Matrix4Transforms, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show AnimatorRootMotionMode;
import 'package:just_graphics_engine/assets.dart';
import 'package:meta/meta.dart';

/// A model's root bone, as root motion reads it: the node, and the space
/// its translation is in — its parent's, at rest — against the model's.
final class RootBone {
  RootBone._(this.node, this.parentToModel, this.rest)
    : modelToParent = Matrix4.inverted(parentToModel);

  /// The node; -1 when the model has no such bone.
  final int node;

  /// The bone's parent's space to the model's, at rest.
  final Matrix4 parentToModel;

  /// The model's space to the bone's parent's.
  final Matrix4 modelToParent;

  /// The bone's translation at rest, in its parent's space.
  final Vector3 rest;

  static final Expando<Map<String, RootBone>> _byModel = Expando('rootBone');

  /// The bone called [bone] in [data] — with no name, the skeleton's root:
  /// the first skin's `skeleton`, else its first joint no joint is parent
  /// of. Worked out once per model and name.
  static RootBone of(ModelData data, String bone) {
    final cache = _byModel[data] ??= {};
    return cache[bone] ??= _find(data, bone);
  }

  static RootBone _find(ModelData data, String bone) {
    final parents = List<int>.filled(data.nodes.length, -1);
    for (var i = 0; i < data.nodes.length; i++) {
      for (final c in data.nodes[i].children) {
        if (c >= 0 && c < parents.length) parents[c] = i;
      }
    }
    var node = -1;
    if (bone.isNotEmpty) {
      node = data.nodes.indexWhere((n) => n.name == bone);
    } else if (data.skins.isNotEmpty) {
      final skin = data.skins.first;
      final joints = skin.joints.toSet();
      node =
          skin.skeleton ??
          skin.joints.firstWhere(
            (j) => !joints.contains(parents[j]),
            orElse: () => skin.joints.isEmpty ? -1 : skin.joints.first,
          );
      // The skeleton node may be above the joints: the first joint under
      // it is what moves.
      if (node >= 0 && !joints.contains(node)) {
        node = skin.joints.firstWhere(
          (j) => !joints.contains(parents[j]),
          orElse: () => node,
        );
      }
    }
    final parentToModel = Matrix4.identity();
    for (var p = node < 0 ? -1 : parents[node]; p >= 0; p = parents[p]) {
      parentToModel.setFrom(data.nodes[p].local.multiplied(parentToModel));
    }
    final t = node < 0 ? null : data.nodes[node].translation;
    return RootBone._(
      node,
      parentToModel,
      t == null ? Vector3.zero() : Vector3.copy(t),
    );
  }

  /// Takes the root's travel out of [pose]: back over where it rests,
  /// along the ground only in [AnimatorRootMotionMode.horizontal] (its rise
  /// and fall kept), every way in [AnimatorRootMotionMode.full].
  void strip(Pose pose, AnimatorRootMotionMode mode) {
    if (node < 0 || node >= pose.nodeCount) return;
    final t = pose.translations;
    final model = Vector3.zero(), restModel = Vector3.zero();
    parentToModel
      ..transformPointInto(
        Vector3(t[node * 3], t[node * 3 + 1], t[node * 3 + 2]),
        model,
      )
      ..transformPointInto(rest, restModel);
    model
      ..x = restModel.x
      ..z = restModel.z;
    if (mode == AnimatorRootMotionMode.full) model.y = restModel.y;
    final back = Vector3.zero();
    modelToParent.transformPointInto(model, back);
    t[node * 3] = back.x;
    t[node * 3 + 1] = back.y;
    t[node * 3 + 2] = back.z;
  }

  /// [travel] — in the bone's parent's space — in the model's, along the
  /// ground only in [AnimatorRootMotionMode.horizontal].
  Vector3 toModel(Vector3 travel, AnimatorRootMotionMode mode) {
    final out = Vector3.zero();
    parentToModel.transformDirectionInto(travel, out);
    if (mode == AnimatorRootMotionMode.horizontal) out.y = 0;
    return out;
  }
}

/// [node]'s translation in [clip] at [time] seconds (held at the ends)
/// into [out]; false, writing nothing, when the clip does not move it.
@internal
bool rootAt(AnimationData clip, int node, double time, Vector3 out) {
  for (final channel in clip.channels) {
    if (channel.node != node || channel.path != AnimationPath.translation) {
      continue;
    }
    final s = clip.samplers[channel.sampler];
    final input = s.input, output = s.output;
    final keys = input.length;
    if (keys == 0) return false;
    final cubic = s.interpolation == AnimationInterpolation.cubicSpline;
    int valueAt(int k) => cubic ? (k * 3 + 1) * 3 : k * 3;
    void put(int at) =>
        out.setValues(output[at], output[at + 1], output[at + 2]);
    if (keys == 1 || time <= input[0]) {
      put(valueAt(0));
      return true;
    }
    if (time >= input[keys - 1]) {
      put(valueAt(keys - 1));
      return true;
    }
    final k = _keyBefore(input, time);
    final t0 = input[k], t1 = input[k + 1];
    final span = t1 - t0;
    final u = span > 0 ? (time - t0) / span : 0.0;
    switch (s.interpolation) {
      case AnimationInterpolation.step:
        put(valueAt(k));
      case AnimationInterpolation.linear:
        final a = valueAt(k), b = valueAt(k + 1);
        out.setValues(
          output[a] + (output[b] - output[a]) * u,
          output[a + 1] + (output[b + 1] - output[a + 1]) * u,
          output[a + 2] + (output[b + 2] - output[a + 2]) * u,
        );
      case AnimationInterpolation.cubicSpline:
        final u2 = u * u, u3 = u2 * u;
        final h00 = 2 * u3 - 3 * u2 + 1, h10 = u3 - 2 * u2 + u;
        final h01 = -2 * u3 + 3 * u2, h11 = u3 - u2;
        final v0 = valueAt(k), v1 = valueAt(k + 1);
        final b0 = v0 + 3, a1 = (k + 1) * 9;
        double c(int i) =>
            h00 * output[v0 + i] +
            h10 * span * output[b0 + i] +
            h01 * output[v1 + i] +
            h11 * span * output[a1 + i];
        out.setValues(c(0), c(1), c(2));
    }
    return true;
  }
  return false;
}

int _keyBefore(Float32List input, double time) {
  var lo = 0, hi = input.length - 2;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (input[mid] <= time) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

/// How far [node] travels in [clip] going from [from] to [to] seconds —
/// passing its end [laps] times, the way it plays ([backwards] from its
/// end to its start) — added to [out] times [weight].
@internal
void addTravel(
  AnimationData clip,
  int node,
  double from,
  double to,
  int laps,
  Vector3 out, {
  bool backwards = false,
  double weight = 1,
}) {
  final a = Vector3.zero();
  if (weight == 0 || !rootAt(clip, node, from, a)) return;
  final b = Vector3.zero(), c = Vector3.zero();
  rootAt(clip, node, to, b);
  if (laps <= 0) {
    out.addScaled(b..sub(a), weight);
    return;
  }
  // Each lap: to the end (its start, backwards), then on from the other.
  final end = clip.duration;
  final first = backwards ? 0.0 : end, other = backwards ? end : 0.0;
  rootAt(clip, node, first, c);
  final lap = Vector3.copy(c);
  out.addScaled(c..sub(a), weight); // from → the lap's end
  rootAt(clip, node, other, c);
  lap.sub(c); // one whole pass
  out
    ..addScaled(lap, weight * (laps - 1))
    ..addScaled(b..sub(c), weight); // the other end → to
}

/// How fast [node] travels over [clip], on average, in the model's space
/// along the ground: its root speed (m/s), for laying out a blend's
/// thresholds by how fast each clip moves. 0 when it does not travel.
double rootSpeedOf(ModelData data, AnimationData clip, {String bone = ''}) {
  final root = RootBone.of(data, bone);
  if (root.node < 0 || clip.duration <= 0) return 0;
  final travel = Vector3.zero();
  addTravel(clip, root.node, 0, clip.duration, 0, travel);
  final model = root.toModel(travel, AnimatorRootMotionMode.horizontal);
  return model.length / clip.duration;
}
