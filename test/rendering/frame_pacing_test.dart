// RenderingEngine.pacing: a GameWidget runs and draws the game on every
// refresh, or evenly on every few, set by hand or chosen by how the frames
// keep time (FramePacing.auto).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// 180 Hz.
const _refresh = 1e6 / 180;

Duration _at(int refreshes) =>
    Duration(microseconds: (refreshes * _refresh).round());

/// A machine at 180 Hz, with [pacing] on it.
class _Machine {
  _Machine(this.pacing);

  final FramePacing pacing;

  /// The refresh it is at.
  int vsync = 0;

  /// How many refreshes each frame that ran lasted on screen.
  final List<int> shown = [];
  int? _ranAt;

  /// [frames] frames run, each taking [busy] µs from its refresh to its
  /// end, of which the game measures [measured] (all of it by default);
  /// the next frame starts at the first refresh after one ends. Skipped
  /// refreshes cost nothing.
  void run(int busy, {int frames = 30, int? measured}) {
    var ran = 0;
    while (ran < frames) {
      final stamp = _at(vsync);
      if (pacing.shouldRun(stamp, _refresh)) {
        pacing.recordCost(stamp, measured ?? busy, _refresh);
        if (_ranAt case final at?) shown.add(vsync - at);
        _ranAt = vsync;
        ran++;
        vsync += (busy / _refresh).floor() + 1;
      } else {
        vsync++;
      }
    }
  }
}

/// Counts updates and draws.
class _Counting extends System {
  int updates = 0;
  int renders = 0;

  @override
  List<Type> get requiredComponents => const [];

  @override
  void update(double deltaTime) => updates++;

  @override
  void render(Canvas canvas, Size size) => renders++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FramePacing', () {
    test('runs every refresh by default', () {
      final pacing = FramePacing();
      expect([
        for (var i = 0; i < 5; i++) pacing.shouldRun(_at(i), _refresh),
      ], everyElement(isTrue));
    });

    test('runs evenly on every few refreshes; a late frame moves the beat', () {
      final pacing = FramePacing(vsyncs: 3);
      final ran = [
        for (final i in [0, 1, 2, 3, 4, 5, 7, 8, 9, 10])
          if (pacing.shouldRun(_at(i), _refresh)) i,
      ];
      // 6 never came (a long frame): 7 runs, and the beat is 7, 10.
      expect(ran, [0, 3, 7, 10]);
    });

    test('a second view asking about the same frame gets the same answer', () {
      final pacing = FramePacing(vsyncs: 2)..shouldRun(_at(0), _refresh);
      expect(pacing.shouldRun(_at(1), _refresh), isFalse);
      expect(pacing.shouldRun(_at(1), _refresh), isFalse);
      expect(pacing.shouldRun(_at(2), _refresh), isTrue);
      expect(pacing.shouldRun(_at(2), _refresh), isTrue);
    });

    test('a clock that starts again runs at once', () {
      final pacing = FramePacing(vsyncs: 4)..shouldRun(_at(100), _refresh);
      expect(pacing.shouldRun(_at(1), _refresh), isTrue);
    });

    test('no refresh rate is taken as 60 Hz', () {
      final pacing = FramePacing(vsyncs: 2)..shouldRun(Duration.zero, 0);
      expect(pacing.shouldRun(const Duration(milliseconds: 17), 0), isFalse);
      expect(pacing.shouldRun(const Duration(milliseconds: 33), 0), isTrue);
    });

