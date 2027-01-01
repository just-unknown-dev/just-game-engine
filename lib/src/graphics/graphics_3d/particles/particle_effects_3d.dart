import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart'
    show ParticleAtlasData, ParticleSprite, ParticleSprites;

/// The particle effect files (`*.particles.json`) a game plays, each read
/// once per path and made ready to run ([ParticleEffect3DData]).
///
/// [read] reads a project file's bytes: the asset bundle in a game, the
/// editor's own reader while editing. An editor shows unsaved edits with
/// [preview], and calls [reload] when a file changes on disk.
final class ParticleEffects3D {
  /// Effects read through [read].
  ParticleEffects3D(this.read);

  /// Reads a project file's bytes.
  final Future<Uint8List> Function(String path) read;

  final Map<String, ParticleEffect3DData> _ready = {};
  final Map<String, ParticleEffect3DData> _previews = {};
  final Map<String, Object> _errors = {};
  final Map<String, Future<ParticleEffect3DData?>> _reading = {};
  int _revision = 0;

  /// Goes up whenever an effect is read, previewed, given or forgotten.
  int get revision => _revision;

  /// The effect at [path], ready to run — starting to read it the first
  /// time asked; null meanwhile, or when it could not be read ([errorOf]).
  ParticleEffect3DData? dataOf(String path) {
    final preview = _previews[path];
    if (preview != null) return preview;
    final ready = _ready[path];
    if (ready != null || _errors.containsKey(path)) return ready;
    load(path);
    return null;
  }

  /// The effect file at [path] as last read (or previewed); null until
  /// read.
  ParticleEffectFile? fileOf(String path) => dataOf(path)?.file;

  /// Why [path] could not be read, or null.
  Object? errorOf(String path) => _errors[path];

  /// Reads [path] (once: a second call while reading waits for the same
  /// read); completes with the effect, or null when it can't be read.
  Future<ParticleEffect3DData?> load(String path) {
    final ready = _previews[path] ?? _ready[path];
    if (ready != null) return Future.value(ready);
    return _reading[path] ??= _load(path);
  }

  /// Reads every one of [paths] ahead of its first use: a shot's flash then
  /// shows on the first shot.
  Future<void> preload(Iterable<String> paths) =>
      Future.wait([for (final p in paths) load(p)]);

  Future<ParticleEffect3DData?> _load(String path) async {
    try {
      final bytes = await read(path);
      final file = ParticleEffectFile.parse(utf8.decode(bytes));
      final data = ParticleEffect3DData(file);
      _ready[path] = data;
      _errors.remove(path);
      _revision++;
      return data;
    } on Object catch (e) {
      _errors[path] = e;
      _revision++;
      debugPrint('just_game_engine: particle effect "$path": $e');
      return null;
    } finally {
      // ignore: unawaited_futures
      _reading.remove(path);
    }
  }

  /// Gives the effect at [path] from code: no file is read for it.
  void put(String path, ParticleEffectFile file) {
    _ready[path] = ParticleEffect3DData(file);
    _errors.remove(path);
    _revision++;
  }

  /// Shows [file] in place of [path]'s saved file (an editor's unsaved
  /// edit), or the saved one again with null.
  void preview(String path, ParticleEffectFile? file) {
    if (file == null) {
      if (_previews.remove(path) != null) _revision++;
      return;
    }
    final known = _previews[path];
    if (known != null && known.file == file) return;
    _previews[path] = ParticleEffect3DData(file);
    _revision++;
  }

  /// Forgets [path] as read, so it is read again the next time asked.
  void reload(String path) {
    _ready.remove(path);
    _errors.remove(path);
    _revision++;
  }

  /// Forgets everything read.
  void clear() {
    _ready.clear();
    _errors.clear();
    _previews.clear();
    _revision++;
  }
}

/// Samples in a lookup table over a particle's life.
const int _lutSize = 64;

/// A [ParticleEffectFile] made ready to run: each emitter's curves and
/// gradients sampled into tables (colours made linear), its sprite's cells
/// found, its sub-emitters joined up by index.
final class ParticleEffect3DData {
  /// [file], ready to run.
  ParticleEffect3DData(this.file)
    : emitters = [
        for (var i = 0; i < file.emitters.length; i++)
          ParticleEmitter3DData._(file.emitters[i], i, file),
      ],
      length = file.length,
      problems = file.validate();

  /// The file.
  final ParticleEffectFile file;

  /// Its emitters, ready.
  final List<ParticleEmitter3DData> emitters;

  /// How long it plays, seconds (infinite when one loops).
  final double length;

  /// What [ParticleEffectFile.validate] found.
  final List<String> problems;

  /// Whether it plays for ever (until stopped).
  bool get loops => length.isInfinite;
}

/// One emitter of a [ParticleEffect3DData].
final class ParticleEmitter3DData {
  ParticleEmitter3DData._(this.spec, this.index, ParticleEffectFile file)
    : colorOverLife = _gradientTable(spec.colorOverLife),
      startColors = _gradientTable(spec.color),
      sizeOverLife = _curveTable(spec.sizeOverLife),
      speedOverLife = _curveTable(spec.speedOverLife),
      cells = _cellsOf(spec.render),
      sizeOverLifeMax = _largest(spec.sizeOverLife),
      trailWidth = spec.trail == null ? null : _curveTable(spec.trail!.width),
      trailColor = spec.trail == null
          ? null
          : _gradientTable(spec.trail!.color),
      trailCell = _trailCellOf(spec.trail),
      subEmitters = [
        for (final s in spec.subEmitters)
          (s, file.emitters.indexWhere((e) => e.name == s.emitter)),
      ];

