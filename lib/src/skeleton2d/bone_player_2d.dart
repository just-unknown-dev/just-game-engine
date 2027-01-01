/// What an animator plays on a 2-D skeleton: its base layer — a clip or a
/// blend, crossfading from what was before — and layers over it.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../animation/animator_runtime.dart';
import 'skeleton_2d_data.dart';

/// Plays an animator's output on a 2-D skeleton ([apply] each step, from
/// the animator), and writes it into a pose ([step], from the skeleton's
/// system): the base layer's clip — or blend, its clips kept in step by a
/// shared phase — crossfading from the pose it left; then each layer over
/// it, through its mask, replacing or adding, coming and going over its
/// transitions. Clips' events the base layer's heaviest clip passes are
/// kept in [events].
final class BonePlayer2D {
  /// A player for [data]'s skeleton.
  BonePlayer2D(this.data)
    : _from = Pose2D(data),
      _scratch = Pose2D(data),
      _setup = Pose2D(data);

  /// The skeleton played.
  final Skeleton2DData data;

  final _Playing _base = _Playing();
  final List<_Layer> _layers = [];
  final Pose2D _from, _scratch, _setup;
  double _fade = 1, _fadeSeconds = 0;
  bool _snapshot = false;

  /// The events the last [step] passed, by name.
  final List<String> events = [];

  /// Whether nothing has played yet.
  bool get isFresh => !_base.started;

  /// Takes [output]: states entered, blends' weights, speeds, layers.
  /// [maskOf] gives a layer's mask, by bone (null for every bone).
  void apply(
    AnimatorOutput output,
    Float32List? Function(AnimatorMask mask) maskOf,
  ) {
    final base = output.base;
    if (base.state != null && !base.isEmpty) {
      if (base.entered || !_base.started) {
        _snapshot = _base.started;
        _fadeSeconds = _base.started ? base.fadeSeconds : 0;
        _fade = _fadeSeconds > 0 ? 0 : 1;
        _base.start(data, base);
      } else {
        _base.follow(base);
      }
    }
    final upper = output.layers.length - 1;
    while (_layers.length > upper) {
      _layers.removeLast();
    }
    for (var i = 1; i < output.layers.length; i++) {
      final out = output.layers[i];
      if (_layers.length < i) {
        _layers.add(_Layer(out.name));
      } else if (_layers[i - 1].name != out.name) {
        _layers[i - 1] = _Layer(out.name);
      }
      final layer = _layers[i - 1]
        ..weight = out.weight
        ..additive = out.blending == AnimatorLayerBlending.additive
        ..mask = maskOf(out.mask);
      if (!out.entered) {
        if (!out.isEmpty) layer.playing.follow(out);
        continue;
      }
      if (out.isEmpty) {
        layer
          ..target = 0
          ..seconds = out.fadeSeconds;
        continue;
      }
      final fresh = layer.presence <= 0;
      layer.playing.start(data, out);
      layer
        ..target = 1
        ..seconds = out.fadeSeconds;
      if (fresh && out.fadeSeconds <= 0) layer.presence = 1;
    }
  }

  /// Moves on by [dt] seconds and writes the pose into [pose].
  void step(double dt, Pose2D pose) {
    events.clear();
    if (_snapshot) {
      // What it showed when the state changed: what it fades from.
      _from.setFrom(pose);
      _snapshot = false;
    }
    _base.advance(dt, events);
    pose.setSetup();
    _base.sampleInto(pose, _scratch);
    if (_fade < 1) {
      _fade = math.min(1, _fade + (_fadeSeconds > 0 ? dt / _fadeSeconds : 1));
      _scratch.setFrom(_from);
      _scratch.blendTo(pose, _fade);
      pose.setFrom(_scratch);
    }
    for (final layer in _layers) {
      layer.advancePresence(dt);
      layer.playing.advance(dt, null);
      final w = layer.weight * layer.presence;
      if (w <= 0 || !layer.playing.started) continue;
      final over = layer.pose ??= Pose2D(data);
      over.setSetup();
      layer.playing.sampleInto(over, _scratch);
      final mask = layer.mask;
      if (layer.additive) {
        pose.addFrom(over, _setup, w, mask);
      } else {
        pose.blendTo(over, w, mask);
      }
    }
  }
}

/// A layer's clip (or blend) and its clock.
final class _Playing {
  final List<(Clip2DData?, double, double)> leaves = [];
  double time = 0, phase = 0, speed = 1;
  bool loop = true, started = false;

  void start(Skeleton2DData data, AnimatorLayerOutput out) {
    leaves
      ..clear()
      ..addAll([
        for (final l in out.leaves) (data.clipNamed(l.clip), l.weight, l.speed),
      ]);
    speed = out.speed;
    loop = out.loop;
    final length = _cycle();
    time = out.startAt * length;
    phase = length > 0 ? out.startAt : 0;
    started = true;
  }

