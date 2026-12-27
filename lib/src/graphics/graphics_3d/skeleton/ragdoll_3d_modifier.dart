/// A humanoid model's pose blended into its ragdoll's and back.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Matrix4, Quaternion, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

import '../../../ecs/ragdolls_3d.dart';
import '../../../skeleton/ik_math.dart';
import 'ik_3d_modifiers.dart';
import 'pose_modifier_3d.dart';
import 'ragdoll_3d_component.dart';

/// Where a ragdoll stands between the clips and the physics.
enum RagdollPhase3D {
  /// The clips have the body.
  idle,

  /// The ragdoll has it: the pose falls into the ragdoll's.
  limp,

  /// Back to the clips: the pose goes from where it fell to theirs.
  gettingUp,
}

/// The kinds of humanoid part a ragdoll is made of: how thick, how heavy,
/// how far each swings and twists, and which bend one way only.
enum _Kind {
  hips(0.12, 0.15, 0, 0, 0),
  chest(0.12, 0.25, 0.35, 0.35, 0.3),
  head(0.1, 0.08, 0.6, 0.6, 0.6),
  upperArm(0.05, 0.03, 1.3, 1.3, 0.6),
  lowerArm(0.04, 0.02, 0, 0.2, 0.3, bend: 2.5),
  upperLeg(0.07, 0.1, 1.25, 0.7, 0.5, middle: 0.85),
  lowerLeg(0.055, 0.05, 0, 0.1, 0.1, bend: 2.4),
  foot(0.035, 0.015, 1, 0.6, 0.5, middle: 0.4);

  const _Kind(
    this.radius,
    this.mass,
    this.swing,
    this.sideways,
    this.twist, {
    this.bend = 0,
    this.middle,
  });

  /// Radius, for a body whose hips stand 1 m high.
  final double radius;

  /// Share of the body's mass.
  final double mass;

  /// How far it swings ahead and back, to either side, and twists: radians,
  /// either way from the pose it starts in, or from its [middle].
  final double swing, sideways, twist;

  /// Where the middle of its swing is, for a part whose limits are a
  /// person's whatever pose it starts in: radians from how it stands at
  /// rest, a thigh's ahead and a foot's down ([_Part.hinge]). Falling with
  /// its hips bent, a body still lies flat.
  final double? middle;

  /// A knee's or an elbow's: how far it bends from straight, radians, one
  /// way only ([_Part.hinge]). 0 for a joint that swings by [swing].
  final double bend;
}

/// A humanoid part.
final class _Part {
  const _Part(
    this.kind, {
    required this.bone,
    required this.tip,
    required this.parent,
    this.reach,
    this.hinge,
    this.rest,
  });

  final _Kind kind;

  /// Its bone; the bone that shows where it points (-1 for the head).
  final int bone, tip;

  /// The part it hangs from; -1 for the hips.
  final int parent;

  /// How far a foot reaches past its [tip], in the tip's own space.
  final IKVec? reach;

  /// What a knee or an elbow bends about, in its parent's bone's own space:
  /// turned about it by less than half a turn, a straight limb bends. A
  /// hip's and an ankle's too: a thigh turns ahead, a foot down.
  final IKVec? hinge;

  /// Its bone's turn at rest in its parent's bone's space, for a part whose
  /// limits have a [_Kind.middle].
  final Float64List? rest;
}

/// Blends a humanoid model's pose into its ragdoll's ([Ragdoll3DComponent]):
/// [start] works out the parts from the pose the clips make, [take] gives
/// the ragdoll's place each step, [freeze] holds the last as it gets up;
/// [apply] turns each part's bone to its part, the hips moved to theirs,
/// [weight] of the way, drawn [PoseModifier3DContext.alpha] between steps.
/// Runs after the IK, before spring bones.
final class Ragdoll3DModifier extends IKModifier3D {
  /// No parts yet: [configure] finds them.
  Ragdoll3DModifier() {
    order = 1 << 19;
  }

  List<_Part> _parts = const [];
  double _scale = 1;
  (double, double, double) _side = (1, 0, 0);
  (double, double, double) _forward = (0, 0, 1);
  (double, double, double) _up = (0, 1, 0);

  /// Where it is.
  RagdollPhase3D phase = RagdollPhase3D.idle;

  /// The ragdoll in the physics world; 0 for none.
  int ragdoll = 0;