  /// What the file says.
  final ParticleEmitterSpec spec;

  /// Its place in the effect.
  final int index;

  /// [ParticleEmitterSpec.colorOverLife], linear RGBA, [_lutSize] samples.
  final Float32List colorOverLife;

  /// [ParticleEmitterSpec.color], linear RGBA, [_lutSize] samples: a birth
  /// colour is one at random.
  final Float32List startColors;

  /// [ParticleEmitterSpec.sizeOverLife], [_lutSize] samples.
  final Float32List sizeOverLife;

  /// [ParticleEmitterSpec.speedOverLife], [_lutSize] samples.
  final Float32List speedOverLife;

  /// Where its particles' frames are on the texture: (u0, v0, u1, v1)
  /// each, 4 floats a frame — the built-in sprite's cells, or the sheet's
  /// frames.
  final Float32List cells;

  /// Its sub-emitters, each with the index of the emitter it fires (-1:
  /// none by that name).
  final List<(ParticleSubEmitterSpec, int)> subEmitters;

  /// The largest [ParticleEmitterSpec.sizeOverLife] reaches: how far a
  /// particle may grow, for its effect's bounds.
  final double sizeOverLifeMax;

  /// [ParticleTrailSpec.width], [_lutSize] samples; null with no trail.
  final Float32List? trailWidth;

  /// [ParticleTrailSpec.color], linear RGBA, [_lutSize] samples; null with
  /// no trail.
  final Float32List? trailColor;

  /// Where a trail's texture is: (u0, v0, u1, v1) across and along — for
  /// a built-in sprite its middle row (v0 = v1), for an image all of it.
  final Float32List trailCell;

  /// Whether its colour stays white over its life (nothing to multiply).
  bool get plainColor => spec.colorOverLife.isWhite;

  /// The frames on [cells].
  int get frames => cells.length ~/ 4;

  static double _largest(ParticleCurve curve) {
    var most = 0.0;
    for (final (_, v) in curve.keys) {
      if (v > most) most = v;
    }
    return curve.keys.isEmpty ? 1 : most;
  }

  static Float32List _trailCellOf(ParticleTrailSpec? trail) {
    if (trail == null || trail.texture.isNotEmpty) {
      return Float32List.fromList([0, 0, 1, 1]);
    }
    final sprite = ParticleSprites.cellsOf(trail.sprite).first;
    final (u0, v0, u1, v1) = ParticleAtlasData.uvOfSprite(sprite);
    final middle = (v0 + v1) / 2;
    return Float32List.fromList([u0, middle, u1, middle]);
  }

  static Float32List _curveTable(ParticleCurve curve) {
    final t = Float32List(_lutSize);
    for (var i = 0; i < _lutSize; i++) {
      t[i] = curve.at(i / (_lutSize - 1));
    }
    return t;
  }

  static Float32List _gradientTable(ParticleGradient gradient) {
    final t = Float32List(_lutSize * 4);
    for (var i = 0; i < _lutSize; i++) {
      final c = gradient.at(i / (_lutSize - 1));
      t[i * 4] = srgbToLinear(((c >> 16) & 0xFF) / 255);
      t[i * 4 + 1] = srgbToLinear(((c >> 8) & 0xFF) / 255);
      t[i * 4 + 2] = srgbToLinear((c & 0xFF) / 255);
      t[i * 4 + 3] = ((c >> 24) & 0xFF) / 255;
    }
    return t;
  }

  static Float32List _cellsOf(ParticleRenderSpec render) {
    if (render.texture.isNotEmpty) {
      final sheet = render.sheet;
      final n = sheet.frameCount;
      final out = Float32List(n * 4);
      final inset = 0.5 / 4096;
      for (var f = 0; f < n; f++) {
        final x = f % sheet.columns, y = f ~/ sheet.columns;
        out
          ..[f * 4] = x / sheet.columns + inset
          ..[f * 4 + 1] = y / sheet.rows + inset
          ..[f * 4 + 2] = (x + 1) / sheet.columns - inset
          ..[f * 4 + 3] = (y + 1) / sheet.rows - inset;
      }
      return out;
    }
    final sprites = ParticleSprites.cellsOf(render.sprite);
    final out = Float32List(sprites.length * 4);
    for (var i = 0; i < sprites.length; i++) {
      final (u0, v0, u1, v1) = ParticleAtlasData.uvOfSprite(sprites[i]);
      out
        ..[i * 4] = u0
        ..[i * 4 + 1] = v0
        ..[i * 4 + 2] = u1
        ..[i * 4 + 3] = v1;
    }
    return out;
  }

  /// Whether its sprite name is one the engine makes.
  bool get knownSprite =>
      spec.render.texture.isNotEmpty ||
      ParticleSprites.byName.containsKey(spec.render.sprite);

  /// The built-in sprite names, for an editor's list.
  static List<String> get spriteNames => ParticleSprites.byName.keys.toList();

  /// Every built-in sprite.
  static List<ParticleSprite> get sprites => ParticleSprite.values;
}

/// [v] (0–1, sRGB) made linear.
double srgbToLinear(double v) =>
    v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

/// Samples of a table over life, for the simulation.
int get particleTableSize => _lutSize;
