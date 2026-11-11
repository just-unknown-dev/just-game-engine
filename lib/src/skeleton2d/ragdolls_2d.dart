/// 2-D skeletons going limp: bodies and hinges made when they do, gone
/// when they get up.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_dart/just_dart.dart' show Matrix4, Vector2;
import 'package:just_physics_engine/just_physics_engine.dart';

import '../animation/animator_component.dart';
import '../ecs/ecs.dart';
import '../physics/physics_2d/collider_2d_geometry.dart';
import '../physics/physics_2d/physics_2d_system.dart';
import '../physics/physics_context.dart';
import '../physics/physics_layers.dart';
import 'ik_2d.dart' show boneAngle2D;
import 'ragdoll_2d_component.dart';
import 'skeleton_2d_component.dart';
import 'skeleton_2d_data.dart';
import 'skeleton_2d_space.dart';

/// Runs [Ragdoll2DComponent]s each step, after a skeleton's clips and IK:
/// asked to go limp, it makes a capsule body for each of its bones and a
/// hinge where each meets the one above (one group: they never hit each
/// other), sets them moving as the bones were, and from then on poses the
/// bones from the bodies — blended in. Asked to get up, it moves the
/// entity to where the body lies, lets the bodies go, and blends back to
/// the clips. Bodies of skeletons that leave go with them ([sweep]).
final class Ragdolls2D {
  /// Ragdolls in [world].
  Ragdolls2D(this.world);

  /// Where the skeletons are.
  final World world;

  final Map<Ragdoll2DComponent, _Ragdoll> _live = {};
  final Matrix4 _m = Matrix4.identity();
  bool _said = false;

  // Each ragdoll's own collision group (one physics world a system).
  int _groups = 0;

  /// How many skeletons are limp or getting up.
  int get count => _live.length;

  /// Runs [owner]'s ragdoll on [instance]'s pose (posed by its clips and
  /// IK this step, its world worked out), [dt] seconds into the step.
  void apply(
    Entity owner,
    Skeleton2DComponent c,
    Skeleton2DInstance instance,
    double dt,
  ) {
    final r = owner.getComponent<Ragdoll2DComponent>();
    if (r == null) return;
    var state = _live[r];
    final asked = r.limpAsked;
    if (state == null && asked == null) {
      r.recoverAsked = false;
      return;
    }
    // The clips' pose this step, in the skeleton (no IK may have worked it
    // out yet).
    worldOf2D(instance.pose, instance.world);
    if (asked != null) {
      r.limpAsked = null;
      if (state != null) _tearDown(state);
      state = _start(owner, r, c, instance, dt, asked);
      if (state == null) {
        _live.remove(r);
        r.limpNow = false;
        return;
      }
      _live[r] = state;
    }
    if (state == null) {
      r.recoverAsked = false;
      return;
    }
    if (r.recoverAsked) {
      r.recoverAsked = false;
      if (state.limp) _getUp(owner, r, c, instance, state);
    }
    state.seconds += dt;
    if (state.limp) {
      final w = r.blendIn <= 0
          ? 1.0
          : (state.seconds / r.blendIn).clamp(0.0, 1.0);
      _fromBodies(instance, _spaceOf(owner, c), state);
      instance.pose.blendTo(state.pose, w);
    } else {
      final w = r.getUpSeconds <= 0 ? 0.0 : 1 - state.seconds / r.getUpSeconds;
      if (w <= 0) {
        _live.remove(r);
        return;
      }
      instance.pose.blendTo(state.pose, w);
    }
    worldOf2D(instance.pose, instance.world);
  }

  /// Lets go of the bodies of skeletons that left (or lost their ragdoll).
  void sweep() {
    final gone = [
      for (final MapEntry(key: r, value: s) in _live.entries)
        if (!s.owner.isAlive || s.owner.getComponent<Ragdoll2DComponent>() != r)
          r,
    ];
    for (final r in gone) {
      _tearDown(_live.remove(r)!);
      r.limpNow = false;
    }
  }

  /// Lets go of every body.
  void dispose() {
    for (final s in _live.values) {
      _tearDown(s);
    }
    _live.clear();
  }

  Skeleton2DSpace _spaceOf(Entity owner, Skeleton2DComponent c) {
    owner.getComponent<TransformComponent>()!.localToWorldInto(_m);
    return Skeleton2DSpace(_m.storage, c);
  }

