/// A place where a mission begins.
library;

import '../ecs/ecs.dart';

/// Begins a mission when the player comes near its entity, unless the
/// mission is on, was done, or may not begin yet (`MissionFile.after`).
class MissionTriggerComponent extends Component {
  /// Begins the mission at [mission].
  MissionTriggerComponent({
    this.mission = '',
    this.radius = 3,
    this.who = EngineTags.player,
    this.enabled = true,
  });

  /// The mission's file: `assets/missions/first.mission.json`.
  String mission;

  /// How near is near, in the world's units.
  double radius;

  /// The tag of who sets it off.
  String who;

  /// Whether it does anything.
  bool enabled;
}