  /// Whether the pose is being sampled for [start]: the ragdoll is left
  /// out of what it starts from.
  bool sampling = false;

  // Each part's place (seven floats: position, rotation) at the last step
  // and now, in the world; each part's bone's turn and place in the part,
  // and its tip's place.
  Float32List _before = Float32List(0), _now = Float32List(0);
  Float64List _boneTurn = Float64List(0);
  Float64List _boneAt = Float64List(0);
  Float64List _tipAt = Float64List(0);

  /// How many parts it makes.
  int get partCount => _parts.length;

  /// Room for one read of every part's place.
  late Float32List scratch = Float32List(0);

  @override
  int get rank => 8;

  @override
  bool get isActive => !sampling && super.isActive;

  @override
  bool get isReady => phase != RagdollPhase3D.idle && _now.isNotEmpty;

  /// Finds the humanoid parts of [model] through [rig]: hips, chest, head,
  /// both arms, both legs and their feet, each that the rig maps. None
  /// without hips.
  void configure(ModelData model, RigFile? rig) {
    int node(HumanoidBone b) => ikNodeOf(model, rig, b.key);
    int first(List<HumanoidBone> bones) {
      for (final b in bones) {
        final n = node(b);
        if (n >= 0) return n;
      }
      return -1;
    }

    final parts = <_Part>[];
    final hips = node(HumanoidBone.hips);
    if (hips < 0) {
      _parts = const [];
      return;
    }
    // How big: the hips' height over the lowest foot, 1 m for a person.
    final rest = SkeletonTopology.of(model).restModelSpace;
    final (ux, uy, uz) = (rig?.up ?? RigAxis.positiveY).vector;
    double along(int n) =>
        rest[n * 16 + 12] * ux +
        rest[n * 16 + 13] * uy +
        rest[n * 16 + 14] * uz;
    var ground = along(hips);
    for (final b in const [HumanoidBone.leftFoot, HumanoidBone.rightFoot]) {
      final n = node(b);
      if (n >= 0) ground = math.min(ground, along(n));
    }
    _scale = math.max(0.2, along(hips) - ground);
    final (fx, fy, fz) = (rig?.forward ?? RigAxis.positiveZ).vector;
    _forward = (fx.toDouble(), fy.toDouble(), fz.toDouble());
    _up = (ux.toDouble(), uy.toDouble(), uz.toDouble());
    // Sideways: up × forward.
    _side = (
      (uy * fz - uz * fy).toDouble(),
      (uz * fx - ux * fz).toDouble(),
      (ux * fy - uy * fx).toDouble(),
    );
    final chest = first(const [
      HumanoidBone.chest,
      HumanoidBone.upperChest,
      HumanoidBone.spine,
    ]);
    final neck = first(const [HumanoidBone.neck, HumanoidBone.head]);
    final head = node(HumanoidBone.head);
    parts.add(
      _Part(
        _Kind.hips,
        bone: hips,
        tip: chest >= 0 ? chest : neck,
        parent: -1,
      ),
    );
    var top = 0;
    if (chest >= 0 && neck >= 0) {
      parts.add(_Part(_Kind.chest, bone: chest, tip: neck, parent: 0));
      top = 1;
    }
    if (head >= 0) {
      parts.add(_Part(_Kind.head, bone: head, tip: -1, parent: top));
    }

    // What a part that lies along [lies] at rest turns about towards
    // [towards]: in its parent's bone's ([parent]) own space.
    IKVec hinge(int parent, IKVec lies, IKVec towards) {
      final axis = IKVecs.normalized(IKVecs.cross(lies, towards)) ?? _side;
      final turn = Float64List(4);
      ikRotationOfMatrix(rest, parent * 16, turn, 0);
      return IKQuat.rotateInverse(turn, 0, axis);
    }

    // The way from [from] to [to] at rest.
    IKVec way(int from, int to) => (
      rest[to * 16 + 12] - rest[from * 16 + 12],
      rest[to * 16 + 13] - rest[from * 16 + 13],
      rest[to * 16 + 14] - rest[from * 16 + 14],
    );

    // [bone]'s turn at rest in [parent]'s own space.
    Float64List turned(int parent, int bone) {
      final p = Float64List(4), b = Float64List(4);
      ikRotationOfMatrix(rest, parent * 16, p, 0);
      ikRotationOfMatrix(rest, bone * 16, b, 0);
      IKQuat.multiplyInverse(p, 0, b, 0, b, 0);
      return b;
    }

    void limb(
      HumanoidBone upper,
      HumanoidBone lower,
      HumanoidBone end,
      int parent,
      _Kind upperKind,
      _Kind lowerKind,
      IKVec towards,
    ) {
      final u = node(upper), l = node(lower), e = node(end);
      if (u < 0 || l < 0) return;
      final hung = upperKind.middle == null ? null : parts[parent].bone;
      parts.add(
        _Part(
          upperKind,
          bone: u,
          tip: l,
          parent: parent,
          hinge: hung == null ? null : hinge(hung, way(u, l), _forward),
          rest: hung == null ? null : turned(hung, u),
        ),
      );
      if (e >= 0) {
        parts.add(
          _Part(
            lowerKind,
            bone: l,
            tip: e,
            parent: parts.length - 1,
            hinge: hinge(u, way(u, l), towards),
          ),
        );
      }
    }

    // A foot, on the shin just added: from the ankle past the toes' joint,
    // or as far ahead as a person's where there are no toes.
    void foot(HumanoidBone footBone, HumanoidBone toesBone) {
      final f = node(footBone), t = node(toesBone);
      if (f < 0 || parts.last.tip != f) return;
      final tip = t >= 0 ? t : f;
      final ahead = (t >= 0 ? 0.07 : 0.18) * _scale;
      final down = (t >= 0 ? 0.0 : 0.05) * _scale;
      final turn = Float64List(4);
      ikRotationOfMatrix(rest, tip * 16, turn, 0);
      final shin = parts.last.bone;
      parts.add(
        _Part(
          _Kind.foot,
          bone: f,
          tip: tip,
          parent: parts.length - 1,
          hinge: hinge(shin, _forward, IKVecs.scale(_up, -1)),
          rest: turned(shin, f),
          reach: IKQuat.rotateInverse(turn, 0, (
            fx * ahead - ux * down,
            fy * ahead - uy * down,
            fz * ahead - uz * down,
          )),
        ),
      );
    }

    for (final (u, l, e) in const [
      (
        HumanoidBone.leftUpperArm,
        HumanoidBone.leftLowerArm,
        HumanoidBone.leftHand,
      ),
      (
        HumanoidBone.rightUpperArm,
        HumanoidBone.rightLowerArm,
        HumanoidBone.rightHand,
      ),
    ]) {
      // An elbow bends its forearm ahead.
      limb(u, l, e, top, _Kind.upperArm, _Kind.lowerArm, _forward);
    }
    for (final (u, l, e, t) in const [
      (
        HumanoidBone.leftUpperLeg,
        HumanoidBone.leftLowerLeg,
        HumanoidBone.leftFoot,
        HumanoidBone.leftToes,
      ),
      (
        HumanoidBone.rightUpperLeg,
        HumanoidBone.rightLowerLeg,
        HumanoidBone.rightFoot,
        HumanoidBone.rightToes,
      ),
    ]) {
      // A knee bends its shin back.
      limb(
        u,
        l,
        e,
        0,
        _Kind.upperLeg,
        _Kind.lowerLeg,
        IKVecs.scale(_forward, -1),
      );
      foot(e, t);
    }
    _parts = parts;
  }

