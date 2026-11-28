/// The swing of a model's spring bones, stepped each fixed step and drawn
/// between steps.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Matrix4, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

import '../../../skeleton/ik_math.dart';
import 'ik_3d_modifiers.dart';
import 'pose_modifier_3d.dart';
import 'spring_bones_3d_component.dart';

/// A model's spring bones ([SpringBones3DComponent]'s), as VRM steps them:
/// each bone's tip carried on by how it moved last step (less [drag]),
/// pulled back toward where the clips point it ([stiffness]) and down
/// ([gravity]), kept at the bone's length and out of the colliders.
///
/// [step] moves them on in the world each fixed step, from the pose the
/// clips (and the IK before it) made; [apply] turns each bone toward its
/// tip, drawn [PoseModifier3DContext.alpha] of the way from the last step
/// to this one — so the swing is the same at any frame rate. Runs after
/// the IK.
final class SpringBones3DModifier extends IKModifier3D {
  /// No springs yet: [configure] finds them.
  SpringBones3DModifier() {
    order = 1 << 20;
  }

  final List<_Spring> _springs = [];
  final List<_Collider> _colliders = [];

  /// Whether the pose is being sampled for [step]: the swing is left out
  /// of what it swings from.
  bool sampling = false;

  /// How many springs it runs.
  int get springCount => _springs.length;

  /// The world moved back by [by]: every bone tip, now and a step ago,
  /// with it — no spring swings from it.
  @override
  void shiftOrigin(Vector3 by) {
    for (final s in _springs) {
      for (final tips in [s.before, s.now]) {
        for (var o = 0; o + 2 < tips.length; o += 3) {
          tips[o] -= by.x;
          tips[o + 1] -= by.y;
          tips[o + 2] -= by.z;
        }
      }
      final (hx, hy, hz) = s.lastHead;
      s.lastHead = (hx - by.x, hy - by.y, hz - by.z);
    }
  }

  @override
  int get rank => 10;

  @override
  bool get isActive => !sampling && super.isActive;

  @override
  bool get isReady => _springs.any((s) => s.known);

  /// Finds [names]' springs (all of [rig]'s when empty) and the rig's
  /// colliders in [model]; the swing starts again.
  void configure(ModelData model, RigFile? rig, List<String> names) {
    _springs.clear();
    _colliders.clear();
    if (rig == null) return;
    final t = SkeletonTopology.of(model);
    for (final s in rig.springs) {
      if (names.isNotEmpty && !names.contains(s.name)) continue;
      final start = t.indexOf(s.start);
      if (start < 0) continue;
      var end = s.end.isEmpty ? -1 : t.indexOf(s.end);
      if (end < 0) {
        // Down the line of only children to its tip.
        end = start;
        while (t.childrenOf(end).length == 1) {
          end = t.childrenOf(end).single;
        }
      }
      final path = t.pathBetween(start, end);
      if (path.length < 2) continue;
      _springs.add(_Spring(s, path));
    }
    for (final c in rig.colliders) {
      final node = t.indexOf(c.bone);
      if (node >= 0) _colliders.add(_Collider(c, node));
    }
  }

  /// Starts every spring again from where the clips put it.
  void reset() {
    for (final s in _springs) {
      s.known = false;
    }
  }

  /// Where spring [spring]'s bone [bone]'s tip is now, in the world, for
  /// tests and debug drawing.
  IKVec tipOf(int spring, int bone) {
    final s = _springs[spring];
    return (s.now[bone * 3], s.now[bone * 3 + 1], s.now[bone * 3 + 2]);
  }

