library;

import '../ecs/ecs.dart';
import 'package:just_dart/just_dart.dart';

/// Marks an entity as a checkpoint / respawn point.
///
/// Attach this to a trigger-zone entity.  The [CheckpointSystem] scans all
/// player entities (tagged with the `playerTag`) and activates the nearest
/// checkpoint the player overlaps.
///
/// Usage:
/// ```dart
/// world.createEntity([
///   TransformComponent(position: Vector3.fromXY(400, 300)),
///   CheckpointComponent(respawnPosition: Vector3.fromXY(400, 260)),
/// ]);
/// ```
class CheckpointComponent extends Component implements ShiftsWithOrigin, SavesState {
  /// World-space position the player is moved to on respawn.
  Vector3 respawnPosition;

  /// The world moved back by [by]: where it respawns with it.
  @override
  void shiftOrigin(Vector3 by) => respawnPosition.sub(by);

  /// Activation radius in world units.
  double radius;

  /// Whether this checkpoint has already been activated.
  bool isActivated;

  /// Create a checkpoint component.
  CheckpointComponent({
    required this.respawnPosition,
    this.radius = 48.0,
    this.isActivated = false,
  });

  /// Whether it was reached, for a saved game.
  @override
  Map<String, dynamic> saveState() => {'activated': isActivated};

  @override
  void restoreState(Map<String, dynamic> state) =>
      isActivated = state['activated'] == true;

  @override
  String toString() =>
      'Checkpoint(pos: $respawnPosition, activated: $isActivated)';
}
