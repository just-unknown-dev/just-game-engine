/// The pose modifiers the IK components make: each takes what it needs at
/// the fixed step (a goal's place, a weight, the ground) and solves on the
/// pose whenever it is sampled.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Matrix4, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

import '../../../skeleton/ik_math.dart';
import 'pose_modifier_3d.dart';
import 'rig_binding.dart';

/// A pose modifier fed at the fixed step by the IK system.
abstract class IKModifier3D implements PoseModifier3D {
  /// How much shows, 0–1, as of the last step.
  double weight = 1;

  /// Lower runs first.
  int order = 0;

  /// Its kind's place among modifiers of the same [order]: looks first,
  /// then feet, then limbs, then chains.
  int get rank;

  @override
  bool get isActive => weight > 1e-4 && isReady;

  /// Whether it has what it needs (bones found, a goal).
  bool get isReady;

  /// The world moved back by [by] (its floating origin shifted): the
  /// world points it keeps between steps move with it. Nothing by default.
  void shiftOrigin(Vector3 by) {}
}

/// A world point at the previous fixed step and now, for drawing between.
final class IKPoint3D {
  /// Where it was.
  final Vector3 previous = Vector3.zero();

  /// Where it is.
  final Vector3 current = Vector3.zero();

  /// Whether it has been set.
  bool known = false;

  /// Takes [at] as now; the first time, as before too.
  void take(Vector3 at) {
    if (known) {
      previous.setFrom(current);
    } else {
      previous.setFrom(at);
    }
    current.setFrom(at);
    known = true;
  }

  /// Moved by −[by], both ends.
  void shift(Vector3 by) {
    previous.sub(by);
    current.sub(by);
  }

  /// [alpha] of the way from [previous] to [current].
  IKVec at(double alpha) => (
    previous.x + (current.x - previous.x) * alpha,
    previous.y + (current.y - previous.y) * alpha,
    previous.z + (current.z - previous.z) * alpha,
  );
}

/// A model's bone named by a humanoid bone (through [rig]) or a node name;
/// -1 when it has none.
int ikNodeOf(ModelData model, RigFile? rig, String name) {
  if (name.isEmpty) return -1;
  final humanoid = HumanoidBone.fromKey(name);
  if (humanoid != null && rig != null) {
    final n = RigBinding.of(model, rig).nodeOf(humanoid);
    if (n >= 0) return n;
  }
  return SkeletonTopology.of(model).indexOf(name);
}

// ---- Model space helpers on the context.

/// Node [n]'s place in the pose, in the model's space.
IKVec ikPositionOf(PoseModifier3DContext c, int n) {
  final m = c.modelSpace;
  return (m[n * 16 + 12], m[n * 16 + 13], m[n * 16 + 14]);
}

/// Node [n]'s turn in the pose, in the model's space, into [out] at [o].
void ikRotationOf(PoseModifier3DContext c, int n, Float64List out, int o) {
  final m = c.modelSpace;
  ikRotationOfMatrix(m, n * 16, out, o);
}

/// The rotation of the column-major matrix at [mo] in [m] (maybe scaled)
/// into [out] at [o].
void ikRotationOfMatrix(List<double> m, int mo, Float64List out, int o) {
  double len(int c) => math.sqrt(
    m[mo + c] * m[mo + c] +
        m[mo + c + 1] * m[mo + c + 1] +
        m[mo + c + 2] * m[mo + c + 2],
  );
  final sx = math.max(len(0), 1e-12);
  final sy = math.max(len(4), 1e-12);
  final sz = math.max(len(8), 1e-12);
  final m00 = m[mo] / sx, m10 = m[mo + 1] / sx, m20 = m[mo + 2] / sx;
  final m01 = m[mo + 4] / sy, m11 = m[mo + 5] / sy, m21 = m[mo + 6] / sy;
  final m02 = m[mo + 8] / sz, m12 = m[mo + 9] / sz, m22 = m[mo + 10] / sz;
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
  out
    ..[o] = x
    ..[o + 1] = y
    ..[o + 2] = z
    ..[o + 3] = w;
  IKQuat.normalize(out, o);
}

