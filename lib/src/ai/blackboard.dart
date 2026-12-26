/// What one AI character knows: values by name.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import '../narrative/narrative.dart' show DialogueVariableStore;

/// Values by name that a behaviour tree's nodes share: what it is after,
/// where that was last seen, how much ammunition is left.
///
/// Holds numbers, texts, `true` and `false`, places ([Vector3]) and
/// entities. Setting a value to null removes it.
///
/// A name that starts with `game.` is one of the game's own values
/// (`context.variables`): `game.alarm` is the `alarm` that missions and
/// dialogues know too.
///
/// ```dart
/// blackboard['ammo'] = 30;
/// blackboard['post'] = Vector3(4, 0, -2);
/// if (blackboard.has('target')) …
/// ```
final class Blackboard {
  final Map<String, Object?> _values = {};
  int _version = 0;

  /// Where names that start with `game.` are; none while it is null.
  DialogueVariableStore? game;

  static const String _game = 'game.';

  /// Goes up by one each time a value becomes another one.
  int get version => _version;

  /// The value called [name], or null.
  Object? operator [](String name) => name.startsWith(_game)
      ? game?.getRaw(name.substring(_game.length))
      : _live(_values[name]);

  /// Sets [name] to [value]; null removes it.
  void operator []=(String name, Object? value) {
    if (value == null) return remove(name);
    if (name.startsWith(_game)) {
      return game?.set(name.substring(_game.length), value);
    }
    final old = _values[name];
    if (value is Vector3) {
      if (old is Vector3 && old == value) return;
      // A place of its own: the one given may move on.
      _values[name] = Vector3.copy(value);
    } else {
      if (old == value) return;
      _values[name] = value;
    }
    _version++;
  }

  /// Whether [name] has a value. An entity that is gone counts as none.
  bool has(String name) => this[name] != null;

  /// The value called [name] when it is a [T], else null.
  T? get<T>(String name) => switch (this[name]) {
    final T v => v,
    _ => null,
  };

  /// The number called [name], or [or].
  double number(String name, [double or = 0]) => switch (this[name]) {
    final num v => v.toDouble(),
    final bool v => v ? 1 : 0,
    _ => or,
  };

  /// Whether [name] is `true`, a number other than 0, or anything else that
  /// is there.
  bool isOn(String name) => switch (this[name]) {
    null => false,
    final bool v => v,
    final num v => v != 0,
    final String v => v.isNotEmpty,
    _ => true,
  };

  /// The place called [name]: a [Vector3], or where an entity is now. Null
  /// when it is neither. Not a copy.
  Vector3? place(String name) => switch (this[name]) {
    final Vector3 v => v,
    final Entity e => e.getComponent<TransformComponent>()?.position,
    _ => null,
  };

  /// Removes [name].
  void remove(String name) {
    if (name.startsWith(_game)) {
      return game?.unset(name.substring(_game.length));
    }
    if (_values.remove(name) != null) _version++;
  }

  /// Removes everything.
  void clear() {
    if (_values.isEmpty) return;
    _values.clear();
    _version++;
  }

  /// The names that have a value.
  Iterable<String> get names => _values.keys;

  /// Every value by its name, for a tool to show.
  Map<String, Object?> toMap() => Map.of(_values);

  Object? _live(Object? value) =>
      value is Entity && !value.isAlive ? null : value;

  /// The world's origin moved back by [by]: places with it.
  void shiftOrigin(Vector3 by) {
    for (final v in _values.values) {
      if (v is Vector3) v.sub(by);
    }
  }

  /// What a saved game keeps, as JSON values: an entity only when it has a
  /// save ID, places in true coordinates.
  Map<String, dynamic> save(World world) {
    final origin = world.floatingOrigin.offset;
    return {
      for (final MapEntry(:key, :value) in _values.entries)
        key: ?switch (value) {
          final Vector3 v => {
            'place': [v.x + origin.x, v.y + origin.y, v.z + origin.z],
          },
          final Entity e => switch (e.isAlive ? world.saveIds.idOf(e) : null) {
            final String id => {'entity': id},
            _ => null,
          },
          num() || bool() || String() => value,
          _ => null,
        },
    };
  }

  /// Puts back what [save] gave.
  void restore(World world, Map<String, dynamic> saved) {
    clear();
    final origin = world.floatingOrigin.offset;
    for (final MapEntry(:key, :value) in saved.entries) {
      this[key] = switch (value) {
        {'place': [final num x, final num y, final num z]} => Vector3(
          x - origin.x,
          y - origin.y,
          z - origin.z,
        ),
        {'entity': final String id} => world.saveIds.find(id),
        num() || bool() || String() => value,
        _ => null,
      };
    }
  }
}