  /// Which part [bone] (a humanoid bone's name) is; 0 (the hips) when it
  /// is none of them.
  int partOf(ModelData model, RigFile? rig, String bone) {
    final n = bone.isEmpty ? -1 : ikNodeOf(model, rig, bone);
    for (var i = 0; i < _parts.length; i++) {
      if (_parts[i].bone == n) return i;
    }
    return 0;
  }

  /// The parts of a ragdoll for the pose [model] (every node's model-space
  /// matrix) of a model placed at [modelRoot], weighing [mass] kg in all;
  /// each part's bone's turn and place in its part are kept for [apply].
  List<RagdollPart3D> start(Float32List model, Matrix4 modelRoot, double mass) {
    final n = _parts.length;
    _before = Float32List(n * 7);
    _now = Float32List(n * 7);
    _boneTurn = Float64List(n * 4);
    _boneAt = Float64List(n * 3);
    _tipAt = Float64List(n * 3);
    scratch = Float32List(n * 7);
    final root = Float64List(4);
    ikRotationOfMatrix(modelRoot.storage, 0, root, 0);
    IKVec world(int node) => ikToWorld(modelRoot, (
      model[node * 16 + 12],
      model[node * 16 + 13],
      model[node * 16 + 14],
    ));
    final side = IKVecs.normalized(IKQuat.rotate(root, 0, _side)) ?? (1, 0, 0);
    final totalShare = _parts.fold(0.0, (s, p) => s + p.kind.mass);
    final out = <RagdollPart3D>[];
    final q = Float64List(4), bone = Float64List(4);
    // Each part from where it starts to the middle of its joints' limits: a
    // turn, and where its joint starts and is then.
    final turns = Float64List(n * 4), middle = Float64List(4);
    final joints = List<(IKVec, IKVec)>.filled(n, ((0, 0, 0), (0, 0, 0)));
    final along = List<IKVec>.filled(n, (0, -1, 0));
    for (var i = 0; i < n; i++) {
      final p = _parts[i];
      final at = world(p.bone);
      IKVec dir;
      double length;
      IKVec? end;
      if (p.tip >= 0) {
        final reach = p.reach;
        if (reach == null) {
          end = world(p.tip);
        } else {
          ikRotationOfMatrix(model, p.tip * 16, bone, 0);
          end = ikToWorld(
            modelRoot,
            IKVecs.add((
              model[p.tip * 16 + 12],
              model[p.tip * 16 + 13],
              model[p.tip * 16 + 14],
            ), IKQuat.rotate(bone, 0, reach)),
          );
        }
        final to = IKVecs.sub(end, at);
        length = IKVecs.length(to);
        dir = IKVecs.normalized(to) ?? (0, -1, 0);
        // A forearm reaches past the wrist: the hand is on it.
        if (p.kind == _Kind.lowerArm) length *= 1.2;
      } else {
        final from = world(_parts[p.parent].bone);
        dir = IKVecs.normalized(IKVecs.sub(at, from)) ?? (0, -1, 0);
        length = 0.25 * _scale;
      }
      final radius = p.kind.radius * _scale;
      final half = math.max(0.01, length / 2 - radius);
      final centre = IKVecs.add(at, IKVecs.scale(dir, length / 2));
      IKQuat.between((0, 1, 0), dir, q, 0);
      // The bone's turn in the world, and in the part.
      ikRotationOfMatrix(model, p.bone * 16, bone, 0);
      IKQuat.multiply(root, 0, bone, 0, bone, 0);
      IKQuat.multiplyInverse(q, 0, bone, 0, _boneTurn, i * 4);
      final offset = IKQuat.rotateInverse(q, 0, IKVecs.sub(at, centre));
      _boneAt
        ..[i * 3] = offset.$1
        ..[i * 3 + 1] = offset.$2
        ..[i * 3 + 2] = offset.$3;
      if (end != null) {
        final tip = IKQuat.rotateInverse(q, 0, IKVecs.sub(end, centre));
        _tipAt
          ..[i * 3] = tip.$1
          ..[i * 3 + 1] = tip.$2
          ..[i * 3 + 2] = tip.$3;
      }
      _now
        ..[i * 7] = centre.$1
        ..[i * 7 + 1] = centre.$2
        ..[i * 7 + 2] = centre.$3
        ..[i * 7 + 3] = q[0]
        ..[i * 7 + 4] = q[1]
        ..[i * 7 + 5] = q[2]
        ..[i * 7 + 6] = q[3];
      along[i] = dir;
      // Its joint where its parent is in the middle, and what it swings
      // about there and how far.
      var joint = at;
      if (p.parent < 0) {
        turns[3] = 1;
      } else {
        final (from, to) = joints[p.parent];
        joint = IKVecs.add(
          to,
          IKQuat.rotate(turns, p.parent * 4, IKVecs.sub(at, from)),
        );
        turns.setRange(i * 4, i * 4 + 4, turns, p.parent * 4);
      }
      joints[i] = (at, joint);
      var about = side;
      var swing = p.kind.swing, sideways = p.kind.sideways;
      var (twistMin, twistMax) = (-p.kind.twist, p.kind.twist);
      final hinge = p.hinge, rest = p.rest;
      if (hinge != null && rest != null) {
        // As it stands at rest, turned to the middle of its swing.
        ikRotationOfMatrix(model, _parts[p.parent].bone * 16, bone, 0);
        IKQuat.multiply(root, 0, bone, 0, bone, 0);
        about = IKQuat.rotate(bone, 0, hinge);
        final there = Float64List(4), here = Float64List(4);
        IKQuat.axisAngle(about, p.kind.middle!, middle, 0);
        IKQuat.multiply(bone, 0, rest, 0, there, 0);
        IKQuat.multiply(middle, 0, there, 0, there, 0);
        ikRotationOfMatrix(model, p.bone * 16, here, 0);
        IKQuat.multiply(root, 0, here, 0, here, 0);
        // The turn from there to where it starts, and back.
        IKQuat.multiplyInverse(here, 0, _unit, 0, here, 0);
        IKQuat.multiply(there, 0, here, 0, middle, 0);
        IKQuat.multiply(turns, i * 4, middle, 0, turns, i * 4);
        // Further out than its limits, it starts at their edge.
        final along = IKQuat.rotate(middle, 0, dir);
        final (swung, aside, twisted) = _swingTwist(middle, along, about);
        final out = math.sqrt(
          math.pow(math.sin(swung / 2) / math.sin(swing / 2), 2) +
              math.pow(math.sin(aside / 2) / math.sin(sideways / 2), 2),
        );
        if (out > 1) {
          double wider(double limit) =>
              2 * math.asin(math.min(1, math.sin(limit / 2) * out * 1.01));
          (swing, sideways) = (wider(swing), wider(sideways));
        }
        twistMin = math.min(twistMin, twisted - 0.02);
        twistMax = math.max(twistMax, twisted + 0.02);
      } else if (hinge != null) {
        ikRotationOfMatrix(model, _parts[p.parent].bone * 16, bone, 0);
        final anatomy = IKQuat.rotate(root, 0, IKQuat.rotate(bone, 0, hinge));
        final (axis, bent) = _bend(along[p.parent], dir, anatomy);
        // From straight to all it bends, or as far as it is already.
        final least = math.min(-0.03, bent);
        final most = math.max(p.kind.bend, bent);
        final back = (least + most) / 2 - bent;
        IKQuat.axisAngle(axis, back, middle, 0);
        IKQuat.multiply(turns, i * 4, middle, 0, turns, i * 4);
        about = axis;
        swing = (most - least) / 2;
        // A limb a little out of the plane it bends in twists as it goes.
        final out = (back * IKVecs.dot(axis, dir)).abs();
        (twistMin, twistMax) = (twistMin - out, twistMax + out);
      }
      IKQuat.multiply(turns, i * 4, q, 0, middle, 0);
      final centred = IKVecs.add(
        joint,
        IKQuat.rotate(turns, i * 4, IKVecs.sub(centre, at)),
      );
      final twistAxis = IKQuat.rotate(turns, i * 4, dir);
      // A hinge a knee turns about stays where it is as it turns; the way a
      // hip's or an ankle's lies is its parent's.
      final planeAxis = IKQuat.rotate(
        turns,
        (rest == null ? i : p.parent) * 4,
        about,
      );
      out.add(
        RagdollPart3D(
          parent: p.parent,
          radius: radius,
          halfHeight: half,
          position: Vector3(centre.$1, centre.$2, centre.$3),
          rotation: Quaternion(q[0], q[1], q[2], q[3]),
          middlePosition: Vector3(centred.$1, centred.$2, centred.$3),
          middleRotation: Quaternion(
            middle[0],
            middle[1],
            middle[2],
            middle[3],
          ),
          mass: mass * p.kind.mass / totalShare,
          pivot: Vector3(joint.$1, joint.$2, joint.$3),
          twistAxis: Vector3(twistAxis.$1, twistAxis.$2, twistAxis.$3),
          planeAxis: Vector3(planeAxis.$1, planeAxis.$2, planeAxis.$3),
          normalHalfCone: swing,
          planeHalfCone: sideways,
          twistMin: twistMin,
          twistMax: twistMax,
        ),
      );
    }
    _before.setAll(0, _now);
    return out;
  }

