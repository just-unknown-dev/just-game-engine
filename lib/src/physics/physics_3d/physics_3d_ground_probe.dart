import 'package:just_dart/just_dart.dart' show Vector3;

import '../../ecs/ecs.dart';
import 'physics_3d.dart';

/// Finds the ground for feet placed on it with a ray through the 3-D
/// physics world ([Physics3DQueries.raycast]), the character's own bodies
/// passed through — and what 3-D particles colliding with the world hit.
/// Registered by `Physics3D` (`context.groundProbe3D`).
final class Physics3DGroundProbe implements GroundProbe3D {
  /// A probe through [physics]'s world.
  const Physics3DGroundProbe(this.physics);

  /// The physics it casts through.
  final Physics3D physics;

  @override
  GroundHit3D? cast(
    Vector3 from,
    Vector3 direction,
    double distance, {
    Entity? ignore,
    int layerMask = 0xFFFF,
  }) {
    if (!physics.isStarted || !physics.hasWorld) return null;
    final hit = physics.queries.raycast(
      from,
      direction,
      maxDistance: distance,
      ignore: ignore,
      layerMask: layerMask,
    );
    return hit == null ? null : (point: hit.point, normal: hit.normal);
  }
}