  _Ragdoll? _start(
    Entity owner,
    Ragdoll2DComponent r,
    Skeleton2DComponent c,
    Skeleton2DInstance instance,
    double dt,
    ({Offset impulse, String bone}) asked,
  ) {
    final system = world.getSystem<Physics2DSystem>();
    if (system == null) {
      if (!_said) {
        _said = true;
        debugPrint('Ragdoll2DComponent: going limp needs 2-D physics.');
      }
      return null;
    }
    final physics = system.physics;
    final data = instance.data;
    final named = {for (final n in r.bones) data.boneIndex(n)}..remove(-1);
    final chosen = [
      for (var b = 0; b < data.boneCount; b++)
        if (data.file.bones[b].length > 0 &&
            (named.isEmpty || named.contains(b)))
          b,
    ];
    if (chosen.isEmpty) return null;
    final space = _spaceOf(owner, c);
    final now = instance.world, before = instance.previousWorld;
    var total = 0.0;
    for (final b in chosen) {
      total += data.file.bones[b].length;
    }
    final group = -(1 + _groups++ % 30000);
    final category = 1 << PhysicsLayers.clampLayer(r.layer);
    final mask =
        world.context.physicsLayers.maskOf(r.layer) & PhysicsLayers.all;
    final parts = <_Part>[];
    for (final b in chosen) {
      final length = data.file.bones[b].length;
      (Offset, Offset) ends(Float64List w) => (
        space.toWorld(w[b * 6 + 4], w[b * 6 + 5]),
        space.toWorld(
          w[b * 6 + 4] + w[b * 6] * length,
          w[b * 6 + 5] + w[b * 6 + 2] * length,
        ),
      );
      final (o, e) = ends(now);
      final (o0, e0) = ends(before);
      final long = (e - o).distance;
      if (long < 1e-6) continue;
      final radius = r.radius * space.fy.abs();
      final core = math.max(long / 2 - radius, 1e-3);
      final shape = Capsule2DShape(
        center1: Offset(-core, 0),
        center2: Offset(core, 0),
        radius: radius,
      );
      final mass = r.mass * length / total;
      final mid = (o + e) / 2;
      final body = Physics2DBody(
        position: Vector2(mid.dx, mid.dy),
        shape: shape,
        mass: mass,
        inertia: Collider2DGeometry.inertiaOf(shape, mass),
        angle: math.atan2(e.dy - o.dy, e.dx - o.dx),
        friction: r.friction,
        restitution: 0,
        categoryBits: category,
        maskBits: mask,
        groupIndex: group,
      );
      if (dt > 0) {
        final v = (mid - (o0 + e0) / 2) / dt;
        body.velocity.setValues(v.dx, v.dy);
      }
      physics.addBody(body);
      parts.add(_Part(b, body, long));
    }
    if (parts.isEmpty) return null;
    // Hinges where each meets the nearest body above it — or, with none
    // above (a leg and a body both off a hips bone of no length), the first
    // body's: it holds together.
    final byBone = {for (final p in parts) p.bone: p};
    final joints = <Joint2D>[];
    final limit = r.limitDegrees.abs() * math.pi / 180;
    for (final part in parts) {
      var up = data.parents[part.bone];
      while (up >= 0 && !byBone.containsKey(up)) {
        up = data.parents[up];
      }
      if (up < 0 && identical(part, parts.first)) continue;
      part.free = false;
      final b = part.bone;
      final at = space.toWorld(now[b * 6 + 4], now[b * 6 + 5]);
      final above = up < 0 ? parts.first : byBone[up]!;
      final joint = physics.addRevoluteJoint(above.body, part.body, at)
        ..setLimits(-limit, limit);
      joints.add(joint);
    }
    final hit = byBone[data.boneIndex(asked.bone)] ?? parts.first;
    if (asked.impulse != Offset.zero) {
      physics.applyLinearImpulse(hit.body, asked.impulse.dx, asked.impulse.dy);
    }
    // Its own body (a character's) rests while it lies.
    final own = system.bodyOf(owner);
    if (own != null) physics.setBodyActive(own, false);
    r.limpNow = true;
    return _Ragdoll(
      owner,
      physics,
      parts,
      joints,
      own,
      Pose2D(data),
      Float64List(data.boneCount * 6),
    );
  }