  /// What a limb bends about, and how far it is bent (radians, less than 0
  /// the wrong way): its upper part lies along [upper], its lower along
  /// [lower], and straight it would bend about [anatomy]. Bent already, it
  /// goes on in the plane it is bent in.
  static (IKVec, double) _bend(IKVec upper, IKVec lower, IKVec anatomy) {
    final bent = IKVecs.cross(upper, lower);
    var axis = anatomy;
    if (IKVecs.dot(bent, anatomy) > 0.5 * IKVecs.length(bent)) {
      axis = IKVecs.add(IKVecs.scale(anatomy, 0.2), bent);
    }
    // Square to the upper part.
    axis = IKVecs.sub(axis, IKVecs.scale(upper, IKVecs.dot(axis, upper)));
    axis = IKVecs.normalized(axis) ?? anatomy;
    return (
      axis,
      math.atan2(IKVecs.dot(bent, axis), IKVecs.dot(upper, lower)),
    );
  }

  static final Float64List _unit = Float64List.fromList([0, 0, 0, 1]);

  /// How far a joint is from the middle of its limits, [back] the turn that
  /// takes its part there: its swing about [about], its swing to the side
  /// and its twist about [along], the way the part lies in the middle, as
  /// Jolt splits a turn: first the twist, then the swing.
  static (double, double, double) _swingTwist(
    Float64List back,
    IKVec along,
    IKVec about,
  ) {
    final normal = IKVecs.cross(about, along);
    var w = back[3];
    final sign = w < 0 ? 1.0 : -1.0;
    w = w.abs();
    final v = (back[0] * sign, back[1] * sign, back[2] * sign);
    final x = IKVecs.dot(v, along),
        y = IKVecs.dot(v, normal),
        z = IKVecs.dot(v, about);
    final s = math.sqrt(x * x + w * w);
    if (s < 1e-6) return (math.pi, 0, 0);
    // swing = turn · twist⁻¹
    final (tx, tw) = (x / s, w / s);
    final sy = y * tw - z * tx, sz = z * tw + y * tx;
    return (
      2 * math.asin(sz.clamp(-1, 1)),
      2 * math.asin(sy.clamp(-1, 1)),
      2 * math.atan2(x, w),
    );
  }

