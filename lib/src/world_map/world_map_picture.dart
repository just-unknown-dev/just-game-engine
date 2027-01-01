/// A baked map, its pictures read as they are looked at.
library;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetBundle;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show WorldMapFile;

import '../ecs/engine_context.dart';

/// A level's map (`*.worldmap.json`) with its pictures, for a [MiniMap] and
/// a [WorldMapView].
///
/// ```dart
/// final map = await WorldMapPicture.load(
///   engine.context, 'assets/maps/city.worldmap.json');
/// ```
///
/// A tile's picture is read when it first comes into view, and let go when
/// others have since. [dispose] it with the level.
///
/// [MiniMap]: see `mini_map.dart`.
/// [WorldMapView]: see `world_map_view.dart`.
final class WorldMapPicture extends ChangeNotifier {
  /// The map of [file], its pictures read with [readPicture]; at most
  /// [keep] tiles are kept.
  WorldMapPicture(this.file, {required this.readPicture, this.keep = 24});

  /// Reads the map at [path] and the small picture of all of it.
  static Future<WorldMapPicture> load(
    EngineContext context,
    String path, {
    int keep = 24,
  }) async {
    final bundle = context.bundle;
    final file = WorldMapFile.parse(await bundle.loadString(path));
    final map = WorldMapPicture(
      file,
      readPicture: (path) => _read(bundle, path),
      keep: keep,
    );
    await map._readOverview();
    return map;
  }

  static Future<ui.Image> _read(AssetBundle bundle, String path) async {
    final data = await bundle.load(path);
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    final codec = await ui.instantiateImageCodecFromBuffer(buffer);
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// What it is made of.
  final WorldMapFile file;

  /// Reads a picture by its path.
  final Future<ui.Image> Function(String path) readPicture;

  /// How many tiles are kept in memory.
  final int keep;

  /// The one looked at last is the last.
  final Map<String, ui.Image> _tiles = {};
  final Set<String> _reading = {};
  ui.Image? _overview;
  bool _disposed = false;

  /// All of it, small; null while it is read, and when there is none.
  ui.Image? get overview => _overview;

  /// How many tiles are in memory.
  int get tilesKept => _tiles.length;

  Future<void> _readOverview() async {
    if (file.overview.isEmpty) return;
    try {
      final image = await readPicture(file.overview);
      if (_disposed) return image.dispose();
      _overview = image;
      notifyListeners();
    } on Object catch (error) {
      debugPrint('WorldMap: ${file.overview} cannot be read: $error');
    }
  }

  /// The picture of the tile in [column] and [row]. Null while it is read
  /// (listeners are told when it is there) and when there is none.
  ui.Image? tile(int column, int row) {
    final path = file.tilePath(column, row);
    if (path == null || _disposed) return null;
    final there = _tiles.remove(path);
    if (there != null) return _tiles[path] = there;
    if (_reading.add(path)) _readTile(path);
    return null;
  }

  Future<void> _readTile(String path) async {
    try {
      final image = await readPicture(path);
      if (_disposed) return image.dispose();
      _tiles[path] = image;
      while (_tiles.length > keep) {
        _tiles.remove(_tiles.keys.first)!.dispose();
      }
      _reading.remove(path);
      notifyListeners();
    } on Object catch (error) {
      // Not asked for again: it stays in [_reading].
      debugPrint('WorldMap: $path cannot be read: $error');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _overview?.dispose();
    _overview = null;
    for (final image in _tiles.values) {
      image.dispose();
    }
    _tiles.clear();
    super.dispose();
  }
}
