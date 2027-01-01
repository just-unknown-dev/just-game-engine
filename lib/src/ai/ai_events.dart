/// What AI characters tell the game, and the game them.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';

/// A sound characters may hear ([SensesComponent]): a shot, a step, a
/// broken window.
///
/// ```dart
/// world.events.fire(AiNoiseEvent(muzzle, reach: 60, by: player));
/// ```
class AiNoiseEvent extends GameEvent {
  /// A sound at [at] that carries [reach] far.
  AiNoiseEvent(Vector3 at, {required this.reach, this.by, this.kind = ''})
    : at = Vector3.copy(at);

  /// Where it was.
  final Vector3 at;

  /// How far off it can be heard, in the world's units.
  final double reach;

  /// Who made it; it does not hear itself.
  final Entity? by;

  /// What it was, for the game's own use: `shot`.
  final String kind;
}

/// A character became aware of something, or lost track of it.
class AiNoticedEvent extends GameEvent {
  /// [entity] noticed [target], or [lost] it.
  AiNoticedEvent(this.entity, this.target, {this.lost = false});

  /// Who noticed.
  final Entity entity;

  /// What it noticed.
  final Entity target;

  /// Whether it lost track of it instead.
  final bool lost;
}

/// A behaviour tree's Signal task ran: play a sound, open a door.
class AiSignalEvent extends GameEvent {
  /// [entity]'s tree signalled [name].
  AiSignalEvent(this.name, this.entity);

  /// Which signal.
  final String name;

  /// Whose tree.
  final Entity entity;
}
