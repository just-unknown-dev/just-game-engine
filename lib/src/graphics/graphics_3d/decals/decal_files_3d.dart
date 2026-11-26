import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart'
    show DecalAtlasData, DecalSprites;

/// The decal files (`*.decal.json`) a game lays, each read once per path and
/// made ready ([DecalData3D]).
///
/// [read] reads a project file's bytes: the asset bundle in a game, the
/// editor's own reader while editing. An editor shows unsaved edits with
/// [preview] and calls [reload] when a file changes on disk.
final class DecalFiles3D {
  /// Decals read through [read].
  DecalFiles3D(this.read);

  /// Reads a project file's bytes.
  final Future<Uint8List> Function(String path) read;

  final Map<String, DecalData3D> _ready = {};
  final Map<String, DecalData3D> _previews = {};
  final Map<String, Object> _errors = {};
  final Map<String, Future<DecalData3D?>> _reading = {};
  int _revision = 0;

  /// Goes up whenever a decal is read, previewed, given or forgotten.
  int get revision => _revision;

  /// The decal at [path], ready — starting to read it the first time
  /// asked; null meanwhile, or when it could not be read ([errorOf]).
  DecalData3D? dataOf(String path) {
    final preview = _previews[path];
    if (preview != null) return preview;
    final ready = _ready[path];
    if (ready != null || _errors.containsKey(path)) return ready;
    load(path);
    return null;
  }

  /// Why [path] could not be read, or null.
  Object? errorOf(String path) => _errors[path];

  /// Reads [path] (once); completes with the decal, or null when it can't
  /// be read.
  Future<DecalData3D?> load(String path) {
    final ready = _previews[path] ?? _ready[path];
    if (ready != null) return Future.value(ready);
    return _reading[path] ??= _load(path);
  }

  /// Reads every one of [paths] ahead of its first use.
  Future<void> preload(Iterable<String> paths) =>
      Future.wait([for (final p in paths) load(p)]);

  Future<DecalData3D?> _load(String path) async {
    try {
      final file = DecalFile.parse(utf8.decode(await read(path)));
      final data = DecalData3D(file);
      _ready[path] = data;
      _errors.remove(path);
      _revision++;
      return data;
    } on Object catch (e) {
      _errors[path] = e;
      _revision++;
      debugPrint('just_game_engine: decal "$path": $e');
      return null;
    } finally {
      // ignore: unawaited_futures
      _reading.remove(path);
    }
  }

  /// Gives the decal at [path] from code: no file is read for it.
  void put(String path, DecalFile file) {
    _ready[path] = DecalData3D(file);
    _errors.remove(path);
    _revision++;
  }

  /// Shows [file] in place of [path]'s saved file (an editor's unsaved
  /// edit), or the saved one again with null.
  void preview(String path, DecalFile? file) {
    if (file == null) {
      if (_previews.remove(path) != null) _revision++;
      return;
    }
    if (_previews[path]?.file == file) return;
    _previews[path] = DecalData3D(file);
    _revision++;
  }

  /// Forgets [path] as read, so it is read again the next time asked.
  void reload(String path) {
    _ready.remove(path);
    _errors.remove(path);
    _revision++;
  }
}

/// A [DecalFile] made ready to lay: its sprite's cells found, its tint made
/// linear, and the key of the material it is drawn with.
final class DecalData3D {
  /// [file], ready.
  DecalData3D(this.file)
    : cells = _cellsOf(file),
      tint = (
        _linear(((file.color >> 16) & 0xFF) / 255),
        _linear(((file.color >> 8) & 0xFF) / 255),
        _linear((file.color & 0xFF) / 255),
      ),
      cosStart = math.cos(file.angleFade.$1 * math.pi / 180),
      cosEnd = math.cos(file.angleFade.$2 * math.pi / 180);

  /// The file.
  final DecalFile file;

  /// Where its frames are on its texture: (u0, v0, u1, v1) each, 4 floats
  /// a frame — the built-in decal's variants, or the whole image.
  final Float32List cells;

  /// [DecalFile.color] as linear RGB.
  final (double, double, double) tint;

  /// The cosines of [DecalFile.angleFade]'s two angles: full above the
  /// first, none below the second.
  final double cosStart, cosEnd;

  /// What the material it is drawn with is told apart by: the images and
  /// the surface values a material holds.
  String get materialKey =>
      '${file.texture}|${file.normalTexture}|${file.roughness}|'
      '${file.metallic}|${file.normalStrength}';

  /// Whether it is drawn with the built-in decals.
  bool get builtIn => file.texture.isEmpty;

  static Float32List _cellsOf(DecalFile file) {
    if (file.texture.isNotEmpty) {
      return Float32List.fromList([0.001, 0.001, 0.999, 0.999]);
    }
    final sprites = DecalSprites.cellsOf(file.sprite);
    final out = Float32List(sprites.length * 4);
    for (var i = 0; i < sprites.length; i++) {
      final (u0, v0, u1, v1) = DecalAtlasData.uvOfSprite(sprites[i]);
      out
        ..[i * 4] = u0
        ..[i * 4 + 1] = v0
        ..[i * 4 + 2] = u1
        ..[i * 4 + 3] = v1;
    }
    return out;
  }

  static double _linear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
}
