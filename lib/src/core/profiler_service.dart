import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import '../ecs/ecs.dart';
import '../memory/memory.dart';
import '../profiling/profiling.dart';
import 'engine.dart';

/// Answers a profiler's questions about one [Engine], in JSON: asked by the
/// editor's Profiler in the same program with [handle], or from another
/// computer over the Dart VM service that debug and profile builds have. A
/// release build has none and answers nobody.
///
/// | Question | Answer |
/// |---|---|
/// | `info` | where it runs: `Device`, `Build`, `Graphics`, … |
/// | `record` with `on` | starts or stops [FrameProfiler] |
/// | `frames` with `since` | the frames from that number on |
/// | `memory` with `count` | a [MemoryReport] |
/// | `gpu` | what each part of a 3-D picture costs the GPU |
///
/// More are added with [FrameProfiler.answers], as 3-D graphics does.
final class ProfilerService {
  /// Answers for [engine].
  ProfilerService(this.engine);

  /// Whose frames, memory and picture.
  final Engine engine;

  /// What the names of the VM service's extensions begin with; one engine
  /// adds a number of its own.
  static const String extensionPrefix = 'ext.just_game_engine.profiler.';

  /// Answers [question]; [args] are strings, as the VM service passes them.
  Future<Map<String, Object?>> handle(
    String question, [
    Map<String, String> args = const {},
  ]) async {
    if (engine.isDisposed || !engine.isInitialized) {
      return const {'error': 'The game has ended'};
    }
    final profiler = engine.context.profiler;
    switch (question) {
      case 'info':
        return {
          'about': about,
          'recording': profiler.isRecording,
          'recorded': profiler.recorded,
        };
      case 'record':
        args['on'] == 'false' ? profiler.stop() : profiler.start();
        return {'recording': profiler.isRecording};
      case 'frames':
        final since = int.tryParse(args['since'] ?? '') ?? 0;
        return {
          'recorded': profiler.recorded,
          ...ProfileCapture.framesToJson(
            profiler.frames.where((f) => f.number >= since),
          ),
        };
      case 'memory':
        return MemoryReport.of(
          engine.memory,
          count: int.tryParse(args['count'] ?? '') ?? 200,
        ).toJson();
      default:
        final answer = profiler.answers[question];
        return answer == null
            ? {'error': 'This game has no answer to "$question"'}
            : await answer(args);
    }
  }

  /// Where and how the game runs, for a person.
  Map<String, String> get about => {
    'Device': defaultTargetPlatform.name,
    'Build': kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug',
    ...engine.context.profiler.about,
  };

  /// Offers the answers over the VM service, where there is one: in debug
  /// and profile builds. An extension can't be taken back, so it holds on
  /// to nothing: once the engine is gone it says so.
  @internal
  void offer() {
    if (kReleaseMode) return;
    final service = WeakReference(this);
    final name =
        '$extensionPrefix${identityHashCode(engine)}'
        '_${DateTime.now().microsecondsSinceEpoch}';
    developer.registerExtension(name, (_, args) async {
      final Map<String, Object?> answer;
      try {
        answer =
            await service.target?.handle(args['ask'] ?? 'info', args) ??
            const {'error': 'The game has ended'};
      } on Object catch (error) {
        return developer.ServiceExtensionResponse.error(
          developer.ServiceExtensionResponse.extensionError,
          '$error',
        );
      }
      return developer.ServiceExtensionResponse.result(jsonEncode(answer));
    });
  }
}

/// The profiler of the world's engine, for a system to mark its work with.
extension WorldProfiler on World {
  /// Records what each frame's time goes on.
  FrameProfiler get profiler => context.profiler;
}
