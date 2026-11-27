/// How one entity hides what lies behind it from the camera.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../../ecs/ecs.dart';

/// What an entity blocks the view with, for occlusion culling.
enum OccluderMode {
  /// As the engine decides: an opaque shape blocks with its own triangles;
  /// a model blocks nothing.
  auto,

  /// Blocks nothing.
  none,

  /// Blocks as a box ([Occluder3DComponent.center], [Occluder3DComponent.size]).
  box,

  /// Blocks with its own triangles: a shape's, or a model's at a level of
  /// detail ([Occluder3DComponent.level]).
  mesh,
}

/// How this entity hides what lies behind it from the camera, when the
/// renderer culls by occlusion (`Renderer3D.occlusion`): opaque shapes
/// block on their own, a model only with this component.
///
/// What blocks must not stick out of what is drawn, or it hides things
/// that should show: a box should sit inside the model (a building's
/// walls, not its eaves), and a coarse level of detail may bulge past the
/// model where it is thin. Things are only hidden when wholly behind
/// blockers, and blockers count only when big on screen.
class Occluder3DComponent extends Component {
  /// Blocks as [mode] says.
  Occluder3DComponent({
    this.mode = OccluderMode.box,
    Vector3? center,
    Vector3? size,
    this.level = -1,
    this.occludable = true,
  }) : center = center ?? Vector3(0, -0.5, 0),
       size = size ?? Vector3(1, 1, 1);

  /// What it blocks with.
  OccluderMode mode;

  /// The box's middle, in the entity's space ([OccluderMode.box]).
  Vector3 center;

  /// The box's size along each axis, in the entity's space.
  Vector3 size;

  /// The model's level of detail it blocks with ([OccluderMode.mesh]); -1
  /// its coarsest.
  int level;

  /// Whether occlusion may hide this entity.
  bool occludable;
}