  /// Takes [pose] (seven floats a part, the world) as the ragdoll's now.
  void take(Float32List pose) {
    if (_now.length != pose.length) return;
    _before.setAll(0, _now);
    _now.setAll(0, pose);
  }

  /// The world moved back by [by]: each part's place, at the last step and
  /// now, with it (the physics' ragdoll moved too).
  @override
  void shiftOrigin(Vector3 by) {
    for (final pose in [_before, _now]) {
      for (var o = 0; o + 2 < pose.length; o += 7) {
        pose[o] -= by.x;
        pose[o + 1] -= by.y;
        pose[o + 2] -= by.z;
      }
    }
  }

  /// Holds the ragdoll's last place, to blend from as it gets up.
  void freeze() => _before.setAll(0, _now);

  /// Where the hips' bone is now, in the world.
  IKVec hipsAt() => _boneAtOf(0, 1);

  /// The way the body faces now, in the world: the hips' forward.
  IKVec facing() {
    final q = Float64List(4);
    _boneTurnOf(0, 1, q);
    return IKQuat.rotate(q, 0, _forward);
  }

  /// Part [i]'s place in the world, [t] of the way from the last step.
  (IKVec, Float64List) _partAt(int i, double t, Float64List q) {
    final o = i * 7;
    final b = _before, n = _now;
    final at = (
      b[o] + (n[o] - b[o]) * t,
      b[o + 1] + (n[o + 1] - b[o + 1]) * t,
      b[o + 2] + (n[o + 2] - b[o + 2]) * t,
    );
    var dot = 0.0;
    for (var k = 3; k < 7; k++) {
      dot += b[o + k] * n[o + k];
    }
    final sign = dot < 0 ? -1.0 : 1.0;
    for (var k = 0; k < 4; k++) {
      q[k] = b[o + 3 + k] + (n[o + 3 + k] * sign - b[o + 3 + k]) * t;
    }
    IKQuat.normalize(q, 0);
    return (at, q);
  }