/// Puts [turn] (at 0) after node [n]'s own turn — `local · turn`, [weight]
/// of it — and works its subtree out again.
void ikTurnLocal(
  PoseModifier3DContext c,
  int n,
  Float64List turn,
  double weight,
) {
  final t = Float64List.fromList(turn);
  IKQuat.scale(t, 0, weight);
  final r = c.pose.rotations;
  final local = Float64List.fromList([
    r[n * 4],
    r[n * 4 + 1],
    r[n * 4 + 2],
    r[n * 4 + 3],
  ]);
  IKQuat.multiply(local, 0, t, 0, local, 0);
  IKQuat.normalize(local, 0);
  for (var k = 0; k < 4; k++) {
    r[n * 4 + k] = local[k];
  }
  c.changed(n);
}

/// Turns node [n] by [turn] (at 0) in the model's space — [weight] of it —
/// what hangs below turning with it.
void ikTurnGlobal(
  PoseModifier3DContext c,
  int n,
  Float64List turn,
  double weight,
) {
  // local' = inverse(global) · turn · global applied after local:
  // global' = turn · global ⇒ local' = local · (global⁻¹ · turn · global).
  final g = Float64List(4);
  ikRotationOf(c, n, g, 0);
  final t = Float64List.fromList(turn);
  IKQuat.scale(t, 0, weight);
  final inLocal = Float64List(4);
  IKQuat.multiplyInverse(g, 0, t, 0, inLocal, 0);
  IKQuat.multiply(inLocal, 0, g, 0, inLocal, 0);
  ikTurnLocal(c, n, inLocal, 1);
}

/// [p] (engine world) in the model's space, through [modelRoot] (world
/// from model).
IKVec ikToModel(Matrix4 modelRoot, IKVec p) {
  final inverse = Matrix4.copy(modelRoot)..invert();
  final s = inverse.storage;
  final (x, y, z) = p;
  return (
    s[0] * x + s[4] * y + s[8] * z + s[12],
    s[1] * x + s[5] * y + s[9] * z + s[13],
    s[2] * x + s[6] * y + s[10] * z + s[14],
  );
}

/// [p] (model space) in the engine's world, through [modelRoot].
IKVec ikToWorld(Matrix4 modelRoot, IKVec p) {
  final s = modelRoot.storage;
  final (x, y, z) = p;
  return (
    s[0] * x + s[4] * y + s[8] * z + s[12],
    s[1] * x + s[5] * y + s[9] * z + s[13],
    s[2] * x + s[6] * y + s[10] * z + s[14],
  );
}

/// A direction [d] (engine world) in the model's space.
IKVec ikDirectionToModel(Matrix4 modelRoot, IKVec d) {
  final a = ikToModel(modelRoot, (0, 0, 0));
  final b = ikToModel(modelRoot, d);
  return IKVecs.sub(b, a);
}

/// [p] (engine world) through [worldToModel] (the model root inverted).
IKVec ikFromWorld(Matrix4 worldToModel, IKVec p) {
  final s = worldToModel.storage;
  final (x, y, z) = p;
  return (
    s[0] * x + s[4] * y + s[8] * z + s[12],
    s[1] * x + s[5] * y + s[9] * z + s[13],
    s[2] * x + s[6] * y + s[10] * z + s[14],
  );
}

/// A direction [d] (engine world) through [worldToModel], unmoved.
IKVec ikDirectionFromWorld(Matrix4 worldToModel, IKVec d) {
  final s = worldToModel.storage;
  final (x, y, z) = d;
  return (
    s[0] * x + s[4] * y + s[8] * z,
    s[1] * x + s[5] * y + s[9] * z,
    s[2] * x + s[6] * y + s[10] * z,
  );
}

// ---- Two bones.

/// A two-bone limb reaching a goal ([TwoBoneIK3DComponent]).
final class TwoBoneIK3DModifier extends IKModifier3D {
  /// The tip node, its middle and root; -1 when not found.
  int tip = -1, middle = -1, root = -1;

  /// Where it reaches, and its pole, in the world.
  final IKPoint3D goal = IKPoint3D(), pole = IKPoint3D();

  @override
  void shiftOrigin(Vector3 by) {
    goal.shift(by);
    pole.shift(by);
  }

  /// Whether there is a pole.
  bool hasPole = false;

  /// The goal's turn in the world (x, y, z, w), for [rotationWeight].
  final Float64List goalRotation = Float64List.fromList([0, 0, 0, 1]);

  /// How much the tip turns as the goal does: toward the frame a model
  /// hung on the goal is drawn with ([TwoBoneIK3DComponent.rotationWeight]).
  double rotationWeight = 0;

  @override
  int get rank => 2;

