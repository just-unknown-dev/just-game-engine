/// Gameplay IK and springs on 2-D skeletons, run each step after the clips
/// and the file's own IK.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:just_dart/just_dart.dart' show Matrix4;

import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show AnimatorParameter;

import '../animation/animator_component.dart';
import '../ecs/ecs.dart';
import '../physics/physics_2d/physics_2d_system.dart';
import 'ik_2d.dart';
import 'ik_2d_components.dart';
import 'skeleton_2d_component.dart';
import 'skeleton_2d_data.dart';
import 'skeleton_2d_space.dart';
import 'spring_bones_2d_component.dart';

/// Finds each 2-D skeleton's IK and spring components — on its own entity
/// or on entities below it (one job a component: two hands, two
/// entities) — and runs them on its pose: by `order`, springs last.
final class PoseModifiers2D {
  /// Modifiers in [world].
  PoseModifiers2D(this.world);

  /// Where the skeletons are.
  final World world;

  final Map<Entity, List<(Entity, Component)>> _byOwner = {};
  final Expando<_Springs> _springs = Expando('springs2D');
  final Matrix4 _m = Matrix4.identity();

  static const List<Type> _types = [
    TwoBoneIK2DComponent,
    ChainIK2DComponent,
    LookAt2DComponent,
    FootPlacement2DComponent,
    SpringBones2DComponent,
  ];

  /// Finds every modifier's skeleton again: once a step, before [apply].
  void gather() {
    _byOwner.clear();
    for (final type in _types) {
      for (final archetype in world.queryArchetypes([type])) {
        final column = archetype.getColumn(type)!;
        for (var row = 0; row < archetype.length; row++) {
          final holder = archetype.entityAt(row);
          if (!holder.isActiveInHierarchy) continue;
          final owner = _ownerOf(holder);
          if (owner == null) continue;
          (_byOwner[owner] ??= []).add((holder, column[row]));
        }
      }
    }
  }

  /// The entity with the skeleton [holder]'s modifier poses: [holder]'s
  /// own, or the nearest above it.
  Entity? _ownerOf(Entity holder) {
    Entity? at = holder;
    for (var depth = 0; at != null && depth < 64; depth++) {
      if (at.getComponent<Skeleton2DComponent>() != null) return at;
      final parent = at.getComponent<ParentComponent>()?.parentId;
      at = parent == null ? null : world.getEntity(parent);
    }
    return null;
  }

  /// Whether [owner]'s skeleton has modifiers.
  bool has(Entity owner) => _byOwner.containsKey(owner);

  /// Runs [owner]'s modifiers on [instance]'s pose (its world worked out
  /// again after each), [dt] seconds into the step.
  void apply(
    Entity owner,
    Skeleton2DComponent c,
    Skeleton2DInstance instance,
    double dt,
  ) {
    final jobs = _byOwner[owner];
    if (jobs == null) return;
    final transform = owner.getComponent<TransformComponent>();
    if (transform == null) return;
    transform.localToWorldInto(_m);
    final space = Skeleton2DSpace(_m.storage, c);
    final params = owner.getComponent<AnimatorComponent>()?.parameters;
    final pose = instance.pose;
    final bones = instance.world;
    worldOf2D(pose, bones);
    final ordered = [
      for (final job in jobs)
        if (job.$2 is! SpringBones2DComponent) job,
    ]..sort((a, b) => _orderOf(a.$2).compareTo(_orderOf(b.$2)));
    for (final (holder, component) in ordered) {
      switch (component) {
        case final TwoBoneIK2DComponent k:
          final w = _weight(k.weight, k.weightParam, params);
          final tip = instance.data.boneIndex(k.bone);
          if (w <= 0 || tip < 0) continue;
          final parent = instance.data.parents[tip];
          final goal = _goal(k.target, holder, space);
          if (goal == null) continue;
          if (parent < 0) {
            aimBone2D(pose, bones, tip, goal.dx, goal.dy, w);
          } else {
            twoBoneIk2D(
              pose,
              bones,
              parent,
              tip,
              goal.dx,
              goal.dy,
              k.bendPositive,
              w,
            );
          }
          worldOf2D(pose, bones);
        case final ChainIK2DComponent k:
          final w = _weight(k.weight, k.weightParam, params);
          final chain = _chain(instance.data, k.rootBone, k.tipBone);
          final goal = _goal(k.target, holder, space);
          if (w <= 0 || chain == null || goal == null) continue;
          ccdIk2D(
            pose,
            bones,
            chain,
            goal.dx,
            goal.dy,
            iterations: k.iterations,
            mix: w,
          );
        case final LookAt2DComponent k:
          final w = _weight(k.weight, k.weightParam, params);
          final goal = _goal(k.target, holder, space);
          if (w <= 0 || goal == null) continue;
          _look(instance.data, pose, bones, k, goal, w);
        case final FootPlacement2DComponent k:
          final w = _weight(k.weight, k.weightParam, params);
          if (w <= 0) continue;
          _feet(owner, instance.data, pose, bones, k, space, w);
      }
    }
    for (final (_, component) in jobs) {
      if (component is SpringBones2DComponent && component.weight > 0) {
        _spring(instance, component, space, dt);
      }
    }
  }

