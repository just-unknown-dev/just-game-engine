import 'package:just_dart/just_dart.dart' show Vector3;

import '../../ecs/ecs.dart';
import 'physics_3d_components.dart';

/// Moves a [CharacterBody3DComponent] by its clips' root motion: the
/// travel, over the time it took, as the body's move velocity — so it
/// still slides along walls, climbs steps and falls. Registered by
/// `Physics3D` as [id].
final class CharacterRootMotion implements RootMotionMover {
  /// The mover.
  const CharacterRootMotion();

  /// What `Physics3D` registers it as.
  static const String id = 'physics_3d.character';

  @override
  bool move(
    Entity entity,
    Vector3 move,
    double seconds, {
    required bool vertical,
  }) {
    final body = entity.getComponent<CharacterBody3DComponent>();
    if (body == null || seconds <= 0) return false;
    body.moveVelocity
      ..x = move.x / seconds
      ..z = move.z / seconds;
    if (vertical) body.moveVelocity.y = move.y / seconds;
    return true;
  }
}
