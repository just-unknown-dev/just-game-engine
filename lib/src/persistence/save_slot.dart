/// A saved game as a menu lists it.
library;

import 'dart:convert';
import 'dart:typed_data';

/// What is known of a saved game without loading it: enough for a "Load
/// game" screen.
final class SaveSlot {
  /// A saved game in [slot].
  const SaveSlot({
    required this.slot,
    required this.savedAt,
    this.title = '',
    this.level = '',
    this.playTime = Duration.zero,
    this.gameVersion = 1,
    this.isAutosave = false,
    this.info = const {},
    this.picture,
  });

  /// Its name in the store: `slot_1`, `auto_2`.
  final String slot;

  /// When it was saved.
  final DateTime savedAt;

  /// What the game called it.
  final String title;

  /// The level the player was in (`SaveGames.level`).
  final String level;

  /// How long the game had been played.
  final Duration playTime;

  /// The game's own save version then (`SaveGames.gameVersion`).
  final int gameVersion;

  /// Whether the game saved it by itself.
  final bool isAutosave;

  /// What else the game wants to show: a chapter, a character's level.
  final Map<String, dynamic> info;

  /// A small picture of the game then (PNG), or null.
  final Uint8List? picture;

  /// As it is kept.
  String encode() => jsonEncode({
    'savedAt': savedAt.toUtc().toIso8601String(),
    if (title.isNotEmpty) 'title': title,
    if (level.isNotEmpty) 'level': level,
    'playSeconds': playTime.inMilliseconds / 1000,
    'gameVersion': gameVersion,
    if (isAutosave) 'auto': true,
    if (info.isNotEmpty) 'info': info,
    if (picture != null) 'picture': base64Encode(picture!),
  });

  /// The head [encode] wrote for [slot]; null when it is not one.
  static SaveSlot? decode(String slot, String text) {
    try {
      final json = jsonDecode(text) as Map<String, dynamic>;
      final picture = json['picture'];
      return SaveSlot(
        slot: slot,
        savedAt: DateTime.parse(json['savedAt'] as String).toLocal(),
        title: json['title'] as String? ?? '',
        level: json['level'] as String? ?? '',
        playTime: Duration(
          milliseconds: ((json['playSeconds'] as num? ?? 0) * 1000).round(),
        ),
        gameVersion: json['gameVersion'] as int? ?? 1,
        isAutosave: json['auto'] == true,
        info: (json['info'] as Map?)?.cast<String, dynamic>() ?? const {},
        picture: picture is String ? base64Decode(picture) : null,
      );
    } on Object {
      return null;
    }
  }

  @override
  String toString() =>
      'SaveSlot($slot, $savedAt${title.isEmpty ? '' : ', "$title"'})';
}
