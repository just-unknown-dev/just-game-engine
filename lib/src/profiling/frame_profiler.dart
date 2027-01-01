import 'dart:collection';
import 'dart:developer' show Timeline;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'profile_capture.dart';
import 'profile_frame.dart';

/// Records what each frame's time goes on, piece within piece: the fixed
/// steps and each system in them, the per-frame work, the drawing, and
/// whatever a game marks itself. `engine.profiler`; off until [start]ed,
/// and then it costs next to nothing.
///
/// ```dart
/// engine.profiler.start();
/// // In a system: shown inside it.
/// world.profiler.span('Find paths', _findPaths);
/// world.profiler.count('Paths', found);
/// // Later:
/// final slow = engine.profiler.frames.where((f) => f.workMs > 8);
/// ```
///
/// The editor's Profiler shows it, for the game in the editor or for a
/// profile build on a phone.
final class FrameProfiler {
  /// A recorder keeping the last [capacity] frames.
  FrameProfiler({this.capacity = 600});

  /// How many frames it keeps; ten seconds at 60 a second.
  int capacity;

  final Stopwatch _clock = Stopwatch();
  final List<String> _names = [];
  final Map<String, int> _ids = {};
  final Queue<ProfileFrame> _frames = Queue();

  // The frame being recorded: its spans, and which are open.
  bool _open = false;
  int _startUs = 0, _stampUs = 0;
  Int32List _spans = Int32List(ProfileFrame.stride * 64);
  int _length = 0;
  final List<int> _stack = [];
  Map<String, int> _counters = {};

  /// Whether frames are being recorded.
  bool get isRecording => _recording;
  bool _recording = false;

  /// What else a profiler may ask this engine, by the question: 3-D
  /// graphics adds `gpu`. An answer is JSON; `error` says why there is none.
  final Map<
    String,
    Future<Map<String, Object?>> Function(Map<String, String> args)
  >
  answers = {};

  /// What a recording says of where it was made, besides the device and the
  /// build: `Graphics`, a game's own `Level`.
  final Map<String, String> about = {};

  /// How many frames were recorded since it was made; the last of [frames]
  /// is number [recorded] - 1.
  int get recorded => _recorded;
  int _recorded = 0;

  /// The frames kept, the oldest first. The one running now is not among
  /// them yet.
  Iterable<ProfileFrame> get frames => _frames;

  /// The last whole frame, or null.
  ProfileFrame? get last => _frames.lastOrNull;

  /// Begins recording, from the next frame on. What was recorded stays.
  void start() {
    if (_recording) return;
    _recording = true;
    _clock.start();
  }

  /// Ends recording; [frames] stay.
  void stop() {
    if (!_recording) return;
    _close();
    _recording = false;
    _clock.stop();
  }

  /// Forgets the frames kept.
  void clear() => _frames.clear();

  /// Runs [work] as a piece of the frame called [name].
  T span<T>(String name, T Function() work) {
    if (!_open) return work();
    begin(name);
    try {
      return work();
    } finally {
      end();
    }
  }

  /// Begins a piece called [name], inside those begun and not ended; [end]
  /// ends it. [span] can't forget to. [isSystem] marks a system of the
  /// world.
  void begin(String name, {bool isSystem = false}) {
    if (!_open) return;
    if (_length + ProfileFrame.stride > _spans.length) {
      _spans = Int32List(_spans.length * 2)..setAll(0, _spans);
    }
    _spans
      ..[_length] = _ids[name] ??= _named(name)
      ..[_length + 1] = _clock.elapsedMicroseconds - _startUs
      ..[_length + 2] = -1
      ..[_length + 3] = _stack.length | (isSystem ? ProfileFrame.systemBit : 0);
    _stack.add(_length);
    _length += ProfileFrame.stride;
  }

  int _named(String name) {
    _names.add(name);
    return _names.length - 1;
  }

  /// Ends the piece begun last.
  void end() {
    if (!_open || _stack.isEmpty) return;
    final at = _stack.removeLast();
    _spans[at + 2] = _clock.elapsedMicroseconds - _startUs - _spans[at + 1];
  }

  /// Adds [n] to the frame's number called [name].
  void count(String name, int n) {
    if (!_open) return;
    _counters[name] = (_counters[name] ?? 0) + n;
  }

  /// A new frame begins, ending the one before: what draws comes after
  /// what moves, so the engine says when a frame begins, not when it ends.
  @internal
  void beginFrame() {
    _close();
    if (!_recording) return;
    _open = true;
    _startUs = _clock.elapsedMicroseconds;
    _stampUs = Timeline.now;
  }

  void _close() {
    if (!_open) return;
    // What a failure left open lasted until now.
    while (_stack.isNotEmpty) {
      end();
    }
    _open = false;
    _frames.add(
      ProfileFrame.packed(
        number: _recorded++,
        startUs: _stampUs,
        names: _names,
        packed: Int32List.fromList(Int32List.sublistView(_spans, 0, _length)),
        counters: _counters,
      ),
    );
    _length = 0;
    _counters = {};
    while (_frames.length > capacity) {
      _frames.removeFirst();
    }
  }

  /// Flutter's times for the frame it built from [startUs] to [endUs], which
  /// come a moment after it. By when, not by number: the number a tick is
  /// told is not the one its times come under.
  @internal
  void timed({
    required int startUs,
    required int endUs,
    required double rasterMs,
  }) {
    // Late, but not by much: looked for from the newest back.
    for (final frame in _frames.toList().reversed) {
      if (frame.startUs > endUs) continue;
      if (frame.startUs >= startUs) {
        frame
          ..uiMs = (endUs - startUs) / 1000
          ..rasterMs = rasterMs;
      }
      return;
    }
  }

  /// The frames kept as a recording called [name], to save or compare.
  ProfileCapture capture(String name, {Map<String, String> about = const {}}) =>
      ProfileCapture(
        name: name,
        frames: _frames.toList(),
        about: {...this.about, ...about},
      );
}
