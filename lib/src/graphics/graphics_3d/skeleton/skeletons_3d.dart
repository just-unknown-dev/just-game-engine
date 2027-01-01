/// The rigs and bone masks a 3-D game's models play with.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

/// Rigs (`<model>.rig.json`) and bone masks (`.bonemask.json`), each read
/// once per path and shared; read again after [reload].
///
/// A model with no rig file has no rig ([rigOf] is null); [autoRigOf]
/// stands in for one, its humanoid bones found by their names.
final class Skeletons3D {
  /// Rigs and masks read with [read] (the models' reader: the editor's
  /// project files, else the asset bundle), which gives null for a file
  /// that is not there.
  Skeletons3D(this._read);

  final Future<Uint8List?> Function(String path) _read;

  final Map<String, Future<RigFile?>> _rigLoads = {};
  final Map<String, RigFile?> _rigs = {};
  final Map<String, Future<BoneMaskFile?>> _maskLoads = {};
  final Map<String, BoneMaskFile?> _masks = {};
  final Set<String> _reported = {};

  /// The rig of the model at [modelPath], once [loadRigOf] has read it;
  /// null before, and for a model with none.
  RigFile? rigOf(String modelPath) => _rigs[modelPath];

  /// Whether [loadRigOf] has finished for [modelPath].
  bool hasReadRigOf(String modelPath) => _rigs.containsKey(modelPath);

  /// Reads the rig saved beside the model at [modelPath] — and the rigs it
  /// is laid over — once; null when there is none (or it can't be read,
  /// which is said once).
  Future<RigFile?> loadRigOf(String modelPath) =>
      _rigLoads[modelPath] ??= _readRig(modelPath).then((rig) {
        _rigs[modelPath] = rig;
        return rig;
      });

  Future<RigFile?> _readRig(String modelPath) async {
    final path = RigFile.sidecarOf(modelPath);
    final text = await _text(path, quiet: true);
    if (text == null) return null;
    try {
      var rig = RigFile.parse(text);
      // Laid over its bases, at most 8 deep.
      final seen = {path};
      for (var depth = 0; rig.base.isNotEmpty && depth < 8; depth++) {
        if (!seen.add(rig.base)) break;
        final under = await _text(rig.base);
        if (under == null) break;
        rig = rig.over(RigFile.parse(under));
      }
      return rig;
    } catch (error) {
      _report(path, error);
      return null;
    }
  }

  final Map<String, RigFile?> _autoRigs = {};

  /// A rig for the model at [modelPath], whose data is [data], with no rig
  /// file: its humanoid bones found by their names and tree, once per
  /// model; null when none are. Required bones it could not find are said
  /// once.
  RigFile? autoRigOf(String modelPath, ModelData data) {
    if (_autoRigs.containsKey(modelPath)) return _autoRigs[modelPath];
    final topology = SkeletonTopology.of(data);
    final joints = {
      for (final skin in data.skins)
        for (final j in skin.joints) j,
    };
    final found = HumanoidAutoMap.map(
      [for (var n = 0; n < topology.nodeCount; n++) topology.nameOf(n)],
      topology.parents,
      candidates: joints.isEmpty ? null : joints,
    );
    final rig = found.humanoid.isEmpty ? null : found.toRig();
    if (rig != null && !found.isComplete && _reported.add(modelPath)) {
      debugPrint(
        'Skeletons3D: "$modelPath" has no rig file, and its names leave out '
        '${found.missingRequired.map((b) => b.key).join(', ')}: give it one '
        '(${RigFile.sidecarOf(modelPath)}).',
      );
    }
    return _autoRigs[modelPath] = rig;
  }

  /// The mask at [path], once [loadMask] has read it; null before, and for
  /// one that can't be read.
  BoneMaskFile? maskOf(String path) => _masks[path];

  /// Reads the mask at [path] once; null when it can't be read (said
  /// once).
  Future<BoneMaskFile?> loadMask(String path) => _maskLoads[path] ??= () async {
    final text = await _text(path);
    BoneMaskFile? mask;
    if (text != null) {
      try {
        mask = BoneMaskFile.parse(text);
      } catch (error) {
        _report(path, error);
      }
    }
    _masks[path] = mask;
    return mask;
  }();

  /// Forgets what was read of [path] — a rig, the model a rig is beside,
  /// or a mask — or everything when null: read again when next asked for.
  /// Animators already playing keep what they have until they start over.
  void reload([String? path]) {
    if (path == null) {
      _rigLoads.clear();
      _rigs.clear();
      _autoRigs.clear();
      _maskLoads.clear();
      _masks.clear();
      _reported.clear();
      return;
    }
    final model = RigFile.modelOf(path) ?? path;
    _rigLoads.remove(model);
    _rigs.remove(model);
    _autoRigs.remove(model);
    // A base rig: every rig may lie over it.
    if (RigFile.isRig(path)) {
      _rigLoads.clear();
      _rigs.clear();
    }
    _maskLoads.remove(path);
    _masks.remove(path);
    _reported.remove(path);
  }

  /// [path]'s text; null when it is not there (said unless [quiet]) or
  /// can't be read (said).
  Future<String?> _text(String path, {bool quiet = false}) async {
    try {
      final bytes = await _read(path);
      if (bytes == null) {
        if (!quiet) _report(path, 'There is no such file.');
        return null;
      }
      return utf8.decode(bytes);
    } catch (error) {
      _report(path, error);
      return null;
    }
  }

  void _report(String path, Object error) {
    if (_reported.add(path)) {
      debugPrint('Skeletons3D: "$path" could not be read. $error');
    }
  }
}
