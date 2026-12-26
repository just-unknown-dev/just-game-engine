import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// One piece of a frame's work on the UI thread, inside the pieces of a
/// lower [depth] round it.
@immutable
final class ProfileSpan {
  /// [name] ran for [ms] from [startMs].
  const ProfileSpan(
    this.name, {
    required this.startMs,
    required this.ms,
    this.depth = 0,
    this.isSystem = false,
  });

  /// What it was: a system's name, `Draw`, or what a game called it.
  final String name;

  /// When it began, milliseconds from the frame's beginning.
  final double startMs;

  /// How long it took, what is inside it included.
  final double ms;

  /// How many pieces it is inside of.
  final int depth;

  /// Whether it is one of the world's systems in a fixed step.
  final bool isSystem;

  /// When it ended.
  double get endMs => startMs + ms;

  @override
  String toString() => '${'  ' * depth}$name ${ms.toStringAsFixed(3)} ms';
}

/// One recorded frame of a game.
final class ProfileFrame {
  /// A frame from [packed] spans; made by a `FrameProfiler`, or read back.
  @internal
  ProfileFrame.packed({
    required this.number,
    required this.startUs,
    required List<String> names,
    required Int32List packed,
    this.uiMs,
    this.rasterMs,
    this.counters = const {},
  }) : _names = names,
       _packed = packed;

  /// Numbers a span takes: its name's, its start and its length in
  /// microseconds, and its depth, with [systemBit] for a system.
  @internal
  static const int stride = 4;

  /// Set in a span's depth when it is a system.
  @internal
  static const int systemBit = 1 << 16;

  /// Counted from the recording's first.
  final int number;

  /// When it began, microseconds on the clock Flutter stamps its own frames
  /// with, by which their times are found.
  final int startUs;

  /// How long the UI thread took over all of it, the app's widgets
  /// included; null until known (a moment later), and without a screen.
  double? uiMs;

  /// How long the raster thread took to draw it; null like [uiMs]. A GPU
  /// that is behind shows here as well.
  double? rasterMs;

  /// Numbers of the frame: `Entities`, `Draw calls`, and a game's own.
  final Map<String, int> counters;

  final List<String> _names;
  final Int32List _packed;

  /// The spans as they are kept, and the names they count into.
  @internal
  Int32List get packed => _packed;

  /// See [packed].
  @internal
  List<String> get names => _names;

  /// The frame's work, in the order it began: what is inside a piece
  /// follows it, one deeper.
  late final List<ProfileSpan> spans = List.unmodifiable([
    for (var i = 0; i < _packed.length; i += stride)
      ProfileSpan(
        _names[_packed[i]],
        startMs: _packed[i + 1] / 1000,
        ms: _packed[i + 2] / 1000,
        depth: _packed[i + 3] & (systemBit - 1),
        isSystem: _packed[i + 3] & systemBit != 0,
      ),
  ]);

  /// Milliseconds of everything the engine did in the frame.
  late final double workMs = _sum((i) => _packed[i + 3] & (systemBit - 1) == 0);

  /// Milliseconds the game's fixed steps took: none, one or a few of them.
  late final double updateMs = msOf(step);

  /// Milliseconds the engine's drawing took on the UI thread.
  late final double drawMs = msOf(draw);

  /// How many fixed steps ran in the frame.
  late final int steps = [
    for (var i = 0; i < _packed.length; i += stride)
      if (_names[_packed[i]] == step) i,
  ].length;

  /// Milliseconds a system took in the frame, by name, its steps together.
  late final Map<String, double> systems = () {
    final out = <String, double>{};
    for (var i = 0; i < _packed.length; i += stride) {
      if (_packed[i + 3] & systemBit == 0) continue;
      final name = _names[_packed[i]];
      out[name] = (out[name] ?? 0) + _packed[i + 2] / 1000;
    }
    return Map<String, double>.unmodifiable(out);
  }();

  /// Milliseconds of each system, and of each piece outside the steps, by
  /// name: together about [workMs].
  late final Map<String, double> parts = () {
    final out = {...systems};
    for (var i = 0; i < _packed.length; i += stride) {
      if (_packed[i + 3] != 0) continue;
      final name = _names[_packed[i]];
      if (name == step) continue;
      out[name] = (out[name] ?? 0) + _packed[i + 2] / 1000;
    }
    return Map<String, double>.unmodifiable(out);
  }();

  /// Whether the game was paused: it was drawn, and nothing in it moved.
  late final bool isPaused = !spans.any((s) => s.name == everyFrame);

  /// Milliseconds of every piece called [name], together.
  double msOf(String name) => _sum((i) => _names[_packed[i]] == name);

  double _sum(bool Function(int at) where) {
    var us = 0;
    for (var i = 0; i < _packed.length; i += stride) {
      if (where(i)) us += _packed[i + 2];
    }
    return us / 1000;
  }

  /// The name of the span round one fixed step.
  static const String step = 'Step';

  /// The name of the span round what runs once a frame, after the steps.
  static const String everyFrame = 'Every frame';

  /// The name of the span round the engine's drawing.
  static const String draw = 'Draw';
}
