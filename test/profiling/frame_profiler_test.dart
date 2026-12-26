// What a frame's time goes on: pieces inside pieces, the engine's own and a
// game's; a recording saved, opened and compared; and the service that
// answers a profiler elsewhere.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

final class _Pool extends MemoryPool {
  _Pool() : super('levels', maxBytes: 900);

  @override
  int get bytes => 700;

  @override
  int free(int? bytes) => 0;

  @override
  List<MemoryUse> largest(int count) => const [
    MemoryUse('assets/town.png', 500),
    MemoryUse('assets/cave.png', 200, used: false),
  ].take(count).toList();
}

final class _Busy extends System {
  _Busy({this.fails = false});

  final bool fails;

  @override
  List<Type> get requiredComponents => const [];

  @override
  void update(double deltaTime) {
    world.profiler.span('Think', () {
      final clock = Stopwatch()..start();
      while (clock.elapsedMicroseconds < 300) {}
      world.profiler.count('Thoughts', 2);
      if (fails) throw StateError('no idea');
    });
  }
}

Matcher _inside(ProfileSpan outer) => isA<ProfileSpan>()
    .having((s) => s.startMs, 'start', greaterThanOrEqualTo(outer.startMs))
    .having((s) => s.endMs, 'end', lessThanOrEqualTo(outer.endMs + 0.002))
    .having((s) => s.depth, 'depth', outer.depth + 1);