  /// Moves every spring on by [dt] seconds, from [model] — every node's
  /// model-space matrix as the clips (and the IK) pose it this step — on
  /// a model placed at [modelRoot]. A spring whose first bone moved
  /// further than [resetDistance] starts again where the clips put it.
  void step(
    Float32List model,
    Matrix4 modelRoot,
    double dt, {
    double gravityScale = 1,
    double resetDistance = 1,
  }) {
    IKVec world(int node, [IKVec offset = (0, 0, 0)]) {
      final o = node * 16;
      final (x, y, z) = offset;
      return ikToWorld(modelRoot, (
        model[o] * x + model[o + 4] * y + model[o + 8] * z + model[o + 12],
        model[o + 1] * x + model[o + 5] * y + model[o + 9] * z + model[o + 13],
        model[o + 2] * x + model[o + 6] * y + model[o + 10] * z + model[o + 14],
      ));
    }

    // The colliders where they are now, in the world.
    final scale = IKVecs.length(
      IKVecs.sub(
        ikToWorld(modelRoot, (1, 0, 0)),
        ikToWorld(modelRoot, (0, 0, 0)),
      ),
    );
    for (final c in _colliders) {
      c.at = world(c.node, c.collider.offset);
      final tail = c.collider.tail;
      c.to = tail == null ? null : world(c.node, tail);
      c.radius = c.collider.radius * scale;
    }
    // The world's down: the engine's +Y.
    const down = (0.0, 1.0, 0.0);
    final q = Float64List(4), parent = Float64List(4);
    for (final s in _springs) {
      final k = s.path.length - 1;
      final head0 = world(s.path.first);
      if (s.known &&
          IKVecs.length(IKVecs.sub(head0, s.lastHead)) > resetDistance) {
        s.known = false;
      }
      s.lastHead = head0;
      if (!s.known) {
        for (var j = 0; j < k; j++) {
          final p = world(s.path[j + 1]);
          s.before[j * 3] = s.now[j * 3] = p.$1;
          s.before[j * 3 + 1] = s.now[j * 3 + 1] = p.$2;
          s.before[j * 3 + 2] = s.now[j * 3 + 2] = p.$3;
        }
        s.known = true;
        continue;
      }
      final spring = s.spring;
      var head = head0;
      // How the bone above has turned from where the clips have it.
      parent
        ..[0] = 0
        ..[1] = 0
        ..[2] = 0
        ..[3] = 1;
      for (var j = 0; j < k; j++) {
        final a = world(s.path[j]), b = world(s.path[j + 1]);
        final bone = IKVecs.sub(b, a);
        final length = IKVecs.length(bone);
        final animated = IKVecs.normalized(bone) ?? down;
        final rest = IKQuat.rotate(parent, 0, animated);
        final now = (s.now[j * 3], s.now[j * 3 + 1], s.now[j * 3 + 2]);
        final was = (s.before[j * 3], s.before[j * 3 + 1], s.before[j * 3 + 2]);
        var next = IKVecs.add(
          IKVecs.add(now, IKVecs.scale(IKVecs.sub(now, was), 1 - spring.drag)),
          IKVecs.add(
            IKVecs.scale(rest, spring.stiffness * dt),
            IKVecs.scale(down, spring.gravity * gravityScale * dt),
          ),
        );
        next = _atLength(head, next, length, rest);
        for (final c in _colliders) {
          next = _outOf(
            head,
            next,
            length,
            c.closestTo(next),
            c.radius + spring.radius * scale,
            rest,
          );
        }
        s.before[j * 3] = now.$1;
        s.before[j * 3 + 1] = now.$2;
        s.before[j * 3 + 2] = now.$3;
        s.now[j * 3] = next.$1;
        s.now[j * 3 + 1] = next.$2;
        s.now[j * 3 + 2] = next.$3;
        // This bone's turn from the clips', for the one below.
        final swung = IKVecs.normalized(IKVecs.sub(next, head)) ?? animated;
        if (IKQuat.between(animated, swung, q, 0)) {
          for (var i = 0; i < 4; i++) {
            parent[i] = q[i];
          }
        }
        head = next;
      }
    }
  }

  /// [tip] put [length] from [head], toward it ([fallback] when on it).
  static IKVec _atLength(IKVec head, IKVec tip, double length, IKVec fallback) {
    final dir = IKVecs.normalized(IKVecs.sub(tip, head)) ?? fallback;
    return IKVecs.add(head, IKVecs.scale(dir, length));
  }

