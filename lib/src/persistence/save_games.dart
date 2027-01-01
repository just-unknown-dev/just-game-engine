/// Saving and loading a game.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:just_deflate/just_deflate.dart';
import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';
import '../ecs/serialization/entity_state.dart';
import '../scenes/scenes.dart';
import 'game_variables.dart';
import 'save_slot.dart';
import 'save_store.dart';
import 'world_snapshot.dart';

/// When a game saves itself; see [SaveGames.autosave].
final class AutosaveSettings {
  /// Every [every] of play (null: never by the clock) and at checkpoints,
  /// the last [keep] of them kept.
  const AutosaveSettings({
    this.every = const Duration(minutes: 5),
    this.atCheckpoints = true,
    this.keep = 3,
  }) : assert(keep > 0, 'Keep at least one autosave.');

  /// How much play is between two of them; null for no clock.
  final Duration? every;

  /// Whether reaching a checkpoint saves.
  final bool atCheckpoints;

  /// How many are kept: `auto_1` to `auto_<keep>`, the oldest replaced.
  final int keep;
}

/// A game was saved ([slot]).
final class GameSavedEvent extends GameEvent {
  /// The game in [slot] is kept.
  GameSavedEvent(this.slot);

  /// What was saved.
  final SaveSlot slot;
}

/// A saved game was put back ([slot]); the world is as it was then.
final class GameLoadedEvent extends GameEvent {
  /// The game in [slot] is in the world.
  GameLoadedEvent(this.slot);

  /// What was loaded.
  final SaveSlot slot;
}

/// A game that could not be saved or loaded, and why.
final class SaveException implements Exception {
  /// [slot] failed: [message].
  const SaveException(this.slot, this.message, {this.cause});

  /// The slot.
  final String slot;

  /// What went wrong, for the developer.
  final String message;

  /// What was thrown, if anything was.
  final Object? cause;

  @override
  String toString() =>
      'SaveException($slot): $message${cause == null ? '' : ' ($cause)'}';
}

/// Saves and loads the game: the level's state, the game's variables and
/// whatever has a [SavePart], in slots with a title and a picture.
///
/// `engine.saves`. In the level, give what the player changes a
/// [SaveIdComponent]; the rest comes back as the level's file has it.
///
/// ```dart
/// engine.saves
///   ..level = 'harbour'
///   ..autosave = const AutosaveSettings();
/// await engine.saves.save('slot_1', title: 'The harbour');
///
/// for (final slot in await engine.saves.slots()) {
///   print('${slot.title}, ${slot.playTime.inMinutes} min');
/// }
/// await engine.saves.load('slot_1');
/// ```
///
/// What is saved is taken at once, between two frames; writing it out goes
/// on beside the game. Saves run one after another, in the order asked for.
final class SaveGames {
  /// Saved games of [world], kept in [store] (the device's when null).
  SaveGames({World? world, SaveStore? store}) : _world = world, _store = store;

  World? _world;
  SaveStore? _store;

  /// The world saved and loaded: the engine's.
  World get world =>
      _world ??
      (throw StateError(
        'SaveGames has no world yet: it is there once the engine is '
        'initialized.',
      ));
  set world(World value) => _world = value;

  /// Where saved games are kept. Set another before the first is saved.
  SaveStore get store => _store ??= SaveStore.standard();
  set store(SaveStore value) => _store = value;

  /// The level the player is in, by its scene's name. Set it as a level
  /// opens; [load] opens the one the saved game names. Empty for a game
  /// with one level it opens itself.
  String level = '';

  /// Opens a level for [load]: by default the world is cleared and
  /// `assets/scenes/<level>.scene.json` loaded into it. Replace it when a
  /// level needs more, such as what the game spawns.
  Future<void> Function(World world, String level) openLevel = _openScene;

  static Future<void> _openScene(World world, String level) async {
    world.destroyAllEntities();
    await SceneLoader.loadAsset(world, SceneAssets.pathFor(level));
  }

  /// How long this game has been played, over every session.
  Duration playTime = Duration.zero;

  /// The version of what the game keeps. Raise it when that changes, and
  /// say in [migrations] how an older game becomes a newer one.
  int gameVersion = 1;

  /// By the version a game was saved with: makes it one of the next. A
  /// version without a step needs none.
  final Map<int, void Function(Map<String, dynamic> game)> migrations = {};

  /// What has a part in a saved game, beside the world's systems.
  final List<SavePart> parts = [];

  /// When the game saves itself; null (the default) for never.
  AutosaveSettings? autosave;