void main() {
  group('the recorder', () {
    test('keeps pieces inside pieces, the last frames only', () {
      final profiler = FrameProfiler(capacity: 3)..start();
      for (var i = 0; i < 5; i++) {
        profiler
          ..beginFrame()
          ..begin('A')
          ..begin('B')
          ..end()
          ..begin('C')
          ..end()
          ..end()
          ..begin('D')
          ..end();
      }
      profiler.stop();
      expect(profiler.recorded, 5);
      expect([for (final f in profiler.frames) f.number], [2, 3, 4]);
      final spans = profiler.last!.spans;
      expect(
        [for (final s in spans) (s.name, s.depth)],
        [('A', 0), ('B', 1), ('C', 1), ('D', 0)],
      );
      expect(spans[1], _inside(spans[0]));
      expect(profiler.last!.workMs, closeTo(spans[0].ms + spans[3].ms, 1e-9));

      // Flutter's times find their frame, and only it: the one that began
      // while Flutter built its own.
      final began = [for (final f in profiler.frames) f.startUs];
      profiler
        ..timed(startUs: 0, endUs: began.first - 1, rasterMs: 9)
        ..timed(startUs: began.last + 1, endUs: began.last + 9, rasterMs: 9);
      expect(profiler.frames.every((f) => f.rasterMs == null), isTrue);
      profiler.timed(
        startUs: began.last,
        endUs: began.last + 4000,
        rasterMs: 7,
      );
      expect(profiler.last!.rasterMs, 7);
      expect(profiler.last!.uiMs, 4);
      expect(profiler.frames.first.rasterMs, isNull);
    });

    test('off, it runs the work and keeps nothing', () {
      final profiler = FrameProfiler()..beginFrame();
      expect(profiler.span('A', () => 3), 3);
      profiler
        ..count('n', 1)
        ..end()
        ..beginFrame();
      expect(profiler.frames, isEmpty);
    });

    test('a piece a failure left open ends with its frame', () {
      final profiler = FrameProfiler()
        ..start()
        ..beginFrame()
        ..begin('A')
        ..begin('B')
        ..beginFrame();
      final spans = profiler.frames.single.spans;
      expect(spans.length, 2);
      expect(spans.every((s) => s.ms >= 0), isTrue);
      expect(spans[1], _inside(spans[0]));
    });
  });

  group('an engine', () {
    late Engine engine;

    setUp(() async {
      engine = Engine(
        config: const EngineConfig(defaultSystems: DefaultSystems.headless),
      );
      await engine.initialize();
    });
    tearDown(() => engine.dispose());

    void run(int frames) {
      for (var i = 0; i <= frames; i++) {
        engine.gameLoop.tick(Duration(microseconds: i * 16667));
      }
    }

    test('records its steps, its systems, and what they mark', () {
      engine.world.addSystem(_Busy());
      engine
        ..start()
        ..profiler.start();
      run(4);
      engine.profiler.stop();
      final frame = engine.profiler.last!;
      expect(frame.steps, 1);
      final step = frame.spans.singleWhere((s) => s.name == ProfileFrame.step);
      final busy = frame.spans.singleWhere((s) => s.name == '_Busy');
      final think = frame.spans.singleWhere((s) => s.name == 'Think');
      expect(busy.isSystem, isTrue);
      expect(think, _inside(busy));
      expect(busy.startMs, greaterThanOrEqualTo(step.startMs));
      expect(frame.systems['_Busy'], greaterThan(0.29));
      expect(frame.updateMs, greaterThanOrEqualTo(frame.systems['_Busy']!));
      expect(frame.counters['Thoughts'], 2);
      expect(frame.counters, contains('Entities'));
      expect(frame.spans.map((s) => s.name), contains('Plugins'));
      expect(frame.parts.keys, containsAll(['_Busy', 'Plugins']));
      expect(frame.parts.keys, isNot(contains(ProfileFrame.step)));
      expect(frame.isPaused, isFalse);
      engine
        ..profiler.start()
        ..pause();
      run(2);
      engine.profiler.stop();
      expect(engine.profiler.last!.isPaused, isTrue);
    });

    test('goes on after a system that throws', () {
      engine.world.addSystem(_Busy(fails: true));
      engine
        ..start()
        ..profiler.start();
      engine.gameLoop.tick(Duration.zero);
      expect(
        () => engine.gameLoop.tick(const Duration(microseconds: 16667)),
        throwsStateError,
      );
      engine.gameLoop.tick(const Duration(microseconds: 16667 + 1));
      engine.profiler.stop();
      final frame = engine.profiler.frames.elementAt(1);
      expect(frame.spans.map((s) => s.name), contains('Think'));
      for (final span in frame.spans) {
        expect(span.ms, greaterThanOrEqualTo(0), reason: '$span');
      }
    });

    test('answers a profiler, all of it JSON', () async {
      Future<Map<String, Object?>> ask(
        String question, [
        Map<String, String> args = const {},
      ]) async =>
          jsonDecode(
                jsonEncode(await engine.profilerService.handle(question, args)),
              )
              as Map<String, Object?>;

      expect((await ask('info'))['recording'], isFalse);
      expect((await ask('record', {'on': 'true'}))['recording'], isTrue);
      engine.world.addSystem(_Busy());
      engine.start();
      run(5);
      final all = await ask('frames');
      final frames = ProfileCapture.framesFromJson(all);
      expect(frames.length, 5);
      expect(frames.last.systems['_Busy'], greaterThan(0.29));
      final later = ProfileCapture.framesFromJson(
        await ask('frames', {'since': '${frames[3].number}'}),
      );
      expect([for (final f in later) f.number], [3, 4]);

      engine.memory.add(_Pool());
      final report = MemoryReport.fromJson(await ask('memory'));
      final pool = report.pools.firstWhere((p) => p.stats.name == 'levels');
      expect((pool.stats.bytes, pool.stats.maxBytes), (700, 900));
      expect(
        [for (final use in pool.largest) (use.name, use.bytes, use.used)],
        [('assets/town.png', 500, true), ('assets/cave.png', 200, false)],
      );

      // What only a 3-D game answers, and what a game adds.
      expect((await ask('gpu'))['error'], isNotNull);
      engine.profiler.answers['cars'] = (_) async => {'cars': 12};
      expect(await ask('cars'), {'cars': 12});
      await engine.dispose();
      expect((await ask('info'))['error'], 'The game has ended');
    });

    testWidgets('its view adds the drawing', (tester) async {
      engine
        ..start()
        ..profiler.start();
      await tester.pumpWidget(
        MaterialApp(home: GameWidget(engine: engine, showFPS: false)),
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
      engine.profiler.stop();
      final drawn = engine.profiler.frames.where((f) => f.drawMs > 0);
      expect(drawn, isNotEmpty);
      final names = [for (final s in drawn.last.spans) s.name];
      expect(
        names.indexOf(ProfileFrame.step),
        lessThan(names.indexOf(ProfileFrame.draw)),
      );
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('a recording', () {
    ProfileCapture made(String name, List<double> physics, {double? ai}) {
      final profiler = FrameProfiler()..start();
      final clock = Stopwatch();
      void spin(double ms) {
        clock
          ..reset()
          ..start();
        while (clock.elapsedMicroseconds < ms * 1000) {}
      }

      for (final ms in physics) {
        profiler
          ..beginFrame()
          ..begin(ProfileFrame.step)
          ..begin('Physics', isSystem: true);
        spin(ms);
        profiler.end();
        if (ai != null) {
          profiler.begin('AI', isSystem: true);
          spin(ai);
          profiler.end();
        }
        profiler.end();
      }
      profiler
        ..stop()
        ..about['Graphics'] = 'vulkan';
      return profiler.capture(name, about: {'Level': 'town'});
    }

    test('is the same once saved and opened', () {
      final before = made('Town', [0.2, 0.4]);
      before.frames.first
        ..uiMs = 3.5
        ..rasterMs = 6;
      final after = ProfileCapture.fromJson(
        jsonDecode(jsonEncode(before.toJson())) as Map<String, Object?>,
      );
      expect(after.name, 'Town');
      expect(after.about, {'Graphics': 'vulkan', 'Level': 'town'});
      expect(after.frames.length, 2);
      expect(after.frames.first.rasterMs, 6);
      for (final (i, frame) in before.frames.indexed) {
        expect('${after.frames[i].spans}', '${frame.spans}');
        expect(after.frames[i].systems, frame.systems);
      }
      // Of two recorders, whose names count differently, all the same.
      final both = ProfileCapture(
        name: 'both',
        frames: [
          ...made('a', [0.1], ai: 0.1).frames,
          ...before.frames,
        ],
      );
      final again = ProfileCapture.fromJson(
        jsonDecode(jsonEncode(both.toJson())) as Map<String, Object?>,
      );
      expect(
        [for (final f in again.frames) '${f.spans}'],
        [for (final f in both.frames) '${f.spans}'],
      );
      expect(
        () => ProfileCapture.fromJson(const {
          'profile': 1,
          'name': 'x',
          'names': <String>[],
          'frames': [
            {'n': 1, 't': 2, 'spans': '#'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => ProfileCapture.fromJson(const {'budgetMs': 16}),
        throwsFormatException,
      );
      expect(
        () => ProfileCapture.fromJson(const {'profile': 1, 'name': 3}),
        throwsFormatException,
      );
    });

    test('is compared piece by piece, what changed most first', () {
      final difference = ProfileCapture.compare(
        made('before', [0.3, 0.3]),
        made('after', [0.3, 0.3], ai: 1),
      );
      expect(difference.map((d) => d.name).take(2), {ProfileFrame.step, 'AI'});
      final ai = difference.firstWhere((d) => d.name == 'AI');
      expect((ai.before, ai.share), (null, null));
      expect(ai.ms, greaterThan(0.99));
      final physics = difference.firstWhere((d) => d.name == 'Physics');
      expect(physics.ms.abs(), lessThan(0.3));
    });

    test('has an average, a median, and what the worst frames are', () {
      final stat = ProfileStat.of([
        for (var i = 1; i <= 100; i++) i.toDouble(),
      ])!;
      expect(stat.average, 50.5);
      expect(stat.median, closeTo(50, 1));
      expect(stat.p95, closeTo(95, 1));
      expect(stat.worst, 100);
      expect(ProfileStat.of(const []), isNull);
    });
  });
}