  /// [tip], [length] from [head], kept [keep] from [centre]: where it is
  /// when outside; else the nearest point a bone from [head] can reach on
  /// the ball's skin — where the bone's sphere of reach meets it — so
  /// putting the length back does not put the tip back in.
  static IKVec _outOf(
    IKVec head,
    IKVec tip,
    double length,
    IKVec centre,
    double keep,
    IKVec fallback,
  ) {
    final away = IKVecs.sub(tip, centre);
    if (IKVecs.length(away) >= keep) return tip;
    final toCentre = IKVecs.sub(centre, head);
    final d = IKVecs.length(toCentre);
    if (d < 1e-9 || d > length + keep || d < (length - keep).abs()) {
      // The two spheres don't meet: out along the way it came in.
      final dir = IKVecs.normalized(away) ?? fallback;
      return _atLength(
        head,
        IKVecs.add(centre, IKVecs.scale(dir, keep)),
        length,
        fallback,
      );
    }
    // The circle where they meet: its centre [a] along [u] from the head,
    // its radius [r].
    final u = IKVecs.scale(toCentre, 1 / d);
    final a = (length * length - keep * keep + d * d) / (2 * d);
    final r = math.sqrt(math.max(0, length * length - a * a));
    final w = IKVecs.sub(tip, head);
    var side = IKVecs.sub(w, IKVecs.scale(u, IKVecs.dot(w, u)));
    if (IKVecs.length(side) < 1e-9) {
      side = IKVecs.cross(u, (u.$2.abs() < 0.9 ? (0, 1, 0) : (1, 0, 0)));
    }
    final s = IKVecs.normalized(side)!;
    return IKVecs.add(head, IKVecs.add(IKVecs.scale(u, a), IKVecs.scale(s, r)));
  }

  @override
  void apply(PoseModifier3DContext c) {
    final toModel = c.modelRootInverse;
    final q = Float64List(4);
    for (final s in _springs) {
      if (!s.known) continue;
      for (var j = 0; j < s.path.length - 1; j++) {
        final tip = ikFromWorld(toModel, (
          s.before[j * 3] + (s.now[j * 3] - s.before[j * 3]) * c.alpha,
          s.before[j * 3 + 1] +
              (s.now[j * 3 + 1] - s.before[j * 3 + 1]) * c.alpha,
          s.before[j * 3 + 2] +
              (s.now[j * 3 + 2] - s.before[j * 3 + 2]) * c.alpha,
        ));
        final at = ikPositionOf(c, s.path[j]);
        final from = IKVecs.sub(ikPositionOf(c, s.path[j + 1]), at);
        final to = IKVecs.sub(tip, at);
        if (IKQuat.between(from, to, q, 0)) {
          ikTurnGlobal(c, s.path[j], q, weight);
        }
      }
    }
  }
}

/// One spring's bones and swing.
final class _Spring {
  _Spring(this.spring, this.path)
    : before = Float64List((path.length - 1) * 3),
      now = Float64List((path.length - 1) * 3);

  final RigSpring spring;

  /// Its nodes, first to tip: each but the tip swings.
  final List<int> path;

  /// Each bone's tip in the world at the last step and now.
  final Float64List before, now;

  /// Where its first bone was at the last step.
  IKVec lastHead = (0, 0, 0);

  /// Whether it has been placed.
  bool known = false;
}

/// A rig collider and where it is this step.
final class _Collider {
  _Collider(this.collider, this.node);

  final RigCollider collider;
  final int node;
  IKVec at = (0, 0, 0);
  IKVec? to;
  double radius = 0;

  /// The point of its centre (a ball's, or along a capsule) nearest [p].
  IKVec closestTo(IKVec p) {
    final end = to;
    if (end == null) return at;
    final axis = IKVecs.sub(end, at);
    final l2 = IKVecs.dot(axis, axis);
    if (l2 < 1e-12) return at;
    final t = (IKVecs.dot(IKVecs.sub(p, at), axis) / l2).clamp(0.0, 1.0);
    return IKVecs.add(at, IKVecs.scale(axis, t));
  }
}
