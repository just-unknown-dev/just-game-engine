/// What tells a 3-D entity that moves from one that stays put, for marks
/// laid on it (decals) that must ride along.
library;

import 'engine_context.dart';
import 'world.dart';

/// Whether an entity's 3-D body moves: a dynamic or kinematic body does, a
/// static one doesn't. 3-D physics registers one
/// ([ContextMovingBodies3D.movingBodies3D]); without it, only animated models
/// are taken to move.
abstract interface class MovingBodies3D {
  /// Whether [entity]'s own body moves.
  bool moves(Entity entity);
}

/// An engine's moving-body test, on its [EngineContext].
extension ContextMovingBodies3D on EngineContext {
  /// What tells a moving 3-D body from one that stays put; null without
  /// 3-D physics.
  MovingBodies3D? get movingBodies3D => slot(_key, _Bodies.new).bodies;

  set movingBodies3D(MovingBodies3D? bodies) =>
      slot(_key, _Bodies.new).bodies = bodies;
}

final class _Bodies {
  MovingBodies3D? bodies;
}

final Object _key = Object();
