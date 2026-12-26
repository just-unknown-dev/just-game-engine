import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:meta/meta.dart' show internal;

import '../../ecs/ecs.dart';
import '../physics_context.dart';
import 'physics_3d_components.dart';
import 'physics_3d_queries.dart';
import 'physics_3d_system.dart';

/// 3-D physics for what does not import it. A [Physics3DSystem] puts it on
/// its world's context.
@internal
final class SystemPhysics3DAccess implements Physics3DAccess {
  Physics3DQueries? _queries;
  final Vector3 _way = Vector3.zero();

  @override
  Entity? firstBetween(
    World world,
    Vector3 from,
    Vector3 to, {
    Entity? ignore,
  }) {
    final system = world.getSystem<Physics3DSystem>();
    if (system == null || !system.hasWorld) return null;
    if (!identical(_queries?.system, system)) {
      _queries = Physics3DQueries(system);
    }
    _way
      ..setFrom(to)
      ..sub(from);
    final far = _way.length;
    if (far < 1e-3) return null;
    return _queries!
        .raycast(from, _way, maxDistance: far, ignore: ignore)
        ?.entity;
  }

  @override
  bool walk(Entity entity, double x, double z) {
    final body = entity.getComponent<CharacterBody3DComponent>();
    if (body == null) return false;
    body.moveVelocity.setValues(x, 0, z);
    return true;
  }
}
