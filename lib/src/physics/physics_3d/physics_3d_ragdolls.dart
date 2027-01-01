import 'dart:typed_data';

import 'package:just_physics_engine/physics_3d.dart';

import '../../ecs/ecs.dart';
import 'physics_3d.dart';

/// Makes ragdolls in the 3-D physics world for characters that go limp:
/// each part a capsule, joined to its parent by a swing-twist joint.
/// Registered by `Physics3D` (`context.ragdolls3D`). A ragdoll goes with
/// its world: one made before a scene changed reads as dead after.
final class Physics3DRagdolls implements Ragdolls3D {
  /// Ragdolls in [physics]'s world.
  Physics3DRagdolls(this.physics);

  /// The physics they live in.
  final Physics3D physics;

  /// The ragdolls made, while they live: moved when the world's origin
  /// shifts.
  final Set<int> _made = {};

  final Body3DPoses _poses = Body3DPoses();

  /// The world moved back by [by]: every part of every ragdoll with it,
  /// moving as it was.
  void shiftOrigin(Vector3 by) {
    final w = _world;
    if (w == null) return;
    _made.removeWhere((r) => !w.isRagdoll(r));
    final position = Vector3.zero();
    final rotation = Quaternion.identity();
    for (final r in _made) {
      final parts = [for (var i = 0; i < w.ragdollPartCount(r); i++) w.ragdollBody(r, i)];
      w.readBodies(parts, _poses);
      for (var i = 0; i < parts.length; i++) {
        _poses
          ..positionInto(i, position)
          ..rotationInto(i, rotation);
        w.setBodyPose(parts[i], position..sub(by), rotation, wake: false);
      }
    }
  }

  /// Whether any ragdoll is moving: not lying asleep.
  bool get anyAwake {
    final w = _world;
    if (w == null) return false;
    for (final r in _made) {
      // One part awake, they all are: they are joined.
      if (w.isRagdoll(r) && w.isAwake(w.ragdollBody(r, 0))) return true;
    }
    return false;
  }

  Physics3DWorld? get _world =>
      physics.isStarted && physics.hasWorld ? physics.world : null;

  @override
  int create(
    Entity owner,
    List<RagdollPart3D> parts, {
    Float32List? velocities,
    int layer = 0,
    double friction = 0.6,
  }) {
    final w = _world;
    if (w == null || parts.isEmpty) return 0;
    final ragdoll = w.createRagdoll([
      for (final p in parts)
        Ragdoll3DPart(
          shape: Capsule3DShape(p.halfHeight, p.radius),
          parent: p.parent,
          position: p.middlePosition,
          rotation: p.middleRotation,
          mass: p.mass,
          pivot: p.pivot,
          twistAxis: p.twistAxis,
          planeAxis: p.planeAxis,
          normalHalfCone: p.normalHalfCone,
          planeHalfCone: p.planeHalfCone,
          twistMin: p.twistMin,
          twistMax: p.twistMax,
        ),
    ], Ragdoll3DSettings(layer: layer, friction: friction, userData: owner.id));
    if (ragdoll != 0) _made.add(ragdoll);
    if (ragdoll == 0) return 0;
    // Made with its joints in the middle of their limits, which the physics
    // takes them from; then where it starts, moving as the character was.
    final pose = Float32List(parts.length * 7);
    for (var i = 0; i < parts.length; i++) {
      final p = parts[i].position, r = parts[i].rotation;
      pose
        ..[i * 7] = p.x
        ..[i * 7 + 1] = p.y
        ..[i * 7 + 2] = p.z
        ..[i * 7 + 3] = r.x
        ..[i * 7 + 4] = r.y
        ..[i * 7 + 5] = r.z
        ..[i * 7 + 6] = r.w;
    }
    w.setRagdollPose(ragdoll, pose, velocities: velocities);
    return ragdoll;
  }

  @override
  void destroy(int ragdoll) {
    _made.remove(ragdoll);
    _world?.destroyRagdoll(ragdoll);
  }

  @override
  bool isAlive(int ragdoll) => _world?.isRagdoll(ragdoll) ?? false;

  @override
  bool read(int ragdoll, Float32List out) {
    final w = _world;
    if (w == null || !w.isRagdoll(ragdoll)) return false;
    return w.readRagdollPose(ragdoll, out) == w.ragdollPartCount(ragdoll);
  }

  @override
  void push(int ragdoll, int part, Vector3 impulse) =>
      _world?.addRagdollImpulse(ragdoll, part, impulse);
}