  void _boneTurnOf(int i, double t, Float64List out) {
    final (_, q) = _partAt(i, t, out);
    IKQuat.multiply(q, 0, _boneTurn, i * 4, out, 0);
  }

  IKVec _boneAtOf(int i, double t) => _placeOf(_boneAt, i, t);

  /// Where what is at [places]' [i]th in part [i] is in the world.
  IKVec _placeOf(Float64List places, int i, double t) {
    final q = Float64List(4);
    final (at, _) = _partAt(i, t, q);
    return IKVecs.add(
      at,
      IKQuat.rotate(q, 0, (
        places[i * 3],
        places[i * 3 + 1],
        places[i * 3 + 2],
      )),
    );
  }

  @override
  void apply(PoseModifier3DContext c) {
    final toModel = Float64List(4);
    ikRotationOfMatrix(c.modelRootInverse.storage, 0, toModel, 0);
    final want = Float64List(4), have = Float64List(4), turn = Float64List(4);
    final least = weight < 1 ? _leastHeights(c) : null;
    for (var i = 0; i < _parts.length; i++) {
      final n = _parts[i].bone;
      if (i == 0) _moveRoot(c, n);
      _boneTurnOf(i, c.alpha, want);
      IKQuat.multiply(toModel, 0, want, 0, want, 0);
      ikRotationOf(c, n, have, 0);
      // turn = want · have⁻¹
      have
        ..[0] = -have[0]
        ..[1] = -have[1]
        ..[2] = -have[2];
      IKQuat.multiply(want, 0, have, 0, turn, 0);
      IKQuat.normalize(turn, 0);
      ikTurnGlobal(c, n, turn, weight);
      if (least != null && i > 0) _keepUp(c, _parts[i], least[i]);
    }
  }