  /// Whether the game may save itself now: not in a fight, say. Asked
  /// again each step until it may.
  bool Function()? canAutosave;

  /// How wide the picture a slot shows is, in pixels.
  int pictureWidth = 320;

  /// Takes the picture a slot shows. The engine's draws the next frame
  /// small.
  Future<Uint8List?> Function()? takePicture;

  /// The last error of a save nobody waited for (an autosave).
  Object? lastError;

  Future<void> _last = Future.value();
  double _sinceAutosave = 0;
  bool _autosaveDue = false;
  bool _loading = false;

  /// Whether a game is being loaded.
  bool get isLoading => _loading;

  GameVariables get _variables => world.context.variables;

  Iterable<SavePart> get _allParts => [
    ...world.systems.whereType<SavePart>(),
    ...parts,
  ];

  final Map<String, Map<String, dynamic>> _visited = {};

  /// Leaves [level] for [to], and opens that one as the player left it: a
  /// door opened in either stays open. A level seen for the first time is
  /// as its file has it.
  ///
  /// Whatever goes along (the player's health, what they carry) belongs in
  /// the game's variables or a [SavePart]; put the player where they come
  /// in once this is done.
  Future<void> goTo(String to) async {
    if (_loading) throw StateError('A level is being loaded.');
    if (level.isNotEmpty) _visited[level] = WorldSnapshot.take(world);
    _loading = true;
    try {
      await openLevel(world, to);
      level = to;
      await WorldSnapshot.restore(world, _visited.remove(to) ?? _asNew);
    } finally {
      _loading = false;
    }
  }

  static const Map<String, dynamic> _asNew = {'version': SceneFormat.current};

  /// The game as it is now, as JSON values: what [save] keeps, for a game
  /// that keeps it elsewhere.
  /// It stays as it is while the game goes on.
  Map<String, dynamic> capture() => _captured(WorldSnapshot.take(world));

  /// The game as it is now, kept in memory to come back to: a retry.
  /// Quicker than [capture], and the game may go on meanwhile.
  SavedMoment mark() =>
      SavedMoment._(this, level, _captured(WorldSnapshot.shotOf(world)));

  /// Whether [other] is the world these are saved games of.
  bool isOf(World other) => identical(other, _world);

  Map<String, dynamic> _captured(Map<String, dynamic> state) => {
    'format': 1,
    'gameVersion': gameVersion,
    'level': level,
    'playSeconds': playTime.inMilliseconds / 1000,
    'variables': _variables.toMap(),
    'world': state,
    if (_visited.isNotEmpty) 'levels': {..._visited},
    'parts': {
      for (final p in _allParts)
        p.saveName: ?EntityState.detached(p.saveState()),
    },
  };

  /// Puts [game] ([capture]'s) back: opens its level, then sets what was
  /// saved. With [reopen] false the level stays as it is and only what
  /// differs from [game] is set: quicker, for a retry on the spot.
  ///
  /// In a level that streams, wait for `loadAround` with `fast: true` where
  /// the player is before play goes on.
  Future<void> restore(Map<String, dynamic> game, {bool reopen = true}) async {
    final format = game['format'];
    if (format is! int || game['world'] is! Map) {
      throw const FormatException('Not a saved game.');
    }
    if (format > 1) {
      throw FormatException(
        'Saved by a newer version of the engine (format $format).',
      );
    }
    final saved = game['gameVersion'] as int? ?? 1;
    if (saved > gameVersion) {
      throw FormatException(
        'Saved by a newer version of the game ($saved; this is $gameVersion).',
      );
    }
    for (var v = saved; v < gameVersion; v++) {
      migrations[v]?.call(game);
    }
    _loading = true;
    try {
      _variables.loadFromMap(
        (game['variables'] as Map? ?? const {}).cast<String, dynamic>(),
      );
      playTime = Duration(
        milliseconds: ((game['playSeconds'] as num? ?? 0) * 1000).round(),
      );
      final to = game['level'] as String? ?? '';
      if (reopen && to.isNotEmpty) {
        await openLevel(world, to);
      }
      level = to;
      _visited
        ..clear()
        ..addAll({
          for (final MapEntry(:key, :value)
              in (game['levels'] as Map? ?? const {}).entries)
            '$key': (value as Map).cast<String, dynamic>(),
        });
      await WorldSnapshot.restore(
        world,
        (game['world'] as Map).cast<String, dynamic>(),
      );
      final states = game['parts'] as Map? ?? const {};
      for (final p in _allParts) {
        p.restoreState(states[p.saveName]);
      }
      _sinceAutosave = 0;
      _autosaveDue = false;
    } finally {
      _loading = false;
    }
  }

