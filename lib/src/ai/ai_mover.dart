/// How AI characters get about.
library;

import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Quaternion, Vector3;
import 'package:meta/meta.dart' show mustCallSuper;

import '../ecs/ecs.dart';
import '../foundation/dimensions.dart';
import '../physics/physics_context.dart';

/// How a character is getting on with where it was sent.
enum AiMoveState {
  /// It was sent nowhere.
  idle,

  /// On its way.
  moving,

  /// There.
  arrived,

  /// It cannot get there.
  blocked,
}

/// Moves AI characters where their behaviour trees send them.
///
/// The engine's own ([StraightMover]) goes straight there. A kit with a
/// navmesh, or a game with its own way of moving, adds one:
/// `world.context.ai.movers.add(...)`; the last added that
/// [moves] an entity is asked first.
abstract class AiMover {
  final Expando<_Facing> _facing = Expando();

  /// Whether it is the one for [entity].
  bool moves(World world, Entity entity);

  /// Sends [entity] to [to], to [within] of it, at [speed] (its own when
  /// null). Called again as the place moves.
  void moveTo(
    World world,
    Entity entity,
    Vector3 to, {
    double? speed,
    double within = 0.5,
  });

  /// Stops [entity] where it is.
  void stop(World world, Entity entity);

  /// How [entity] is getting on.
  AiMoveState stateOf(World world, Entity entity);

  /// A place [entity] could go, within [radius] of [centre]; null when it
  /// finds none.
  Vector3? randomPlace(
    World world,
    Vector3 centre,
    double radius,
    math.Random random,
  );

  /// Has [entity] turn to face [to], [speed] radians a second, and go on
  /// facing it, on its way or not, until [stopFacing]. Called again as the
  /// place moves.
  void face(World world, Entity entity, Vector3 to, {double speed = 6}) =>
      (_facing[entity] ??= _Facing())
        ..to.setFrom(to)
        ..speed = speed;

  /// Lets [entity] face where it goes again.
  @mustCallSuper
  void stopFacing(World world, Entity entity) => _facing[entity] = null;

  /// Whether [entity] was told to [face] something.
  bool isFacing(Entity entity) => _facing[entity] != null;

  /// Turns [entity] to face [to] at once, [most] radians at most; whether it
  /// does.
  bool turn(World world, Entity entity, Vector3 to, double most) =>
      AiFacing.turn(world, entity, to, most);

  /// Whether [entity] faces [to], give or take [within] radians.
  bool isTurnedTo(
    World world,
    Entity entity,
    Vector3 to, {
    double within = 0.05,
  }) {
    final at = entity.getComponent<TransformComponent>()?.position;
    if (at == null) return true;
    final dx = to.x - at.x;
    final dy = world.sceneMode == SceneMode.threeD ? 0.0 : to.y - at.y;
    final dz = world.sceneMode == SceneMode.threeD ? to.z - at.z : 0.0;
    final far = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (far < 1e-4) return true;
    final faces = Vector3.zero();
    directionOf(world, entity, faces);
    final along = (faces.x * dx + faces.y * dy + faces.z * dz) / far;
    return along >= math.cos(within);
  }

  /// Puts the way [entity] faces in [out].
  void directionOf(World world, Entity entity, Vector3 out) {
    final t = entity.getComponent<TransformComponent>();
    if (t != null) AiFacing.directionOf(world, t, out);
  }

  /// Goes on with [entity]'s way and its turning, each fixed step.
  @mustCallSuper
  void step(World world, Entity entity, double deltaTime) {
    final facing = _facing[entity];
    if (facing != null)
      turn(world, entity, facing.to, facing.speed * deltaTime);
  }

  /// The world moved back by [by]: where [entity] goes and looks, with it.
  @mustCallSuper
  void shiftOrigin(Entity entity, Vector3 by) => _facing[entity]?.to.sub(by);
}

final class _Facing {
  final Vector3 to = Vector3.zero();
  double speed = 6;
}

/// Which way characters face: along their angle in 2-D (0 is to the right,
/// and a mirrored one looks the other way), along -Z in 3-D.
abstract final class AiFacing {
  static bool _flat(World world) => world.sceneMode != SceneMode.threeD;

  /// Puts the way [transform] faces in [out], along the ground in 3-D.
  static void directionOf(
    World world,
    TransformComponent transform,
    Vector3 out,
  ) {
    if (_flat(world)) {
      final side = transform.scale.x < 0 ? -1.0 : 1.0;
      out.setValues(
        math.cos(transform.angle) * side,
        math.sin(transform.angle) * side,
        0,
      );
      return;
    }
    final q = Quaternion.identity();
    transform.rotationInto(q);
    // -Z, turned by q.
    out.setValues(
      -2 * (q.x * q.z + q.w * q.y),
      0,
      -(1 - 2 * (q.x * q.x + q.y * q.y)),
    );
    final length = out.length;
    if (length < 1e-6) {
      out.setValues(0, 0, -1);
    } else {
      out.scale(1 / length);
    }
  }