  @override
  bool get isReady => tip >= 0 && middle >= 0 && root >= 0 && goal.known;

  @override
  void apply(PoseModifier3DContext c) {
    final a = ikPositionOf(c, root), b = ikPositionOf(c, middle);
    final tipAt = ikPositionOf(c, tip);
    final target = ikFromWorld(c.modelRootInverse, goal.at(c.alpha));
    final poleAt = hasPole && pole.known
        ? ikFromWorld(c.modelRootInverse, pole.at(c.alpha))
        : null;
    final ag = Float64List(4), bg = Float64List(4);
    ikRotationOf(c, root, ag, 0);
    ikRotationOf(c, middle, bg, 0);
    final aTurn = Float64List(4), bTurn = Float64List(4);
    solveTwoBone(
      a: a,
      b: b,
      c: tipAt,
      target: target,
      aGlobal: ag,
      bGlobal: bg,
      aTurn: aTurn,
      bTurn: bTurn,
      pole: poleAt,
    );
    ikTurnLocal(c, root, aTurn, weight);
    ikTurnLocal(c, middle, bTurn, weight);
    if (rotationWeight > 0) {
      // The tip's frame as a model hung on the goal is drawn: the goal's
      // turn, then the glTF-to-engine turn (a half turn about x) — in the
      // model, rootTurn⁻¹ · goal · gltfToEngine. A socket's turn is a
      // node's frame with that turn undone after it, so the tip takes the
      // node's frame.
      final want = Float64List(4);
      final rootTurn = Float64List(4);
      ikRotationOfMatrix(c.modelRoot.storage, 0, rootTurn, 0);
      IKQuat.multiplyInverse(rootTurn, 0, goalRotation, 0, want, 0);
      // gltfToEngine, diag(1, −1, −1), as a quaternion.
      final gltfToEngine = Float64List.fromList([1, 0, 0, 0]);
      IKQuat.multiply(want, 0, gltfToEngine, 0, want, 0);
      final now = Float64List(4);
      ikRotationOf(c, tip, now, 0);
      final delta = Float64List(4);
      // delta · now = want ⇒ delta = want · now⁻¹
      final inv = Float64List.fromList([-now[0], -now[1], -now[2], now[3]]);
      IKQuat.multiply(want, 0, inv, 0, delta, 0);
      ikTurnGlobal(c, tip, delta, weight * rotationWeight);
    }
  }
}

// ---- Chains.

/// A chain following a goal ([ChainIK3DComponent]).
final class ChainIK3DModifier extends IKModifier3D {
  /// The chain's nodes, root first; empty when not found.
  List<int> chain = const [];

  /// Where its tip reaches, in the world.
  final IKPoint3D goal = IKPoint3D();

  @override
  void shiftOrigin(Vector3 by) => goal.shift(by);

  /// FABRIK when true, else CCD.
  bool fabrik = true;

  /// Passes at most.
  int iterations = 10;

  @override
  int get rank => 3;

  @override
  bool get isReady => chain.length >= 2 && goal.known;

  @override
  void apply(PoseModifier3DContext c) {
    final target = ikFromWorld(c.modelRootInverse, goal.at(c.alpha));
    final n = chain.length;
    final points = Float64List(n * 3);
    for (var i = 0; i < n; i++) {
      final p = ikPositionOf(c, chain[i]);
      points
        ..[i * 3] = p.$1
        ..[i * 3 + 1] = p.$2
        ..[i * 3 + 2] = p.$3;
    }
    if (fabrik) {
      final lengths = Float64List(n - 1);
      for (var i = 0; i < n - 1; i++) {
        lengths[i] = IKVecs.length(
          IKVecs.sub(ikPositionOf(c, chain[i + 1]), ikPositionOf(c, chain[i])),
        );
      }
      solveFabrik(points, 3, n, lengths, [
        target.$1,
        target.$2,
        target.$3,
      ], iterations: iterations);
      // Each joint turned to point at where its child now is, root first.
      final q = Float64List(4);
      for (var i = 0; i < n - 1; i++) {
        final from = IKVecs.sub(
          ikPositionOf(c, chain[i + 1]),
          ikPositionOf(c, chain[i]),
        );
        final to = (
          points[(i + 1) * 3] - points[i * 3],
          points[(i + 1) * 3 + 1] - points[i * 3 + 1],
          points[(i + 1) * 3 + 2] - points[i * 3 + 2],
        );
        if (IKQuat.between(from, to, q, 0)) {
          ikTurnGlobal(c, chain[i], q, weight);
        }
      }
      return;
    }
    // CCD: tip's parent back to the root, each pass on the pose itself.
    final turns = Float64List(n * 4);
    for (var it = 0; it < iterations; it++) {
      for (var i = 0; i < n; i++) {
        final p = ikPositionOf(c, chain[i]);
        points
          ..[i * 3] = p.$1
          ..[i * 3 + 1] = p.$2
          ..[i * 3 + 2] = p.$3;
      }
      final left = ccdPass3D(points, n, target, turns, weight: weight);
      // The pass turned each joint on positions, the tip's parent first;
      // turn the pose the same, in the same order.
      for (var i = n - 2; i >= 0; i--) {
        final q = Float64List.sublistView(turns, i * 4, i * 4 + 4);
        ikTurnGlobal(c, chain[i], Float64List.fromList(q), 1);
      }
      if (left < 1e-4) break;
    }
  }
}

