/// Runs the camera brain inside the ECS frame.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import 'camera_brain.dart';
import 'camera_engine.dart';
import '../ecs/ecs.dart';
import 'virtual_camera_component.dart';

/// Evaluates the camera brain once per ECS update — or, with the brain's
/// `updateMode` set to [CameraUpdateMode.frame], once per rendered frame
/// (it is a [PerFrame]), following targets between updates.
///
/// It runs at [SystemPriorities.camera]: after physics and movement have put
/// everything where it is this frame, and before anything draws — so the
/// camera frames where the player *is*, not where they were.
class CameraBrainSystem extends System implements PerFrame, OriginShiftListener {
  /// A system evaluating the brain of [cameraEngine], which must be
  /// initialized before the first update.
  CameraBrainSystem({required this.cameraEngine});

  /// Owner of the brain this system evaluates.
  final CameraEngine cameraEngine;

  @override
  int get priority => SystemPriorities.camera;

  @override
  void onAddedToWorld() => world.floatingOrigin.addListener(this);

  @override
  void onRemovedFromWorld() => world.floatingOrigin.removeListener(this);

  /// The world moved back by [by]: the brain's world positions with it.
  @override
  void onOriginShift(Vector3 by) => cameraEngine.brain.shiftOrigin(by);

  @override
  List<Type> get requiredComponents => const [
    TransformComponent,
    VirtualCameraComponent,
  ];

  @override
  void update(double deltaTime) {
    final brain = cameraEngine.brain;
    if (brain.updateMode == CameraUpdateMode.fixed) {
      brain.evaluate(world, deltaTime);
    } else {
      brain.sampleTargets(world);
    }
  }

  @override
  void frame(double deltaTime, double alpha) {
    final brain = cameraEngine.brain;
    if (brain.updateMode != CameraUpdateMode.frame) return;
    brain.evaluate(world, deltaTime, alpha: alpha);
  }
}
