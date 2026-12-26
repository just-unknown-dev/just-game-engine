/// What something is worth, from what is known.
library;

import 'dart:math' as math;

import 'blackboard.dart';

/// How a [Consideration] turns its value (0 to 1) into a worth.
enum UtilityCurve {
  /// As it is.
  linear,

  /// Small values count for little: only near the top is it worth much.
  late,

  /// Small values count for a lot already.
  early,

  /// Nothing, then quickly everything, about the middle.
  smooth,

  /// Nothing below the middle, everything above.
  step;

  /// The worth of [t], 0 to 1.
  double of(double t) => switch (this) {
    linear => t,
    late => t * t * t,
    early => 1 - math.pow(1 - t, 3).toDouble(),
    smooth => t * t * (3 - 2 * t),
    step => t < 0.5 ? 0 : 1,
  };
}

/// One thing a choice depends on: a number on the blackboard, from [from]
/// (worth nothing) to [to] (worth all). [from] may be the larger: the less
/// health, the more worth fleeing.
///
/// ```dart
/// // Fleeing: at 80 health not at all, at 10 by all means.
/// const Consideration('health', from: 80, to: 10, curve: UtilityCurve.late)
/// ```
final class Consideration {
  /// The number called [key], from [from] to [to].
  const Consideration(
    this.key, {
    this.from = 0,
    this.to = 1,
    this.curve = UtilityCurve.linear,
  });

  /// As a file has it.
  factory Consideration.fromJson(Map<String, dynamic> json) => Consideration(
    '${json['key'] ?? ''}',
    from: (json['from'] as num? ?? 0).toDouble(),
    to: (json['to'] as num? ?? 1).toDouble(),
    curve: UtilityCurve.values.firstWhere(
      (c) => c.name == json['curve'],
      orElse: () => UtilityCurve.linear,
    ),
  );

  /// The number's name.
  final String key;

  /// Where it is worth nothing, and where all.
  final double from, to;

  /// How it goes between them.
  final UtilityCurve curve;

  /// As a file keeps it.
  Map<String, dynamic> toJson() => {
    'key': key,
    'from': from,
    'to': to,
    'curve': curve.name,
  };

  /// Its worth now, 0 to 1; 0 when there is no such value.
  double worth(Blackboard board) {
    if (!board.has(key)) return 0;
    final range = to - from;
    final t = range == 0
        ? (board.number(key) >= to ? 1.0 : 0.0)
        : ((board.number(key) - from) / range).clamp(0.0, 1.0);
    return curve.of(t);
  }

  /// The worth of all of [list] together: 0 as soon as one is 0, and made
  /// up for their number, so that a choice weighed by five things can hold
  /// its own against one weighed by two.
  static double together(List<Consideration> list, Blackboard board) {
    if (list.isEmpty) return 1;
    final makeUp = 1 - 1 / list.length;
    var worth = 1.0;
    for (final c in list) {
      final own = c.worth(board);
      if (own <= 0) return 0;
      worth *= own + (1 - own) * makeUp * own;
    }
    return worth;
  }
}