  void follow(AnimatorLayerOutput out) {
    if (out.isBlend && out.leaves.length == leaves.length) {
      for (var i = 0; i < leaves.length; i++) {
        final (clip, _, s) = leaves[i];
        leaves[i] = (clip, out.leaves[i].weight, s);
      }
    }
    if (out.speedChanged) speed = out.speed;
  }

  /// One pass of the blend, its clips kept in step: their lengths, by
  /// weight, each played at its speed.
  double _cycle() {
    var sum = 0.0, weight = 0.0;
    for (final (clip, w, s) in leaves) {
      if (clip == null || w <= 0) continue;
      sum += w * clip.duration / (s.abs() < 1e-6 ? 1 : s.abs());
      weight += w;
    }
    return weight > 0 ? sum / weight : 0;
  }

  void advance(double dt, List<String>? events) {
    if (!started) return;
    final length = _cycle();
    if (length <= 0) return;
    final before = phase;
    phase += dt * speed / length;
    if (loop) {
      phase = phase - phase.floorToDouble();
    } else {
      phase = phase.clamp(0.0, 1.0);
    }
    time = phase * length;
    if (events == null) return;
    // The heaviest clip's events, between where it was and where it is.
    (Clip2DData?, double, double)? heaviest;
    for (final l in leaves) {
      if (l.$1 != null && (heaviest == null || l.$2 > heaviest.$2)) {
        heaviest = l;
      }
    }
    final clip = heaviest?.$1;
    if (clip == null) return;
    final from = before * clip.duration, to = phase * clip.duration;
    for (final (t, name) in clip.clip.events) {
      final passed = to >= from
          ? t > from && t <= to
          : t > from || t <= to; // wrapped round the loop
      if (passed && dt > 0) events.add(name);
    }
  }

  /// The leaves at the shared phase, weighted, into [pose] (at the setup
  /// pose); [scratch] for the second and later.
  void sampleInto(Pose2D pose, Pose2D scratch) {
    var weight = 0.0;
    var first = true;
    for (final (clip, w, _) in leaves) {
      if (clip == null || w <= 0) continue;
      final t = phase * clip.duration;
      if (first) {
        pose.sample(clip, t);
        weight = w;
        first = false;
        continue;
      }
      scratch
        ..setSetup()
        ..sample(clip, t);
      weight += w;
      pose.blendTo(scratch, w / weight);
    }
  }
}

final class _Layer {
  _Layer(this.name);

  final String name;
  final _Playing playing = _Playing();
  double weight = 1, presence = 0, target = 0, seconds = 0;
  bool additive = false;
  Float32List? mask;
  Pose2D? pose;

  void advancePresence(double dt) {
    if (presence == target) return;
    final rate = seconds > 0 ? dt / seconds : 1.0;
    presence = presence < target
        ? math.min(target, presence + rate)
        : math.max(target, presence - rate);
  }
}

/// [mask] (an animator layer's) as a weight per bone of [data]'s skeleton:
/// its bone mask [file] when it names one (nothing yet while it is read),
/// else its bones (and what hangs below them, when recursive); null for
/// every bone.
///
/// A file's rule names a bone, or a group — one of the skeleton's
/// (`groups`) — taking its weight, with what hangs below when recursive,
/// eased in over [BoneMaskEntry.blendDepth] bones; later rules win.
Float32List? boneMask2D(
  Skeleton2DData data,
  AnimatorMask mask,
  BoneMaskFile? file,
) {
  final n = data.boneCount;
  if (mask.asset.isNotEmpty) {
    if (file == null) return Float32List(n);
    final out = Float32List(n)..fillRange(0, n, file.defaultWeight);
    final depth = Int32List(n);
    for (var b = 0; b < n; b++) {
      final p = data.parents[b];
      depth[b] = p < 0 ? 0 : depth[p] + 1;
    }
    for (final e in file.entries) {
      final roots = <int>[
        if (e.bone.isNotEmpty) data.boneIndex(e.bone),
        if (e.group.isNotEmpty)
          for (final name in data.file.groups[e.group] ?? const <String>[])
            data.boneIndex(name),
      ];
      for (final root in roots) {
        if (root < 0) continue;
        for (final b in e.recursive ? data.subtreeOf(root) : [root]) {
          final below = depth[b] - depth[root];
          out[b] = e.blendDepth > 0
              ? e.weight * math.min(1, (below + 1) / (e.blendDepth + 1))
              : e.weight;
        }
      }
    }
    return out;
  }
  if (mask.bones.isEmpty) return null;
  final out = Float32List(n);
  for (final name in mask.bones) {
    final b = data.boneIndex(name);
    if (b < 0) continue;
    for (final i in mask.recursive ? data.subtreeOf(b) : [b]) {
      out[i] = 1;
    }
  }
  return out;
}
