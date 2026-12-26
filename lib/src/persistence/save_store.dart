/// Where saved games are kept.
library;

import 'package:just_storage/just_storage.dart';

import '../storage/engine_storage.dart' as engine_storage;

/// Keeps saved games: a short head each, all of them quick to list, and
/// the game itself, read only when it is loaded.
///
/// `SaveGames` uses [SaveStore.standard] unless it is given another: a
/// [MemorySaveStore] in a test, or one of the game's own that keeps them in
/// a cloud.
abstract interface class SaveStore {
  /// The device's: files in the app's support folder (each written whole or
  /// not at all, so a crash leaves the old one), the browser's storage on
  /// the web.
  factory SaveStore.standard() = _DeviceSaveStore;

  /// Every slot's head, by slot.
  Future<Map<String, String>> heads();

  /// The game in [slot], or null.
  Future<String?> read(String slot);

  /// Keeps [game], with its [head], in [slot].
  Future<void> write(String slot, {required String head, required String game});

  /// Empties [slot].
  Future<void> delete(String slot);
}

/// Saved games in memory: they go with the app. For tests.
final class MemorySaveStore implements SaveStore {
  final Map<String, (String, String)> _slots = {};

  @override
  Future<Map<String, String>> heads() async => {
    for (final MapEntry(:key, :value) in _slots.entries) key: value.$1,
  };

  @override
  Future<String?> read(String slot) async => _slots[slot]?.$2;

  @override
  Future<void> write(
    String slot, {
    required String head,
    required String game,
  }) async => _slots[slot] = (head, game);

  @override
  Future<void> delete(String slot) async => _slots.remove(slot);
}

/// One storage for the heads, and one for each game: listing the slots
/// reads no game, and saving one writes no other.
final class _DeviceSaveStore implements SaveStore {
  static const String _game = 'game';

  Future<JustStandardStorage>? _opening;
  Future<JustStandardStorage> get _heads async {
    try {
      return await (_opening ??= engine_storage.openSaves());
    } on Object {
      _opening = null; // Tried again next time.
      rethrow;
    }
  }

  @override
  Future<Map<String, String>> heads() async => (await _heads).readAll();

  @override
  Future<String?> read(String slot) =>
      engine_storage.withSave(slot, (storage) => storage.read(_game));

  @override
  Future<void> write(
    String slot, {
    required String head,
    required String game,
  }) async {
    // The game first: a head never names a game that is not there.
    await engine_storage.withSave(
      slot,
      (storage) => storage.write(_game, game),
    );
    await (await _heads).write(slot, head);
  }

  @override
  Future<void> delete(String slot) async {
    await (await _heads).delete(slot);
    await engine_storage.withSave(slot, (storage) => storage.clear());
  }
}