    group('auto', () {
      test('frames that keep every refresh keep it', () {
        final machine = _Machine(FramePacing(auto: true))
          ..run(4000, frames: 300);
        expect(machine.pacing.vsyncs, 1);
        expect(machine.shown, everyElement(1));
      });

      test('frames that overrun one by turns get two, evenly', () {
        // A quarter of the frames take longer than a refresh: shown for one
        // refresh or two by turns.
        final machine = _Machine(FramePacing(auto: true));
        for (var i = 0; i < 20; i++) {
          machine
            ..run(4000, frames: 3)
            ..run(7000, frames: 1);
        }
        expect(machine.pacing.vsyncs, 2);
        machine.shown.clear();
        for (var i = 0; i < 20; i++) {
          machine
            ..run(4000, frames: 3)
            ..run(7000, frames: 1);
        }
        expect(machine.shown, everyElement(2));
      });

      test('adds a refresh at a time until frames keep the beat', () {
        final machine = _Machine(FramePacing(auto: true))
          ..run(12000, frames: 60);
        expect(machine.pacing.vsyncs, 2, reason: 'one at a time');
        machine.run(12000, frames: 60);
        expect(machine.pacing.vsyncs, 3);
        machine
          ..shown.clear()
          ..run(12000, frames: 120);
        expect(machine.pacing.vsyncs, 3);
        expect(machine.shown, everyElement(3));
      });

      test('one heavy moment moves nothing', () {
        final machine = _Machine(FramePacing(auto: true))
          ..run(4000)
          ..run(9000)
          ..run(4000)
          ..run(9000)
          ..run(4000);
        expect(machine.pacing.vsyncs, 1);
      });

      test('a frame late now and then changes nothing', () {
        final machine = _Machine(FramePacing(auto: true));
        for (var i = 0; i < 20; i++) {
          machine
            ..run(4000, frames: 14)
            ..run(9000, frames: 1);
        }
        expect(machine.pacing.vsyncs, 1);
      });

      test('comes down a refresh at a time once frames would fit it', () {
        final machine = _Machine(FramePacing(auto: true, vsyncs: 3))..run(2000);
        expect(machine.pacing.vsyncs, 3, reason: 'one window is not a while');
        machine.run(2000);
        expect(machine.pacing.vsyncs, 2);
        machine.run(2000, frames: 120);
        expect(machine.pacing.vsyncs, 1);
        machine
          ..shown.clear()
          ..run(2000, frames: 60);
        expect(machine.shown, everyElement(1));
      });

      test('frames that only just fit a refresh fewer are not tried on it', () {
        // 5.3 ms fits a refresh of 5.6 ms, but not with a tenth to spare.
        final machine = _Machine(FramePacing(auto: true, vsyncs: 2))
          ..run(5300, frames: 300);
        expect(machine.pacing.vsyncs, 2);
        expect(machine.shown, everyElement(2));
      });

      test('a try that overruns goes back, and waits longer each time', () {
        // The game measures 3 ms, yet each frame is busy for 7 ms in all (a
        // late start, another widget): a refresh fewer looks like it fits,
        // and doesn't.
        final machine = _Machine(FramePacing(auto: true, vsyncs: 2));
        final tries = <int>[];
        var was = machine.pacing.vsyncs;
        for (var window = 0; window < 60; window++) {
          machine.run(7000, measured: 3000);
          final now = machine.pacing.vsyncs;
          if (now < was) tries.add(window);
          was = now;
        }
        expect(machine.pacing.vsyncs, 2);
        expect(tries, [1, 6, 15, 32], reason: 'waits of 4, 8, then 16');
        for (var i = 2; i < tries.length; i++) {
          expect(
            tries[i] - tries[i - 1],
            greaterThan(tries[i - 1] - tries[i - 2]),
            reason: 'each wait longer than the last',
          );
        }
        final onTwo = machine.shown.where((n) => n == 2).length;
        expect(onTwo / machine.shown.length, greaterThan(0.9));
      });

      test('a try that keeps time is kept', () {
        final pacing = FramePacing(auto: true, vsyncs: 2);
        final machine = _Machine(pacing)..run(4000, frames: 120);
        expect(pacing.vsyncs, 1);
        machine.run(4000, frames: 300);
        expect(pacing.vsyncs, 1);
      });

      test('never spaces frames below minFrameRate', () {
        final pacing = FramePacing(auto: true);
        final machine = _Machine(pacing)..run(100000, frames: 300);
        expect(pacing.vsyncs, 3, reason: '60 frames a second at 180 Hz');
        pacing.minFrameRate = 25;
        machine.run(100000, frames: 600);
        expect(pacing.vsyncs, 7, reason: '25.7 frames a second');
        pacing.minFrameRate = 50;
        machine.run(100000);
        expect(pacing.vsyncs, 3, reason: 'down to it at once');
      });

      test('a refresh fewer is tried only where the drawing fits it', () {
        final pacing = FramePacing(auto: true, vsyncs: 2);
        final machine = _Machine(pacing);
        for (var i = 0; i < 10; i++) {
          for (var f = 0; f < 30; f++) {
            pacing.recordRaster(9000);
          }
          machine.run(2000);
        }
        expect(pacing.vsyncs, 2);
      });

      test('each frame counts once, whichever view tells it', () {
        // Frames that keep time and would fit one refresh: two windows
        // would bring it down. 29 frames told twice are not one.
        final pacing = FramePacing(auto: true, vsyncs: 2);
        for (var i = 0; i < 59; i++) {
          final stamp = _at(2 * i);
          pacing
            ..shouldRun(stamp, _refresh)
            ..recordCost(stamp, 1000, _refresh)
            ..shouldRun(stamp, _refresh)
            ..recordCost(stamp, 1000, _refresh);
        }
        expect(pacing.vsyncs, 2);
        final stamp = _at(118);
        pacing
          ..shouldRun(stamp, _refresh)
          ..recordCost(stamp, 1000, _refresh);
        expect(pacing.vsyncs, 1);
      });

      test('off, it hears nothing; reset forgets what it heard', () {
        final pacing = FramePacing();
        final machine = _Machine(pacing)..run(12000, frames: 120);
        expect(pacing.vsyncs, 1);
        pacing.auto = true;
        machine.run(12000, frames: 59);
        pacing.reset();
        machine.run(12000, frames: 59);
        expect(pacing.vsyncs, 1, reason: 'the window before was forgotten');
        machine.run(12000, frames: 1);
        expect(pacing.vsyncs, 2);
      });
    });
  });

  testWidgets('a GameWidget runs and draws on every second refresh', (
    tester,
  ) async {
    final engine = Engine();
    addTearDown(() => tester.runAsync(engine.dispose));
    await tester.runAsync(engine.initialize);
    final counting = _Counting();
    engine.world.addSystem(counting);
    engine.start();
    await tester.pumpWidget(
      MaterialApp(home: GameWidget(engine: engine, showFPS: false)),
    );
    final rate = tester.view.display.refreshRate;
    final refresh = rate > 0 ? 1e6 / rate : 1e6 / 60;
    final frame = Duration(microseconds: refresh.round());

    Future<void> frames(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(frame);
      }
    }

    await frames(5);
    counting
      ..renders = 0
      ..updates = 0;
    await frames(20);
    expect(counting.renders, 20);
    final every = counting.updates;

    engine.rendering.pacing.vsyncs = 2;
    await frames(1);
    counting
      ..renders = 0
      ..updates = 0;
    await frames(20);
    expect(counting.renders, 10);
    expect(
      counting.updates,
      closeTo(every, 2),
      reason: 'the game runs at the same speed',
    );

    engine.rendering.pacing.vsyncs = 1;
    counting.renders = 0;
    await frames(10);
    expect(counting.renders, 10);
  });
}