  /// Turns [entity] towards [to], [most] radians at most; whether it now
  /// faces it (or stands there).
  static bool turn(World world, Entity entity, Vector3 to, double most) {
    final t = entity.getComponent<TransformComponent>();
    if (t == null) return true;
    final dx = to.x - t.position.x;
    if (_flat(world)) {
      final dy = to.y - t.position.y;
      if (dx * dx + dy * dy < 1e-9) return true;
      final want = math.atan2(dy, dx) + (t.scale.x < 0 ? math.pi : 0);
      final left = _between(t.angle, want);
      t.angle += left.abs() <= most ? left : most * left.sign;
      return left.abs() <= most;
    }
    final dz = to.z - t.position.z;
    if (dx * dx + dz * dz < 1e-9) return true;
    final forward = Vector3.zero();
    directionOf(world, t, forward);
    final now = math.atan2(forward.x, forward.z), want = math.atan2(dx, dz);
    final left = _between(now, want);
    final turned = now + (left.abs() <= most ? left : most * left.sign);
    t.setRotation(
      Quaternion.identity()..setAxisAngle(0, 1, 0, turned + math.pi),
    );
    return left.abs() <= most;
  }

  /// From one angle to another, the short way round.
  static double _between(double from, double to) =>
      (to - from + math.pi) % (2 * math.pi) - math.pi;
}

final class _Way {
  final Vector3 to = Vector3.zero();
  double speed = 0, within = 0.5;
  AiMoveState state = AiMoveState.idle;
  double best = double.infinity, stuck = 0;
}

/// Goes straight there: with the entity's [CharacterBody3DComponent] or
/// [VelocityComponent] when it has one, else by moving it. Knows nothing of
/// walls: it is [AiMoveState.blocked] once it got no nearer for two
/// seconds.
class StraightMover extends AiMover {
  /// Goes at [speed] where a tree says none.
  StraightMover({this.speed = 3, this.speed2D = 100, this.turnSpeed = 8});

  /// Units a second in a 3-D scene.
  double speed;

  /// Pixels a second in a 2-D scene.
  double speed2D;

  /// Radians a second it turns to where it goes, in a 3-D scene; 0 leaves
  /// that to the game.
  double turnSpeed;

  final Expando<_Way> _ways = Expando();

  @override
  bool moves(World world, Entity entity) => true;

  @override
  void moveTo(
    World world,
    Entity entity,
    Vector3 to, {
    double? speed,
    double within = 0.5,
  }) {
    final own = world.sceneMode == SceneMode.threeD ? this.speed : speed2D;
    (_ways[entity] ??= _Way())
      ..to.setFrom(to)
      ..speed = speed ?? own
      ..within = within
      ..best = double.infinity
      ..stuck = 0
      ..state = AiMoveState.moving;
  }

  @override
  void stop(World world, Entity entity) {
    final way = _ways[entity];
    if (way == null || way.state == AiMoveState.idle) return;
    way.state = AiMoveState.idle;
    _push(entity, 0, 0, 0);
  }

  @override
  AiMoveState stateOf(World world, Entity entity) =>
      _ways[entity]?.state ?? AiMoveState.idle;

  @override
  Vector3? randomPlace(
    World world,
    Vector3 centre,
    double radius,
    math.Random random,
  ) {
    final angle = random.nextDouble() * 2 * math.pi;
    final far = radius * math.sqrt(random.nextDouble());
    final a = math.cos(angle) * far, b = math.sin(angle) * far;
    return world.sceneMode == SceneMode.threeD
        ? Vector3(centre.x + a, centre.y, centre.z + b)
        : Vector3(centre.x + a, centre.y + b, centre.z);
  }

  /// Sets what moves [entity]; false when it has nothing that does.
  bool _push(Entity entity, double x, double y, double z) {
    final physics = entity.world?.context.physics3DAccess;
    if (physics?.walk(entity, x, z) ?? false) return true;
    final velocity = entity.getComponent<VelocityComponent>();
    if (velocity == null) return false;
    velocity.velocity.setValues(x, y, z);
    return true;
  }

  @override
  void step(World world, Entity entity, double deltaTime) {
    super.step(world, entity, deltaTime);
    final way = _ways[entity];
    if (way == null || way.state != AiMoveState.moving) return;
    final t = entity.getComponent<TransformComponent>();
    if (t == null) return;
    final deep = world.sceneMode == SceneMode.threeD;
    final dx = way.to.x - t.position.x;
    final dy = deep ? 0.0 : way.to.y - t.position.y;
    final dz = deep ? way.to.z - t.position.z : 0.0;
    final far = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (far <= math.max(way.within, 1e-3)) {
      way.state = AiMoveState.arrived;
      _push(entity, 0, 0, 0);
      return;
    }
    if (far < way.best - way.speed * 0.02) {
      way
        ..best = far
        ..stuck = 0;
    } else {
      way.stuck += deltaTime;
      if (way.stuck > 2) {
        way.state = AiMoveState.blocked;
        _push(entity, 0, 0, 0);
        return;
      }
    }
    // Not past it in one step.
    final pace = math.min(way.speed, far / deltaTime);
    final vx = dx / far * pace, vy = dy / far * pace, vz = dz / far * pace;
    if (deep && turnSpeed > 0 && !isFacing(entity)) {
      turn(world, entity, way.to, turnSpeed * deltaTime);
    }
    if (_push(entity, vx, vy, vz)) return;
    t.capturePrevious();
    t.position
      ..x += vx * deltaTime
      ..y += vy * deltaTime
      ..z += vz * deltaTime;
  }

  @override
  void shiftOrigin(Entity entity, Vector3 by) {
    super.shiftOrigin(entity, by);
    _ways[entity]?.to.sub(by);
  }
}
