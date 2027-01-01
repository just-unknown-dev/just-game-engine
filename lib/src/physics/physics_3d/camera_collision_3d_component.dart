import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:just_dart/just_dart.dart';

import '../../camera/camera_rig_3d_components.dart';
import '../../ecs/ecs.dart';
import '../../camera/camera_stage.dart';
import '../../camera/camera_state.dart';
import 'physics_3d_queries.dart';
import 'physics_3d_system.dart';

/// Keeps a virtual camera out of walls: on the same entity as an
/// `OrbitFollowComponent` (or any body stage), it pulls the camera in
/// towards its target when something solid is between them, and eases it
/// back out once the way is clear.
///
/// A wall brings it in at once, the corner of one over a moment. What only
/// passes between — a car, a person, anything whose body moves, or a lamp
/// post the view turns past — does not move it unless it stays there for
/// [patience] seconds; then the camera comes in over [easeIn].
class CameraCollision3DComponent extends Component {
  /// Collision for a camera.
  CameraCollision3DComponent({
    this.radius = 0.2,
    this.minDistance = 0.3,
    this.recover = 0.35,
    this.patience = 0.35,
    this.easeIn = 0.5,
    this.layerMask = 0xFFFF,
    Vector3? offset,
  }) : offset = offset ?? Vector3(0, -1.5, 0);

  /// How thick the camera is, in metres: it keeps this far from a wall.
  double radius;

  /// The nearest it comes to the point it looks from.
  double minDistance;

  /// Seconds to ease back out once clear: about how long most of the way
  /// takes, starting and ending gently.
  double recover;

  /// How long, in seconds, something that moves or is thin stays in the way
  /// before the camera comes in for it: a car driving through the shot
  /// leaves it where it is, one stopped there does not. 0 for at once.
  double patience;

  /// Seconds to ease in for something that moves or is thin. A wall brings
  /// the camera in at once: past it there is nothing to see.
  double easeIn;

  /// The physics layers that block it.
  int layerMask;

  /// Where it looks from, from the target, when the camera has no orbit
  /// pivot to say (-Y is up).
  Vector3 offset;
}

/// Finalizes a [CameraCollision3DComponent] camera: a sphere cast from the point
/// the camera circles to where the body stage put it, the target's own
/// body ignored. Registered by `Physics3D`.
class CameraCollision3DStage extends CameraStage<CameraCollision3DComponent> {
  /// Stateless; one serves every camera.
  const CameraCollision3DStage();

  @override
  CameraStagePhase get phase => CameraStagePhase.finalize;

