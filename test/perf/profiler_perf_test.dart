@Tags(['perf'])
library;

// What recording costs the game it records: off, and on.
//
//   flutter test --tags perf --run-skipped test/perf/profiler_perf_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  test('a span costs little, and next to nothing when off', () {
    final profiler = FrameProfiler();
    const frames = 2000, spans = 50;
    double usPerSpan() {
      final clock = Stopwatch()..start();
      for (var f = 0; f < frames; f++) {
        profiler.beginFrame();
        for (var i = 0; i < spans; i++) {
          profiler
            ..begin('Piece')
            ..end();
        }
      }
      return clock.elapsedMicroseconds / (frames * spans);
    }

    usPerSpan();
    final off = usPerSpan();
    profiler.start();
    usPerSpan();
    final on = usPerSpan();
    // ignore: avoid_print
    print(
      'a span: ${(off * 1000).toStringAsFixed(1)} ns off, '
      '${(on * 1000).toStringAsFixed(0)} ns on',
    );
    expect(off, lessThan(0.1));
    expect(on, lessThan(2));
  });
}