  /// Saves the game in [slot] (letters, digits, `_` and `-`), replacing
  /// what is there. [title] and [info] are for the game's own menu; a
  /// [picture] of the game is taken unless it is false.
  ///
  /// Throws a [SaveException] when it could not be kept; what was in the
  /// slot is then still there.
  Future<SaveSlot> save(
    String slot, {
    String title = '',
    Map<String, dynamic> info = const {},
    bool picture = true,
  }) => _save(slot, title: title, info: info, picture: picture);

  Future<SaveSlot> _save(
    String slot, {
    String title = '',
    Map<String, dynamic> info = const {},
    bool picture = true,
    bool auto = false,
  }) {
    _check(slot);
    if (_loading) {
      return Future.error(SaveException(slot, 'A game is being loaded.'));
    }
    // Now, all of it; what follows may take its time.
    final packed = _packed(_captured(WorldSnapshot.shotOf(world)))..ignore();
    final shot = (picture ? takePicture?.call() : null)?..ignore();
    final head = SaveSlot(
      slot: slot,
      savedAt: DateTime.now(),
      title: title,
      level: level,
      playTime: playTime,
      gameVersion: gameVersion,
      isAutosave: auto,
      info: info,
    );
    return _queued(() async {
      try {
        Uint8List? image;
        try {
          image = await shot;
        } on Object catch (error) {
          debugPrint('SaveGames: no picture for $slot: $error');
        }
        final kept = SaveSlot(
          slot: slot,
          savedAt: head.savedAt,
          title: head.title,
          level: head.level,
          playTime: head.playTime,
          gameVersion: head.gameVersion,
          isAutosave: auto,
          info: info,
          picture: image,
        );
        await store.write(slot, head: kept.encode(), game: await packed);
        if (_world case final world?) world.events.fire(GameSavedEvent(kept));
        return kept;
      } on Object catch (error, stack) {
        Error.throwWithStackTrace(
          SaveException(slot, 'It could not be saved.', cause: error),
          stack,
        );
      }
    });
  }

  /// Loads the game in [slot] ([restore]).
  ///
  /// Throws a [SaveException] when there is none, or it can't be read or
  /// was saved by a newer version; the game that runs is then as it was,
  /// unless its level had been closed already.
  Future<SaveSlot> load(String slot) {
    _check(slot);
    return _queued(() async {
      try {
        final text = await store.read(slot);
        if (text == null) {
          throw SaveException(slot, 'There is no saved game.');
        }
        final game = await compute(_unpack, text);
        await restore(game);
        final head =
            SaveSlot.decode(slot, (await store.heads())[slot] ?? '') ??
            SaveSlot(
              slot: slot,
              savedAt: DateTime.now(),
              level: level,
              playTime: playTime,
            );
        world.events.fire(GameLoadedEvent(head));
        return head;
      } on SaveException {
        rethrow;
      } on Object catch (error, stack) {
        Error.throwWithStackTrace(
          SaveException(slot, 'It could not be loaded.', cause: error),
          stack,
        );
      }
    });
  }

  /// Every saved game, the newest first.
  Future<List<SaveSlot>> slots() => _queued(() async {
    final heads = await store.heads();
    return [
      for (final MapEntry(:key, :value) in heads.entries)
        ?SaveSlot.decode(key, value),
    ]..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  });

  /// Empties [slot]; nothing happens when it is.
  Future<void> delete(String slot) {
    _check(slot);
    return _queued(() => store.delete(slot));
  }

  /// Starts a game from nothing: no variables, no time played. The game
  /// opens its first level.
  void newGame() {
    _variables.clear();
    playTime = Duration.zero;
    level = '';
    _visited.clear();
    _sinceAutosave = 0;
    _autosaveDue = false;
    for (final p in _allParts) {
      p.restoreState(null);
    }
  }

  /// Saves the game by itself now, in the oldest of the autosave slots.
  Future<SaveSlot> autosaveNow() async {
    final keep = (autosave ?? const AutosaveSettings()).keep;
    final there = {
      for (final s in await slots())
        if (s.isAutosave) s.slot: s.savedAt,
    };
    var into = 'auto_1';
    DateTime? oldest;
    for (var i = 1; i <= keep; i++) {
      final at = there['auto_$i'];
      if (at == null) {
        into = 'auto_$i';
        break;
      }
      if (oldest == null || at.isBefore(oldest)) {
        oldest = at;
        into = 'auto_$i';
      }
    }
    return _save(into, auto: true);
  }

