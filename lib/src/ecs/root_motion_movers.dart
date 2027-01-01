/// What moves an entity by its clips' root motion, other than its
/// transform.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import 'engine_context.dart';
import 'world.dart';

/// Moves an entity by how far its clips' root travelled, in place of its
/// transform: a character body, given the travel as its velocity so it
/// still collides and falls. 3-D physics registers one for its character
/// bodies (`context.rootMotionMovers`).
abstract interface class RootMotionMover {
  /// Moves [entity] by [move] — world metres, the engine's axes — over
  /// [seconds]; up and down too when [vertical]. False, doing nothing,
  /// when [entity] is not one it moves.
  bool move(
    Entity entity,
    Vector3 move,
    double seconds, {
    required bool vertical,
  });
}

/// The [RootMotionMover]s of an engine, by id: asked in the order they were
/// registered, the first that moves an entity moves it; with none, its
/// transform is moved.
final class RootMotionMovers {
  final Map<String, RootMotionMover> _byId = {};

  /// Adds (or replaces) [mover] under [id].
  void register(String id, RootMotionMover mover) => _byId[id] = mover;

  /// Removes the mover under [id].
  void unregister(String id) => _byId.remove(id);

  /// Every mover, in the order they were registered.
  Iterable<RootMotionMover> get all => _byId.values;
}

/// An engine's root motion movers, on its [EngineContext].
extension ContextRootMotion on EngineContext {
  /// What moves an entity by its clips' root motion in place of its
  /// transform: 3-D physics registers its character bodies.
  RootMotionMovers get rootMotionMovers =>
      slot(_rootMotionKey, RootMotionMovers.new);
}

final Object _rootMotionKey = Object();