  /// How high each part's far end is at least, part of the way between the
  /// clips' pose and the ragdoll's: as high as in the lower of the two.
  /// Neither is in the ground, but a hand on its way from one to the other
  /// can swing through it.
  Float64List _leastHeights(PoseModifier3DContext c) {
    final out = Float64List(_parts.length);
    for (var i = 0; i < out.length; i++) {
      if (_parts[i].tip < 0) continue;
      final limp = ikFromWorld(c.modelRootInverse, _placeOf(_tipAt, i, c.alpha));
      out[i] = math.min(
        IKVecs.dot(limp, _up),
        IKVecs.dot(_endOf(c, _parts[i]), _up),
      );
    }
    return out;
  }

  /// Where [part]'s far end is in the pose as it is: the next joint, or as
  /// far past it as a foot reaches.
  IKVec _endOf(PoseModifier3DContext c, _Part part) {
    final at = ikPositionOf(c, part.tip);
    final reach = part.reach;
    if (reach == null) return at;
    final turn = Float64List(4);
    ikRotationOf(c, part.tip, turn, 0);
    return IKVecs.add(at, IKQuat.rotate(turn, 0, reach));
  }

  /// Turns [part]'s bone up, no more than it takes for its far end to be at
  /// [least].
  void _keepUp(PoseModifier3DContext c, _Part part, double least) {
    if (part.tip < 0) return;
    final joint = ikPositionOf(c, part.bone);
    final to = IKVecs.sub(_endOf(c, part), joint);
    final length = IKVecs.length(to);
    if (length < 1e-6) return;
    final rises = IKVecs.dot(to, _up) / length;
    final wanted = (least - IKVecs.dot(joint, _up)) / length;
    if (rises >= wanted) return;
    final axis = IKVecs.normalized(IKVecs.cross(to, _up)) ?? _side;
    final turn = Float64List(4);
    IKQuat.axisAngle(
      axis,
      math.asin(math.min(1, wanted)) - math.asin(rises.clamp(-1, 1)),
      turn,
      0,
    );
    ikTurnGlobal(c, part.bone, turn, 1);
  }

  /// Moves the hips' bone [n] toward where its part is, [weight] of the
  /// way, by its translation under its parent.
  void _moveRoot(PoseModifier3DContext c, int n) {
    final target = ikFromWorld(c.modelRootInverse, _boneAtOf(0, c.alpha));
    final delta = IKVecs.scale(IKVecs.sub(target, ikPositionOf(c, n)), weight);
    final p = c.topology.parents[n];
    var local = delta;
    if (p >= 0) {
      final m = c.modelSpace;
      final q = Float64List(4);
      ikRotationOf(c, p, q, 0);
      final s = math.sqrt(
        m[p * 16] * m[p * 16] +
            m[p * 16 + 1] * m[p * 16 + 1] +
            m[p * 16 + 2] * m[p * 16 + 2],
      );
      local = IKVecs.scale(
        IKQuat.rotateInverse(q, 0, delta),
        1 / math.max(s, 1e-9),
      );
    }
    final t = c.pose.translations;
    t[n * 3] += local.$1;
    t[n * 3 + 1] += local.$2;
    t[n * 3 + 2] += local.$3;
    c.changed(n);
  }
}