  /// A checkpoint of [of] was reached: the game saves itself after this
  /// step, when [autosave] says so.
  void checkpointReached(World of) {
    if (identical(of, _world) && (autosave?.atCheckpoints ?? false)) {
      _autosaveDue = true;
    }
  }

  /// A step of play, [deltaTime] seconds. The engine calls it.
  @internal
  void update(double deltaTime) {
    if (_loading) return;
    playTime += Duration(microseconds: (deltaTime * 1e6).round());
    final settings = autosave;
    if (settings == null) return;
    _sinceAutosave += deltaTime;
    final every = settings.every;
    if (every != null && _sinceAutosave * 1e6 >= every.inMicroseconds) {
      _autosaveDue = true;
    }
    if (!_autosaveDue || !(canAutosave?.call() ?? true)) return;
    _autosaveDue = false;
    _sinceAutosave = 0;
    unawaited(
      autosaveNow().then<void>(
        (_) => lastError = null,
        onError: (Object error) {
          lastError = error;
          debugPrint('SaveGames: the autosave failed: $error');
        },
      ),
    );
  }

  Future<T> _queued<T>(Future<T> Function() work) {
    final done = _last.then((_) => work());
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  static final RegExp _name = RegExp(r'^[A-Za-z0-9_-]{1,64}$');

  static void _check(String slot) {
    if (!_name.hasMatch(slot)) {
      throw ArgumentError.value(
        slot,
        'slot',
        'is not a slot: use up to 64 letters, digits, "_" and "-"',
      );
    }
  }

  // Fast rather than small: a game is saved while it is played.
  static const ZlibCodec _zlib = ZlibCodec(level: 1);
  static const String _mark = 'JGS1:';

  /// [game] as the store keeps it. It is written out a few milliseconds at
  /// a time: handing all of it to another isolate at once would copy it, and
  /// a big level's would hold up the game for longer than taking it did.
  static Future<String> _packed(Map<String, dynamic> game) async {
    final out = BytesBuilder(copy: false);
    final spent = Stopwatch()..start();
    for (final piece in _pieces(JsonUtf8Encoder(), game, 0)) {
      out.add(piece);
      if (spent.elapsedMilliseconds < 3) continue;
      await Future<void>.delayed(const Duration(milliseconds: 3));
      spent.reset();
    }
    return compute(_pack, out.takeBytes());
  }

  /// [value] as JSON, in pieces: what holds much is gone into, down to one
  /// entity.
  static Iterable<List<int>> _pieces(
    JsonUtf8Encoder json,
    Object? value,
    int depth,
  ) sync* {
    const comma = 0x2C;
    if (depth < 5 && value is Map<String, dynamic>) {
      var first = true;
      yield const [0x7B]; // {
      for (final MapEntry(:key, :value) in value.entries) {
        if (!first) yield const [comma];
        first = false;
        yield utf8.encode('${jsonEncode(key)}:');
        yield* _pieces(json, value, depth + 1);
      }
      yield const [0x7D]; // }
    } else if (depth < 5 && value is List && value.length > 16) {
      yield const [0x5B]; // [
      for (var i = 0; i < value.length; i++) {
        if (i > 0) yield const [comma];
        yield json.convert(value[i]);
      }
      yield const [0x5D]; // ]
    } else {
      yield json.convert(value);
    }
  }

  static String _pack(Uint8List json) =>
      '$_mark${base64Encode(_zlib.encode(json))}';

  static Map<String, dynamic> _unpack(String text) {
    final json = text.startsWith(_mark)
        ? utf8.decode(_zlib.decode(base64Decode(text.substring(_mark.length))))
        : text;
    final game = jsonDecode(json);
    if (game is! Map<String, dynamic>) {
      throw const FormatException('Not a saved game.');
    }
    return game;
  }
}

/// The saved games of the engine whose context this is.
extension ContextSaveGames on EngineContext {
  /// Saves and loads the game; what `engine.saves` is.
  SaveGames get saves => slot(SaveGames, SaveGames.new);
}

/// The game as it was at one moment, kept in memory: [SaveGames.mark].
final class SavedMoment {
  SavedMoment._(this._saves, this.level, this._game);

  final SaveGames _saves;
  final Map<String, dynamic> _game;

  /// The level the player was in.
  final String level;

  /// Goes back there. The time played goes on; the level is opened again
  /// only when the player has left it.
  Future<void> restore() async {
    final played = _saves.playTime;
    await _saves.restore(
      (jsonDecode(jsonEncode(_game)) as Map).cast<String, dynamic>(),
      reopen: _saves.level != level,
    );
    _saves.playTime = played;
  }
}
