/// What objectives ask for.
library;

import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show MissionObjectiveData;

import '../ai/behavior_nodes.dart' show BtTest;
import '../ecs/ecs.dart';
import '../foundation/dimensions.dart' show SceneMode;
import '../gameplay/health_component.dart';
import '../persistence/game_variables.dart';
import 'mission_params.dart';

/// What an objective asks for, while it is on: gone there, beaten them,
/// held out so long.
///
/// Extend it for one of your own and register it:
///
/// ```dart
/// class Photograph extends MissionGoal {
///   @override
///   bool update(double deltaTime) => camera.lastShotOf == params.text('of');
/// }
///
/// context.missions.goals.add('photograph', Photograph.new);
/// ```
abstract class MissionGoal {
  /// The world it is in.
  late final World world;

  /// Its settings.
  late final MissionParams params;

  /// The names of the signals given since the last step.
  List<String> heard = const [];

  /// Called as the objective begins, and again when a saved game with it is
  /// loaded.
  void onStart() {}

  /// A step of play: whether it is done.
  bool update(double deltaTime);

  /// Called as the objective ends, however it does.
  void onEnd() {}

  /// How much of it is done, and how much there is to do; 0 when there is
  /// nothing to count.
  int get progress => 0;

  /// See [progress].
  int get needed => 0;

  /// Seconds the player has to hold out still; null when that is not what
  /// it asks.
  double? get secondsLeft => null;

  /// Where the player has to go: entities ([Entity]) and places
  /// ([Vector3], in the world). Markers show them.
  Iterable<Object> get places => const [];

  /// What a saved game keeps of it, as a JSON value; null for nothing.
  Object? save() => null;

  /// Puts back what [save] gave.
  void restore(Object? state) {}

  /// The entity [params] name as `target`, or null while it is not in the
  /// world.
  Entity? get target {
    final name = params.text('target');
    if (name.isEmpty) return null;
    final now = _target;
    if (now != null && now.isAlive && now.name == name) return now;
    return _target = world.findEntityByName(name);
  }

  Entity? _target;

  /// Where that is, or the place given as `at` (true coordinates); null
  /// when it is nowhere.
  Vector3? get targetPlace {
    if (params.place('at') case final at?) {
      return at..sub(world.floatingOrigin.offset);
    }
    return target?.getComponent<TransformComponent>()?.position;
  }

  /// How far the nearest entity tagged `who` (the player) is from [place];
  /// infinite when there is none.
  double distanceTo(Vector3 place) {
    var best = double.infinity;
    final flat = world.sceneMode == SceneMode.twoD;
    for (final e in world.allTagged(params.text('who', 'player'))) {
      final at = e.getComponent<TransformComponent>()?.position;
      if (at == null || !e.isActive) continue;
      final dx = at.x - place.x, dy = at.y - place.y;
      final dz = flat ? 0.0 : at.z - place.z;
      best = math.min(best, dx * dx + dy * dy + dz * dz);
    }
    return math.sqrt(best);
  }
}

/// `reach`: go to `target` (an entity) or `at` (a place), to within
/// `radius` of it, and stay `seconds`.
class ReachGoal extends MissionGoal {
  double _stayed = 0;

  @override
  bool update(double deltaTime) {
    final place = targetPlace;
    if (place == null) return false;
    if (distanceTo(place) > params.number('radius', 3)) {
      _stayed = 0;
      return false;
    }
    _stayed += deltaTime;
    return _stayed >= params.number('seconds');
  }

  @override
  double? get secondsLeft =>
      _stayed > 0 ? math.max(0, params.number('seconds') - _stayed) : null;

  @override
  Iterable<Object> get places => switch (target ?? targetPlace) {
    final Object place => [place],
    null => const [],
  };
}

/// `leave`: get further than `radius` from `target` or `at`, for
/// `seconds`. Mostly to fail by: do not lose sight of the van.
class LeaveGoal extends MissionGoal {
  double _away = 0;

  @override
  bool update(double deltaTime) {
    final place = targetPlace;
    if (place == null) return false;
    final far = distanceTo(place);
    if (far.isInfinite || far <= params.number('radius', 50)) {
      _away = 0;
      return false;
    }
    _away += deltaTime;
    return _away >= params.number('seconds');
  }

  @override
  double? get secondsLeft =>
      _away > 0 ? math.max(0, params.number('seconds') - _away) : null;
}

/// `defeat`: `target` (an entity) or `count` of those with a `tag` run out
/// of health; without a count, all of them.
///
/// In a level that streams, give them a [SaveIdComponent]: one that was
/// unloaded with its part of the level is then still to be beaten.
class DefeatGoal extends MissionGoal {
  final Map<Entity, (HealthComponent, String?)> _alive = {};

  // The save IDs of those that are not in the world now.
  final Set<String> _away = {};
  int _beaten = 0;