// ---- Look at.

/// A head (and spine) looking at a target ([LookAt3DComponent]).
final class LookAt3DModifier extends IKModifier3D {
  /// The bones that turn, spine first, head last, each with its share.
  List<int> bones = const [];

  /// Each bone's share of the turn, summing to 1.
  List<double> shares = const [];

  /// The head's forward, in its own space.
  IKVec forward = (0, 0, 1);

  /// What it looks at, in the world.
  final IKPoint3D goal = IKPoint3D();

  @override
  void shiftOrigin(Vector3 by) => goal.shift(by);

  /// The most it turns, radians.
  double clamp = 70 * math.pi / 180;

  @override
  int get rank => 0;

  @override
  bool get isReady => bones.isNotEmpty && goal.known;

  @override
  void apply(PoseModifier3DContext c) {
    final head = bones.last;
    final target = ikFromWorld(c.modelRootInverse, goal.at(c.alpha));
    final g = Float64List(4);
    // The whole turn — about one axis, clamped — shared out along the
    // chain: turns about the same axis add up, so the head ends up turned
    // by all of it.
    ikRotationOf(c, head, g, 0);
    final facing = IKQuat.rotate(g, 0, forward);
    final toTarget = IKVecs.sub(target, ikPositionOf(c, head));
    final a = IKVecs.normalized(facing), b = IKVecs.normalized(toTarget);
    if (a == null || b == null) return;
    final axis = IKVecs.normalized(IKVecs.cross(a, b));
    if (axis == null) return;
    final angle = math.acos(IKVecs.dot(a, b).clamp(-1.0, 1.0));
    final total = math.min(angle, clamp);
    final q = Float64List(4);
    for (var i = 0; i < bones.length; i++) {
      IKQuat.axisAngle(axis, total * shares[i], q, 0);
      ikTurnGlobal(c, bones[i], q, weight);
    }
  }
}

// ---- Feet.

/// Feet placed on the ground ([FootPlacement3DComponent]).
final class FootPlacement3DModifier extends IKModifier3D {
  /// Each leg's upper, lower and foot nodes (left, then right); -1 when
  /// not found.
  final List<int> upper = [-1, -1], lower = [-1, -1], foot = [-1, -1];

  /// Each foot's toes; -1 when the model has none.
  final List<int> toe = [-1, -1];

  /// The hips node.
  int hips = -1;

  /// The model's up, in its own space.
  IKVec up = (0, 1, 0);

  /// Each foot's height over its sole at rest, metres in the model; and
  /// its toes'.
  final List<double> footHeight = [0, 0], toeHeight = [0, 0];

  /// Whether there is ground under each foot.
  final List<bool> grounded = [false, false];

  /// Where each foot was drawn last, before this moved it: the world
  /// point the ground is looked for under.
  final List<Vector3?> lastFoot = [null, null];

  @override
  void shiftOrigin(Vector3 by) {
    for (final f in lastFoot) {
      f?.sub(by);
    }
  }

  /// How far each foot moves along up (model metres), smoothed — and what
  /// it is moving to.
  final List<double> offset = [0, 0], offsetTarget = [0, 0];

  /// The ground's normal under each foot, in the world (engine axes).
  final List<Vector3?> normal = [null, null];

  /// How far the hips go down at most, model metres.
  double maxPelvisDrop = 0.4;

