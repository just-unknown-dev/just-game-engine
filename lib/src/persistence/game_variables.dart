/// The game's own values: gold, chapter, whether the bridge is down.
library;

import '../ecs/ecs.dart';
import '../narrative/narrative.dart' show DialogueVariableStore;

/// Values a whole game shares and keeps when it is saved: `true` or
/// `false`, numbers and texts, by name.
///
/// `context.variables` (and `engine.context.variables`). Dialogues can read
/// and set the same ones (`DialogueRunner(variables: context.variables)`),
/// and so do missions and behaviour trees. As in a dialogue, a name's case
/// and a leading `$` do not count.
///
/// ```dart
/// final variables = engine.context.variables;
/// variables.add('gold', 25);
/// variables.watch('gold', (gold) => hud.gold = gold as num);
/// ```
final class GameVariables extends DialogueVariableStore {
  final Map<String, List<void Function(Object? value)>> _watchers = {};
  final List<void Function(String name)> _listeners = [];

  /// Adds [by] to the number called [name] (0 when there is none) and
  /// returns what it is now.
  num add(String name, num by) {
    final now = (get<num>(name) ?? 0) + by;
    set(name, now);
    return now;
  }

  /// Whether [name] is set and true; a number other than 0 and a text that
  /// is not empty count as true.
  bool isOn(String name) => switch (getRaw(name)) {
    final bool b => b,
    final num n => n != 0,
    final String s => s.isNotEmpty,
    _ => false,
  };

  /// Calls [changed] with the new value of [name] each time it becomes
  /// another one, null when it is removed. Returns what ends it.
  void Function() watch(String name, void Function(Object? value) changed) {
    final key = _key(name);
    (_watchers[key] ??= []).add(changed);
    return () => _watchers[key]?.remove(changed);
  }

  /// Calls [changed] with the name of each value that becomes another one.
  /// Returns what ends it.
  void Function() listen(void Function(String name) changed) {
    _listeners.add(changed);
    return () => _listeners.remove(changed);
  }

  @override
  void set(String name, dynamic value) {
    final before = getRaw(name);
    super.set(name, value);
    if (before != value) _tell(name);
  }

  @override
  void unset(String name) {
    if (!has(name)) return;
    super.unset(name);
    _tell(name);
  }

  @override
  void clear() => loadFromMap(const {});

  @override
  void loadFromMap(Map<String, dynamic> map) {
    final before = toMap();
    super.loadFromMap(map);
    for (final name in {...before.keys, ...names}) {
      if (before[name] != getRaw(name)) _tell(name);
    }
  }

  void _tell(String name) {
    final key = _key(name);
    final value = getRaw(key);
    for (final w in [...?_watchers[key]]) {
      w(value);
    }
    for (final l in [..._listeners]) {
      l(key);
    }
  }

  static String _key(String name) =>
      (name.startsWith(r'$') ? name.substring(1) : name).toLowerCase();
}

/// The variables of the engine whose context this is.
extension ContextGameVariables on EngineContext {
  /// The game's own values, saved with it.
  GameVariables get variables => slot(GameVariables, GameVariables.new);
}