  @override
  bool update(double deltaTime) {
    final ids = world.saveIds;
    final tag = params.text('tag');
    final looked = tag.isNotEmpty ? world.allTagged(tag) : [?target];
    for (final e in looked) {
      if (_alive.containsKey(e)) continue;
      final health = e.getComponent<HealthComponent>();
      if (health == null || health.isDead) continue;
      final id = ids.idOf(e);
      _alive[e] = (health, id);
      _away.remove(id);
    }
    _alive.removeWhere((entity, known) {
      final (health, id) = known;
      if (!health.isDead) {
        if (entity.isAlive) return false;
        if (id != null && !ids.destroyed.contains(id)) {
          _away.add(id);
          return true;
        }
      }
      _beaten++;
      return true;
    });
    if (_away.isNotEmpty) {
      _away.removeWhere((id) {
        final gone = ids.destroyed.contains(id);
        if (gone) _beaten++;
        return gone;
      });
    }
    final count = params.whole('count', tag.isEmpty ? 1 : 0);
    return count > 0
        ? _beaten >= count
        : _beaten > 0 && _alive.isEmpty && _away.isEmpty;
  }

  @override
  int get progress => _beaten;

  @override
  int get needed {
    final count = params.whole('count');
    if (count > 0) return count;
    if (params.text('tag').isEmpty) return 0;
    return _beaten + _alive.length + _away.length;
  }

  @override
  Iterable<Object> get places => _alive.keys;

  @override
  Object? save() => {
    'beaten': _beaten,
    'left': [..._away, for (final (_, id) in _alive.values) ?id],
  };

  @override
  void restore(Object? state) {
    if (state is! Map) return;
    _beaten = (state['beaten'] as num?)?.toInt() ?? 0;
    _away.addAll([for (final id in state['left'] as List? ?? const []) '$id']);
  }
}

/// `signal`: the signal called `name` is given, `count` times. A timeline,
/// an interface button, a behaviour tree's Signal and game code
/// (`context.signals.emit`) give them.
class SignalGoal extends MissionGoal {
  int _count = 0;

  @override
  bool update(double deltaTime) {
    final name = params.text('name');
    for (final s in heard) {
      if (s == name) _count++;
    }
    return _count >= params.whole('count', 1);
  }

  @override
  int get progress => math.min(_count, needed);

  @override
  int get needed => switch (params.whole('count', 1)) {
    1 => 0,
    final n => n,
  };

  @override
  Iterable<Object> get places => switch (target ?? targetPlace) {
    final Object place => [place],
    null => const [],
  };

  @override
  Object? save() => _count;

  @override
  void restore(Object? state) => _count = (state as num?)?.toInt() ?? 0;
}

/// `value`: the game's value called `name` (`context.variables`) `is`:
/// `isSet`, `isNotSet`, `equals`, `notEquals`, `less` or `more`, than `to`.
class ValueGoal extends MissionGoal {
  @override
  bool update(double deltaTime) {
    final variables = world.context.variables;
    final name = params.text('name');
    final has = variables.getRaw(name);
    final to = params['to'];
    return switch (BtTest.values.asNameMap()[params.text('is', 'isSet')]) {
      BtTest.isSet || null => variables.isOn(name),
      BtTest.isNotSet => !variables.isOn(name),
      BtTest.equals => has == to,
      BtTest.notEquals => has != to,
      BtTest.less => has is num && to is num && has < to,
      BtTest.more => has is num && to is num && has > to,
    };
  }

  @override
  int get progress =>
      switch (world.context.variables.getRaw(params.text('name'))) {
        final num n when needed > 0 => n.floor().clamp(0, needed),
        _ => 0,
      };

  // "More than 4" is "5 of 5".
  @override
  int get needed => switch ((params.text('is'), params['to'])) {
    ('more', final num to) => to.floor() + 1,
    ('equals', final num to) => to.floor(),
    _ => 0,
  };

  @override
  Iterable<Object> get places => switch (target ?? targetPlace) {
    final Object place => [place],
    null => const [],
  };
}

/// `wait`: hold out for `seconds`.
class WaitGoal extends MissionGoal {
  double _waited = 0;

  @override
  bool update(double deltaTime) {
    _waited += deltaTime;
    return _waited >= params.number('seconds', 1);
  }

  @override
  double? get secondsLeft => math.max(0, params.number('seconds', 1) - _waited);

  @override
  Object? save() => _waited;

  @override
  void restore(Object? state) => _waited = (state as num?)?.toDouble() ?? 0;
}

/// `task`: done when the game says so (`MissionSystem.complete`).
class TaskGoal extends MissionGoal {
  @override
  bool update(double deltaTime) => false;

  @override
  Iterable<Object> get places => switch (target ?? targetPlace) {
    final Object place => [place],
    null => const [],
  };
}

/// The kinds of objectives an engine knows, by name: the engine's own, and
/// what the game adds.
final class MissionGoals {
  /// With the engine's own.
  MissionGoals() {
    _makers.addAll({
      'reach': ReachGoal.new,
      'leave': LeaveGoal.new,
      'defeat': DefeatGoal.new,
      'signal': SignalGoal.new,
      'value': ValueGoal.new,
      'wait': WaitGoal.new,
      'task': TaskGoal.new,
    });
  }

  final Map<String, MissionGoal Function()> _makers = {};

  /// The names there are, groups left out.
  Iterable<String> get names => _makers.keys;

  /// Whether there is one called [type].
  bool has(String type) => _makers.containsKey(type);

  /// Adds one called [type], in place of one of that name.
  void add(String type, MissionGoal Function() make) => _makers[type] = make;

  /// What [data] asks for in [world]; null when nobody made its type.
  MissionGoal? make(World world, MissionObjectiveData data) =>
      _makers[data.type]?.call()
        ?..world = world
        ..params = MissionParams(data.params);
}
