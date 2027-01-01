/// A mission as it is played.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show MissionFile, MissionObjectiveData;

import 'mission_goals.dart';

/// How a mission stands.
enum MissionStatus {
  /// It is on.
  active,

  /// It was done.
  done,

  /// It failed, and waits for a retry.
  failed,
}

/// How an objective stands.
enum StepStatus {
  /// Its turn has not come.
  waiting,

  /// It is to be done now.
  active,

  /// It is done.
  done,

  /// It failed.
  failed,

  /// The mission went on without it.
  passed,
}

/// Why a mission failed.
enum MissionFailure {
  /// What must not happen did (`failWhen`).
  condition,

  /// Time ran out.
  time,

  /// The game said so.
  game,
}

/// A mission that is on, was done or failed. [MissionSystem] runs it.
///
/// [MissionSystem]: see `mission_system.dart`.
final class Mission {
  /// The one of [file], known by [path].
  Mission(this.path, this.file)
    : root = MissionStep._(
        MissionObjectiveData(
          id: '',
          type: MissionObjectiveData.sequence,
          objectives: file.objectives,
        ),
        null,
      ),
      watched = [for (final o in file.failWhen) MissionStep._(o, null)];

  /// Its file's path: what it is known by.
  final String path;

  /// What it is made of.
  final MissionFile file;

  /// How it stands.
  MissionStatus status = MissionStatus.active;

  /// Why it failed; null when it did not.
  MissionFailure? failure;

  /// Why it failed, for the player: the text of what did it.
  String failedText = '';

  /// All there is to do, as one objective.
  final MissionStep root;

  /// What makes it fail when it is reached.
  final List<MissionStep> watched;

  /// Every objective, a group before what is in it.
  Iterable<MissionStep> get steps sync* {
    Iterable<MissionStep> below(MissionStep s) sync* {
      for (final c in s.steps) {
        yield c;
        yield* below(c);
      }
    }

    yield* below(root);
  }

  /// The objective called [id], or null.
  MissionStep? step(String id) {
    for (final s in steps) {
      if (s.data.id == id) return s;
    }
    return null;
  }

  /// What the player is to do now: the active objectives that have a text.
  Iterable<MissionStep> get current => steps.where(
    (s) => s.status == StepStatus.active && s.data.text.isNotEmpty,
  );

  @override
  String toString() => 'Mission($path, ${status.name})';
}

/// One objective of a [Mission], as it is played.
final class MissionStep {
  MissionStep._(this.data, this.group)
    : status = StepStatus.waiting,
      secondsLeft = data.seconds > 0 ? data.seconds : null {
    steps = [for (final o in data.objectives) MissionStep._(o, this)];
  }

  /// What it is, as the file has it.
  final MissionObjectiveData data;

  /// The group it is in; null at the top.
  final MissionStep? group;

  /// What a group holds.
  late final List<MissionStep> steps;

  /// How it stands.
  StepStatus status;

  /// How long there is for it; null for as long as it takes.
  double? secondsLeft;

  /// What it does while it is active; null for a group, and before it
  /// began.
  MissionGoal? goal;

  /// How much of it is done, for "2 of 5"; see [needed].
  int get progress => goal?.progress ?? 0;

  /// How much there is to do; 0 when there is nothing to count.
  int get needed => goal?.needed ?? 0;

  /// Whether it is over, one way or another.
  bool get isOver =>
      status != StepStatus.waiting && status != StepStatus.active;
}
