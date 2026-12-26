/// What missions tell the game.
library;

import '../ecs/ecs.dart';
import 'mission.dart';

/// Something happened to [mission].
sealed class MissionEvent extends GameEvent {
  /// It happened to [mission].
  MissionEvent(this.mission);

  /// Which.
  final Mission mission;
}

/// [mission] began.
class MissionStartedEvent extends MissionEvent {
  /// [mission] began.
  MissionStartedEvent(super.mission);
}

/// An objective began, was done, failed or was passed over: see its
/// status.
class MissionStepEvent extends MissionEvent {
  /// [step] of [mission] changed.
  MissionStepEvent(super.mission, this.step);

  /// The objective.
  final MissionStep step;
}

/// [mission] is done.
class MissionDoneEvent extends MissionEvent {
  /// [mission] is done.
  MissionDoneEvent(super.mission);
}

/// [mission] failed; `MissionSystem.retry` goes back to its last
/// checkpoint.
class MissionFailedEvent extends MissionEvent {
  /// [mission] failed; `mission.failure` says why.
  MissionFailedEvent(super.mission);
}