  static int _orderOf(Component c) => switch (c) {
    final TwoBoneIK2DComponent k => k.order,
    final ChainIK2DComponent k => k.order,
    final LookAt2DComponent k => k.order,
    final FootPlacement2DComponent k => k.order,
    _ => 0,
  };

  static double _weight(
    double weight,
    String param,
    Map<String, Object>? params,
  ) {
    if (param.isEmpty || params == null) return weight.clamp(0.0, 1.0);
    return AnimatorParameter.asNumber(params[param]).clamp(0.0, 1.0);
  }

  /// Where [target] (for [holder]) is, in the skeleton; null for nowhere.
  Offset? _goal(EntityTarget target, Entity holder, Skeleton2DSpace space) {
    if (target.isNone) return null;
    final goal = target.resolve(world, holder);
    final t = goal?.getComponent<TransformComponent>();
    if (t == null) return null;
    t.localToWorldInto(_goalMatrix);
    final s = _goalMatrix.storage;
    return space.toSkeleton(s[12], s[13]);
  }

  final Matrix4 _goalMatrix = Matrix4.identity();

  /// [root] down to [tip], root first; null when [root] is not above (or)
  /// [tip].
  static List<int>? _chain(Skeleton2DData data, String root, String tip) {
    final r = data.boneIndex(root), t = data.boneIndex(tip);
    if (r < 0 || t < 0) return null;
    final out = <int>[];
    for (var b = t; b >= 0; b = data.parents[b]) {
      out.add(b);
      if (b == r) return out.reversed.toList();
    }
    return null;
  }

  static void _look(
    Skeleton2DData data,
    Pose2D pose,
    Float64List bones,
    LookAt2DComponent k,
    Offset goal,
    double weight,
  ) {
    final chain = [
      for (final name in k.bones)
        if (data.boneIndex(name) case final b when b >= 0) b,
    ];
    if (chain.isEmpty) return;
    final last = chain.last;
    final want = math.atan2(
      goal.dy - bones[last * 6 + 5],
      goal.dx - bones[last * 6 + 4],
    );
    var turn = (want * 180 / math.pi - boneAngle2D(bones, last)) % 360;
    if (turn > 180) turn -= 360;
    turn = turn.clamp(-k.clampDegrees, k.clampDegrees) * weight;
    // The first bone least, the last most: 1, 2, … n shares.
    final shares = chain.length * (chain.length + 1) / 2;
    for (var i = 0; i < chain.length; i++) {
      pose.bones[chain[i] * Bone2DChannel.count + Bone2DChannel.rotation] +=
          turn * (i + 1) / shares;
    }
    worldOf2D(pose, bones);
  }