  @override
  CameraState apply(
    CameraStageContext context,
    CameraCollision3DComponent collision,
    CameraState state,
    double dt,
  ) {
    final target = context.targetPosition3;
    final system = context.world.getSystem<Physics3DSystem>();
    if (target == null || system == null) return state;
    final pivot =
        context.entity.getComponent<OrbitFollowComponent>()?.pivot ??
        collision.offset;
    final from = Vector3(
      target.x + pivot.x,
      target.y + pivot.y,
      target.z + pivot.z,
    );
    final to = Vector3(state.position.dx, state.position.dy, state.z);
    final dir = to - from;
    final length = dir.length;
    if (length < 1e-6) return state;
    dir.scale(1 / length);

    final moves = context.world.context.movingBodies3D;
    var q = context.memory.extra[CameraCollision3DStage] as Physics3DQueries?;
    if (q == null || !identical(q.system, system)) {
      q = Physics3DQueries(system);
      context.memory.extra[CameraCollision3DStage] = q;
    }
    // How far in a wall holds it, the end of one would, and what passes.
    var wall = 0.0, corner = 0.0, passing = 0.0;
    for (final hit in q.sphereCastAll(
      from,
      collision.radius,
      dir,
      maxDistance: length,
      layerMask: collision.layerMask,
      ignore: context.target,
    )) {
      final pull =
          length -
          math.max(collision.minDistance, math.min(length, hit.distance));
      final sides = _moves(moves, hit)
          ? 2
          : _clearSides(q, collision, hit, from, dir, length, context, moves);
      if (sides == 2) {
        passing = math.max(passing, pull);
        continue;
      }
      if (sides == 1) {
        corner = pull;
      } else {
        wall = pull;
      }
      break; // what is behind it does not count
    }
    final held = math.max(wall, corner);

    // In at once for a wall, out gently. What eases is how far in it is
    // pulled, not its distance: the way from the point it looks from to
    // where the body stage put it lengthens by itself as the rig trails a
    // running target, and easing the distance after that pulled the camera
    // in with nothing in the way — and let it go at once when the way
    // shortened, a shake.
    final memory = context.memory.extra;
    const key = (CameraCollision3DStage, #pull);
    const speedKey = (CameraCollision3DStage, #speed);
    const waitedKey = (CameraCollision3DStage, #waited);
    final last = memory[key] as double?;
    final fresh = last == null || context.snap;
    // How long something passing has been in the way; it runs back down
    // once clear, so the next car of a queue finds the camera as it was.
    var waited = memory[waitedKey] as double? ?? 0;
    final blocked = passing > held;
    if (fresh) {
      waited = blocked ? collision.patience : 0;
    } else {
      waited = blocked
          ? math.min(collision.patience, waited + dt)
          : math.max(0, waited - dt);
    }
    memory[waitedKey] = waited;
    final wanted = blocked && waited >= collision.patience ? passing : held;
    var pull = wanted, speed = 0.0;
    if (!fresh) {
      final seconds = wanted <= last
          ? collision.recover
          : corner > last
          ? _cornerSeconds
          : collision.easeIn;
      (pull, speed) = _ease(
        last,
        memory[speedKey] as double? ?? 0,
        wanted,
        seconds,
        dt,
      );
      if (pull < wall) (pull, speed) = (wall, 0.0);
    }
    memory[key] = pull;
    memory[speedKey] = speed;
    if (pull <= 1e-9) return state;
    // Never nearer than its nearest, however much shorter the way got while
    // it eased back out.
    final distance = math.max(
      math.min(collision.minDistance, length),
      length - pull,
    );
    final at = from + dir * distance;
    return state.copyWith(position: Offset(at.x, at.y), z: at.z);
  }

  // [at], moving at [speed], a step of [dt] on its way to [to]: it starts and
  // stops gently (a critically damped spring), nine tenths of the way after
  // [seconds], and is the same at 30 and 144 frames a second.
  static (double at, double speed) _ease(
    double at,
    double speed,
    double to,
    double seconds,
    double dt,
  ) {
    if (seconds <= 0) return (to, 0);
    if (dt <= 0) return (at, speed);
    final rate = 3.89 / seconds;
    final gap = at - to;
    final step = (speed + rate * gap) * dt;
    final left = math.exp(-rate * dt);
    return (to + (gap + step) * left, (speed - rate * step) * left);
  }

  static bool _moves(MovingBodies3D? moves, Physics3DHit hit) {
    final entity = hit.entity;
    return entity != null && moves != null && moves.moves(entity);
  }

  // On how many sides of what [hit] is on the way is clear, [_aside] metres
  // over, of what stays put: 2 of a lamp post or a tree's trunk, 1 at the
  // end of a wall, none in front of one.
  static int _clearSides(
    Physics3DQueries q,
    CameraCollision3DComponent collision,
    Physics3DHit hit,
    Vector3 from,
    Vector3 dir,
    double length,
    CameraStageContext context,
    MovingBodies3D? moves,
  ) {
    // Level, and across the way it looks.
    final side = Vector3(-dir.z, 0, dir.x);
    if (side.normalize() == 0) return 0;
    // Only as far as it, and a little beyond.
    final reach = math.min(length, hit.distance + _aside);
    var clear = 0;
    for (final to in const [_aside, -_aside]) {
      final others = q.sphereCastAll(
        from + side * to,
        collision.radius,
        dir,
        maxDistance: reach,
        layerMask: collision.layerMask,
        ignore: context.target,
      );
      if (others.every((other) => _moves(moves, other))) clear++;
    }
    return clear;
  }

  static const double _aside = 0.6;

  // Seconds to come in for the end of a wall: by the time the view has
  // turned to the wall itself it is there, and it did not jump.
  static const double _cornerSeconds = 0.15;
}
