/// What finds the ground under a point in a 3-D world, for feet placed on
/// it.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import 'engine_context.dart';
import 'world.dart';

/// Where a [GroundProbe3D] found the ground: the point it hit and the
/// ground's normal there, in the world (engine axes).
typedef GroundHit3D = ({Vector3 point, Vector3 normal});

/// Finds the ground along a ray: what feet on uneven ground stand on, and
/// what particles colliding with the world bounce off. 3-D physics
/// registers one ([ContextGroundProbe3D.groundProbe3D]); without it, feet
/// are left where their clips put them and such particles hit nothing.
abstract interface class GroundProbe3D {
  /// The first ground [from] (world, engine axes) along the unit
  /// [direction] within [distance], on the physics layers in [layerMask]
  /// (one bit each), [ignore]'s own bodies passed through; null when there
  /// is none.
  GroundHit3D? cast(
    Vector3 from,
    Vector3 direction,
    double distance, {
    Entity? ignore,
    int layerMask = 0xFFFF,
  });
}

/// An engine's ground probe, on its [EngineContext].
extension ContextGroundProbe3D on EngineContext {
  /// What finds the ground in the 3-D world; null without 3-D physics.
  GroundProbe3D? get groundProbe3D => slot(_key, _GroundProbes.new).probe;

  set groundProbe3D(GroundProbe3D? probe) =>
      slot(_key, _GroundProbes.new).probe = probe;
}

final class _GroundProbes {
  GroundProbe3D? probe;
}

final Object _key = Object();