  void _feet(
    Entity owner,
    Skeleton2DData data,
    Pose2D pose,
    Float64List bones,
    FootPlacement2DComponent k,
    Skeleton2DSpace space,
    double weight,
  ) {
    final queries = world.getSystem<Physics2DSystem>()?.queries;
    if (queries == null) return;
    final goals = <(int, Offset)>[];
    var drop = 0.0;
    for (final name in k.feet) {
      final foot = data.boneIndex(name);
      if (foot < 0 || data.parents[foot] < 0) continue;
      final length = data.file.bones[foot].length;
      final tip = space.toWorld(
        bones[foot * 6 + 4] + bones[foot * 6] * length,
        bones[foot * 6 + 5] + bones[foot * 6 + 2] * length,
      );
      final from = tip - Offset(0, k.probeUp);
      final hit = queries.raycast(
        from,
        const Offset(0, 1),
        maxDistance: k.probeUp + k.probeDown,
        layerMask: k.layerMask,
        ignore: owner,
      );
      if (hit == null) continue;
      final rest = Offset(tip.dx, hit.point.dy - k.footHeight);
      drop = math.max(drop, rest.dy - tip.dy);
      goals.add((foot, rest));
    }
    if (goals.isEmpty) return;
    final hips = data.boneIndex(k.hips);
    final down = drop.clamp(0.0, k.maxDrop) * weight;
    if (hips >= 0 && down > 0) {
      // Down in the world, into the hips' parent's space.
      final s = space.directionToSkeleton(0, down);
      final parent = data.parents[hips];
      var lx = s.dx, ly = s.dy;
      if (parent >= 0) {
        final a = bones[parent * 6], b = bones[parent * 6 + 1];
        final c = bones[parent * 6 + 2], d = bones[parent * 6 + 3];
        final det = a * d - b * c;
        if (det.abs() > 1e-12) {
          lx = (d * s.dx - b * s.dy) / det;
          ly = (-c * s.dx + a * s.dy) / det;
        }
      }
      pose.bones[hips * Bone2DChannel.count + Bone2DChannel.x] += lx;
      pose.bones[hips * Bone2DChannel.count + Bone2DChannel.y] += ly;
      worldOf2D(pose, bones);
    }
    for (final (foot, rest) in goals) {
      final goal = space.toSkeleton(rest.dx, rest.dy);
      twoBoneIk2D(
        pose,
        bones,
        data.parents[foot],
        foot,
        goal.dx,
        goal.dy,
        k.bendPositive,
        weight,
      );
      worldOf2D(pose, bones);
    }
  }

  void _spring(
    Skeleton2DInstance instance,
    SpringBones2DComponent k,
    Skeleton2DSpace space,
    double dt,
  ) {
    final data = instance.data;
    final pose = instance.pose;
    final bones = instance.world;
    final state = _springs[instance] ??= _Springs();
    final origin = space.toWorld(0, 0);
    final moved = state.started
        ? (origin - state.origin).distance > k.resetDistance
        : true;
    state
      ..started = true
      ..origin = origin;
    for (final start in k.chains) {
      var b = data.boneIndex(start);
      while (b >= 0) {
        final length = data.file.bones[b].length;
        if (length > 0) {
          // Where the clips (and the bones above, swung) put its tip.
          final o = space.toWorld(bones[b * 6 + 4], bones[b * 6 + 5]);
          final a = space.toWorld(
            bones[b * 6 + 4] + bones[b * 6] * length,
            bones[b * 6 + 5] + bones[b * 6 + 2] * length,
          );
          final tip = state.tips[b];
          if (tip == null || moved) {
            state.tips[b] = Float64List.fromList([a.dx, a.dy, a.dx, a.dy]);
          } else {
            final vx = (tip[0] - tip[2]) * (1 - k.drag.clamp(0.0, 1.0));
            final vy = (tip[1] - tip[3]) * (1 - k.drag.clamp(0.0, 1.0));
            final stiff = k.stiffness.clamp(0.0, 1.0);
            var nx = tip[0] + vx + (a.dx - tip[0]) * stiff;
            var ny =
                tip[1] + vy + (a.dy - tip[1]) * stiff + k.gravity * dt * dt;
            // Kept its length from the bone's origin.
            final dx = nx - o.dx, dy = ny - o.dy;
            final d = math.sqrt(dx * dx + dy * dy);
            final reach = (a - o).distance;
            if (d > 1e-9) {
              nx = o.dx + dx / d * reach;
              ny = o.dy + dy / d * reach;
            }
            tip
              ..[2] = tip[0]
              ..[3] = tip[1]
              ..[0] = nx
              ..[1] = ny;
            // Turned toward it, in the skeleton.
            final at = space.toSkeleton(nx, ny);
            final want = math.atan2(
              at.dy - bones[b * 6 + 5],
              at.dx - bones[b * 6 + 4],
            );
            var turn = (want * 180 / math.pi - boneAngle2D(bones, b)) % 360;
            if (turn > 180) turn -= 360;
            pose.bones[b * Bone2DChannel.count + Bone2DChannel.rotation] +=
                turn * k.weight.clamp(0.0, 1.0);
            worldOf2D(pose, bones);
          }
        }
        b = _onlyChild(data, b);
      }
    }
  }

  /// [bone]'s child when it has one only; -1 else.
  static int _onlyChild(Skeleton2DData data, int bone) {
    var found = -1;
    for (var i = bone + 1; i < data.boneCount; i++) {
      if (data.parents[i] != bone) continue;
      if (found >= 0) return -1;
      found = i;
    }
    return found;
  }
}

/// A skeleton's springs between steps: each bone's tip now and before, in
/// the world.
final class _Springs {
  bool started = false;
  Offset origin = Offset.zero;
  final Map<int, Float64List> tips = {};
}
