/// The settings of an objective or an effect, read by name.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

/// What a mission's file says of an objective or an effect, by name.
extension type const MissionParams(Map<String, dynamic> given) {
  /// The value called [name], or null.
  Object? operator [](String name) => given[name];

  /// The text called [name], or [or].
  String text(String name, [String or = '']) => switch (given[name]) {
    final String s => s,
    _ => or,
  };

  /// The number called [name], or [or].
  double number(String name, [double or = 0]) => switch (given[name]) {
    final num n => n.toDouble(),
    _ => or,
  };

  /// The whole number called [name], or [or].
  int whole(String name, [int or = 0]) => switch (given[name]) {
    final num n when n.isFinite => n.round(),
    _ => or,
  };

  /// Whether [name] is `true`; [or] when it is not said.
  bool isOn(String name, {bool or = false}) => switch (given[name]) {
    final bool b => b,
    _ => or,
  };

  /// The place called [name], `[x, y]` or `[x, y, z]`; null for none.
  Vector3? place(String name) => switch (given[name]) {
    [final num x, final num y] => Vector3(x.toDouble(), y.toDouble(), 0),
    [final num x, final num y, final num z] => Vector3(
      x.toDouble(),
      y.toDouble(),
      z.toDouble(),
    ),
    _ => null,
  };
}