  /// [state]'s pose, from its bodies: each body's bone turned to lie along
  /// it; the skeleton moved (its root bone) so the first body's bone starts
  /// where that body is — the bones between, hips of no length, along.
  void _fromBodies(
    Skeleton2DInstance instance,
    Skeleton2DSpace space,
    _Ragdoll state,
  ) {
    final data = instance.data;
    const n = Bone2DChannel.count;
    final pose = state.pose..setFrom(instance.pose);
    final bones = state.world;
    worldOf2D(pose, bones);
    for (final part in state.parts) {
      final p = part.body.position, a = part.body.angle;
      final hx = math.cos(a) * part.length / 2;
      final hy = math.sin(a) * part.length / 2;
      final o = space.toSkeleton(p.x - hx, p.y - hy);
      final e = space.toSkeleton(p.x + hx, p.y + hy);
      final b = part.bone;
      final want = math.atan2(e.dy - o.dy, e.dx - o.dx) * 180 / math.pi;
      var turn = (want - boneAngle2D(bones, b)) % 360;
      if (turn > 180) turn -= 360;
      pose.bones[b * n + Bone2DChannel.rotation] += turn;
      if (part.free) {
        // A root bone's place is in the skeleton's own space.
        var top = b;
        while (data.parents[top] >= 0) {
          top = data.parents[top];
        }
        pose.bones[top * n + Bone2DChannel.x] += o.dx - bones[b * 6 + 4];
        pose.bones[top * n + Bone2DChannel.y] += o.dy - bones[b * 6 + 5];
      }
      worldOf2D(pose, bones);
    }
  }

  void _getUp(
    Entity owner,
    Ragdoll2DComponent r,
    Skeleton2DComponent c,
    Skeleton2DInstance instance,
    _Ragdoll state,
  ) {
    // The entity moves along to where the body lies.
    final top = state.parts.first;
    final a = top.body.angle;
    final lying = Offset(
      top.body.position.x - math.cos(a) * top.length / 2,
      top.body.position.y - math.sin(a) * top.length / 2,
    );
    final b = top.bone;
    final standing = _spaceOf(
      owner,
      c,
    ).toWorld(instance.world[b * 6 + 4], instance.world[b * 6 + 5]);
    final dx = lying.dx - standing.dx;
    final transform = owner.getComponent<TransformComponent>()!;
    transform.position.x += dx;
    transform.settlePrevious();
    // What it gets up from: the pose it lies in, seen from there.
    _fromBodies(instance, _spaceOf(owner, c), state);
    final own = state.own;
    _tearDown(state);
    if (own != null) {
      state.physics
        ..setBodyTransform(own, own.position.x + dx, own.position.y)
        ..setBodyActive(own, true);
      own.velocity.setValues(0, 0);
    }
    if (r.recoverTrigger.isNotEmpty) {
      owner.getComponent<AnimatorComponent>()?.setTrigger(r.recoverTrigger);
    }
    state
      ..limp = false
      ..seconds = 0;
    r.limpNow = false;
  }

  void _tearDown(_Ragdoll state) {
    for (final j in state.joints) {
      state.physics.removeJoint(j);
    }
    for (final p in state.parts) {
      state.physics.removeBody(p.body);
    }
    state.joints.clear();
    if (state.limp && state.own != null && state.owner.isAlive) {
      state.physics.setBodyActive(state.own!, true);
    }
  }
}

/// A limp (or getting up) skeleton: its bodies and hinges, and the pose
/// they make.
final class _Ragdoll {
  _Ragdoll(
    this.owner,
    this.physics,
    this.parts,
    this.joints,
    this.own,
    this.pose,
    this.world,
  );

  final Entity owner;
  final Physics2DEngine physics;
  final List<_Part> parts;
  final List<Joint2D> joints;
  final Physics2DBody? own;

  /// The pose the bodies make (limp), or the one it gets up from.
  final Pose2D pose;

  /// [pose]'s bones' world transforms, worked out as it is made.
  final Float64List world;

  bool limp = true;
  double seconds = 0;
}

/// One bone's body.
final class _Part {
  _Part(this.bone, this.body, this.length);

  final int bone;
  final Physics2DBody body;

  /// The bone's length in the world.
  final double length;

  /// Whether no hinge holds it to a body above (it is placed, too).
  bool free = true;
}