  /// Whether a foot tilts to the ground; how far at most (radians).
  bool align = true;
  double maxTilt = 30 * math.pi / 180;

  @override
  int get rank => 1;

  @override
  bool get isReady =>
      hips >= 0 && foot[0] >= 0 && foot[1] >= 0 && lower[0] >= 0;

  /// How far under the ground foot [s] is as the clips have it, model
  /// metres: its ankle or its toes lower than they are at rest. Two poses
  /// blended leave a foot there — half way from a crouch to standing the
  /// legs are longer than the hips are high — and it is lifted at once: the
  /// eased [offset] would be late.
  double _sunk(PoseModifier3DContext c, int s) {
    if (!grounded[s]) return 0;
    var sunk = footHeight[s] - IKVecs.dot(ikPositionOf(c, foot[s]), up);
    if (toe[s] >= 0) {
      sunk = math.max(
        sunk,
        toeHeight[s] - IKVecs.dot(ikPositionOf(c, toe[s]), up),
      );
    }
    return math.max(0, sunk);
  }

  @override
  void apply(PoseModifier3DContext c) {
    final sunk = (_sunk(c, 0), _sunk(c, 1));
    // Where the feet are before anything moves them: the next step looks
    // for the ground under them.
    for (var s = 0; s < 2; s++) {
      final p = ikToWorld(c.modelRoot, ikPositionOf(c, foot[s]));
      (lastFoot[s] ??= Vector3.zero()).setValues(p.$1, p.$2, p.$3);
    }
    // The hips go down by the lower foot's drop.
    final drop = math.min(0.0, math.min(offset[0], offset[1]));
    final pelvis = math.max(drop, -maxPelvisDrop) * weight;
    if (pelvis < -1e-5) {
      final p = c.topology.parents[hips];
      final move = IKVecs.scale(up, pelvis);
      var local = move;
      if (p >= 0) {
        final g = Float64List(4);
        ikRotationOf(c, p, g, 0);
        local = IKQuat.rotateInverse(g, 0, move);
        // Scaled parents: the move in their units.
        final m = c.modelSpace;
        final sx = math.sqrt(
          m[p * 16] * m[p * 16] +
              m[p * 16 + 1] * m[p * 16 + 1] +
              m[p * 16 + 2] * m[p * 16 + 2],
        );
        if (sx > 1e-9) local = IKVecs.scale(local, 1 / sx);
      }
      final t = c.pose.translations;
      t[hips * 3] += local.$1;
      t[hips * 3 + 1] += local.$2;
      t[hips * 3 + 2] += local.$3;
      c.changed(hips);
    }
    for (var s = 0; s < 2; s++) {
      if (upper[s] < 0 || lower[s] < 0 || foot[s] < 0) continue;
      // Where the foot goes: as animated (before the hips moved), lifted
      // by its offset and out of the ground.
      final want = IKVecs.add(
        ikFromWorld(c.modelRootInverse, (
          lastFoot[s]!.x,
          lastFoot[s]!.y,
          lastFoot[s]!.z,
        )),
        IKVecs.scale(up, (offset[s] + (s == 0 ? sunk.$1 : sunk.$2)) * weight),
      );
      final ag = Float64List(4), bg = Float64List(4);
      ikRotationOf(c, upper[s], ag, 0);
      ikRotationOf(c, lower[s], bg, 0);
      final aTurn = Float64List(4), bTurn = Float64List(4);
      final knee = ikPositionOf(c, lower[s]);
      solveTwoBone(
        a: ikPositionOf(c, upper[s]),
        b: knee,
        c: ikPositionOf(c, foot[s]),
        target: want,
        aGlobal: ag,
        bGlobal: bg,
        aTurn: aTurn,
        bTurn: bTurn,
      );
      ikTurnLocal(c, upper[s], aTurn, 1);
      ikTurnLocal(c, lower[s], bTurn, 1);
      final n = normal[s];
      if (align && n != null) {
        final groundUp = IKVecs.normalized(
          ikDirectionFromWorld(c.modelRootInverse, (n.x, n.y, n.z)),
        );
        if (groundUp != null) {
          final q = Float64List(4);
          if (IKQuat.between(up, groundUp, q, 0)) {
            final angle = IKQuat.angle(q, 0);
            if (angle > maxTilt) IKQuat.scale(q, 0, maxTilt / angle);
            ikTurnGlobal(c, foot[s], q, weight);
          }
        }
      }
    }
  }
}
