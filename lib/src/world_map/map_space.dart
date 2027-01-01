/// Where things of the world are on a map.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart' show Quaternion, Ray3D, Vector3;

import '../camera/output_camera.dart';
import '../ecs/ecs.dart';
import '../foundation/dimensions.dart' show SceneMode;

/// Where things of [world] are on a map: x to the right, and z up it in a
/// 3-D level (so north is +z, and its places are (x, −z)) or y down it in a
/// 2-D one. A place on the map stays the same when the world's floating
/// origin shifts.
final class MapSpace {
  /// The space of [world], as [camera] sees it when no scene file said
  /// whether it is 2-D or 3-D.
  MapSpace(this.world, [this.camera]);

  /// The world.
  final World world;

  /// The camera it is seen through, for [heading].
  final OutputCamera? camera;

  final Vector3 _v = Vector3.zero();
  final Quaternion _q = Quaternion.identity();
  final Ray3D _ray = Ray3D();

  /// Whether the level is a 2-D one.
  bool get isFlat => switch (world.sceneMode) {
    SceneMode.twoD => true,
    SceneMode.threeD => false,
    null => camera?.isPlanar ?? false,
  };

  /// Whom a map follows: the entity tagged [who] that is switched on (of a
  /// player put away in a car that is tagged too, the car); null when there
  /// is none.
  Entity? find(String who) =>
      world.allTagged(who).where((e) => e.isActive).firstOrNull;

  /// Where [at], a place in the world, is on the map.
  Offset toMap(Vector3 at) {
    final origin = world.floatingOrigin.offset;
    return isFlat
        ? Offset(at.x + origin.x, at.y + origin.y)
        : Offset(at.x + origin.x, -(at.z + origin.z));
  }

  /// The place in the world at [at] on the map, as high as [height] (y in
  /// the world) in a 3-D level.
  Vector3 toWorld(Offset at, {double height = 0}) {
    final origin = world.floatingOrigin.offset;
    return isFlat
        ? Vector3(at.dx - origin.x, at.dy - origin.y, 0)
        : Vector3(at.dx - origin.x, height, -at.dy - origin.z);
  }

  /// The direction [camera] looks in on the map, in radians clockwise from
  /// straight up; 0 for a 2-D one and one that looks straight down.
  double get heading {
    final camera = this.camera;
    if (camera == null || camera.isPlanar || isFlat) return 0;
    final size = camera.viewportSize;
    camera.screenToWorldRay(Offset(size.width / 2, size.height / 2), _ray);
    _ray.atInto(1, _v);
    final x1 = _v.x, z1 = _v.z;
    _ray.atInto(0, _v);
    final dx = x1 - _v.x, dz = z1 - _v.z;
    return dx * dx + dz * dz < 1e-6 ? 0 : math.atan2(dx, dz);
  }

  /// The direction [entity] faces on the map, in radians clockwise from
  /// straight up: a 3-D one faces −z, a 2-D one up, as they are made.
  double facingOf(Entity entity) {
    final transform = entity.getComponent<TransformComponent>();
    if (transform == null) return 0;
    if (isFlat) return transform.angle;
    transform.rotationInto(_q);
    _v.setValues(0, 0, -1);
    _q.rotate(_v);
    return math.atan2(_v.x, _v.z);
  }
}
