/// What an engine's missions share.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show MissionEffectData, MissionFile;

import '../ecs/ecs.dart';
import 'mission_effects.dart';
import 'mission_goals.dart';

/// Reads a mission by path.
typedef MissionLoader = Future<MissionFile> Function(String path);

/// What the missions of one engine share: the kinds of objectives
/// ([goals]) and effects ([effects]) there are, and the files read.
/// `context.missions`; [MissionSystem] plays them.
///
/// [MissionSystem]: see `mission_system.dart`.
final class MissionLibrary {
  /// For [context].
  MissionLibrary(EngineContext context) {
    loader = (path) async =>
        MissionFile.parse(await context.bundle.loadString(path));
  }

  /// The kinds of objectives.
  final MissionGoals goals = MissionGoals();

  /// The kinds of effects.
  final MissionEffects effects = MissionEffects();

  /// Reads a mission; from the game's assets unless replaced.
  late MissionLoader loader;

  final Map<String, MissionFile> _files = {};
  final Map<String, Future<MissionFile?>> _loading = {};

  /// The mission at [path], when it is loaded.
  MissionFile? file(String path) => _files[path];

  /// Reads the mission at [path], once; null when it cannot be read.
  Future<MissionFile?> load(String path) async {
    if (_files[path] case final file?) return file;
    return _loading[path] ??= () async {
      try {
        final file = await loader(path);
        // One put there meanwhile stays.
        return _files[path] ??= file;
      } catch (e) {
        debugPrint('Mission $path cannot be read: $e');
        return null;
      }
    }();
  }

  /// Has [file] be the mission at [path], from its next start.
  void put(String path, MissionFile file) => _files[path] = file;

  /// Forgets the mission at [path], so that it is read again.
  void drop(String path) {
    _files.remove(path);
    _loading.remove(path);
  }

  /// What is wrong with [file], for a person: its own faults, and types
  /// nobody made.
  List<String> validate(MissionFile file) => [
    ...file.validate(),
    for (final o in [...file.all, ...file.failWhen])
      if (o.type.isNotEmpty && !o.isGroup && !goals.has(o.type))
        'Objective "${o.id}" is a "${o.type}", which no one made.',
    for (final MissionEffectData e in [
      ...file.onStart,
      ...file.onDone,
      ...file.onFail,
      for (final o in file.all) ...o.onDone,
    ])
      if (e.type.isNotEmpty && !effects.has(e.type))
        'There is an effect "${e.type}", which no one made.',
  ];
}

/// An engine's missions.
extension ContextMissions on EngineContext {
  /// What this engine's missions share.
  MissionLibrary get missions =>
      slot(MissionLibrary, () => MissionLibrary(this));
}
