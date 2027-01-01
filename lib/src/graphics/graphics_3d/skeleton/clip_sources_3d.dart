/// Clips a model plays from other model files — read once, bound to its
/// skeleton by bone name, or retargeted through the two rigs — and clips
/// it plays mirrored.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/renderer.dart';

import 'mirror_3d.dart';
import 'retarget_3d.dart';
import 'skeletons_3d.dart';

/// Finds, for a model, the clips it names from other model files
/// (`assets/anims/locomotion.glb#walk`, a [ClipRef]): reads the file's
/// model data once (nothing is put on the GPU), and puts the clip in the
/// model's clip set ([GpuModel.clips]) under that key —
///
/// - as it is, its channels moved to the model's nodes of the same names,
///   when the two skeletons share those bones at the same rest turn (the
///   same rig, another mesh);
/// - else retargeted through the two models' rigs: their rig files, or the
///   humanoid bones their names give ([Skeletons3D.autoRigOf]) — by their
///   humanoid bones when both have them ([Retarget3D.humanoid]), else by
///   the chains both name ([Retarget3D.chains]).
///
/// A key played mirrored (`punch~mirror`, `run.glb#Run~mirror`) is the
/// clip as made — the model's own, or found as above — baked with left
/// and right swapped through the model's rig ([Mirror3D]).
///
/// A clip it can't find or bind is said once, and plays as nothing.
final class ClipSources3D {
  /// Clip sources read with [read], rigs through [skeletons].
  ///
  /// [readData] reads a model file's data; without it, the file [read]
  /// gives.
  ClipSources3D(this._read, this.skeletons, {Future<ModelData> Function(String path)? readData}) : _readData = readData;

  final Future<Uint8List> Function(String path) _read;
  final Future<ModelData> Function(String path)? _readData;

  /// Where rigs are read.
  final Skeletons3D skeletons;

  final Map<String, Future<ModelData?>> _sources = {};
  final Expando<String> _pathOf = Expando('clipSourcesPath');
  final Expando<Map<String, Future<void>>> _pending = Expando(
    'clipSourcesPending',
  );
  final List<WeakReference<GpuModel>> _models = [];
  final Set<String> _reported = {};

  /// Makes [model] (loaded from [path]) ask this for the clips it names
  /// from other files. Done once per model.
  void attach(GpuModel model, String path) {
    if (_pathOf[model] != null) return;
    _pathOf[model] = path;
    _models.add(WeakReference(model));
    model.clips.resolver = (key) => _start(model, key);
  }

  /// Finds every clip of [keys] that names another file, or is played
  /// mirrored, for [model] (loaded from [path]); completes when they are
  /// in its clip set, or could not be.
  Future<void> preload(GpuModel model, String path, Iterable<String> keys) {
    attach(model, path);
    return Future.wait([
      for (final key in keys)
        if (_isFound(key) && !model.clips.has(key)) _start(model, key),
    ]);
  }

  /// Whether [key] is one this finds: another file's clip, or a mirrored
  /// one.
  static bool _isFound(String key) =>
      ClipRef.isMirroredKey(key) || ClipRef.isExternalKey(key);

  /// Whether [model]'s clip [key] is being found.
  bool isFinding(GpuModel model, String key) =>
      _pending[model]?.containsKey(key) ?? false;

  Future<void> _start(GpuModel model, String key) {
    final pending = _pending[model] ??= {};
    // A block body: what remove returns is this very future, which must
    // not be waited on.
    return pending[key] ??= _find(model, key).whenComplete(() {
      pending.remove(key);
    });
  }

  Future<void> _find(GpuModel model, String key) async {
    final ref = ClipRef.parse(key);
    if (ref.mirrored) return _mirror(model, key, ref);
    if (!ref.isExternal) return;
    final target = _pathOf[model] ?? '';
    final source = await sourceData(ref.source);
    if (source == null) {
      _report(key, 'its model can\'t be read');
      return;
    }
    AnimationData? clip;
    for (final a in source.animations) {
      if (a.name == ref.clip) clip = a;
    }
    if (clip == null) {
      _report(key, '${ref.source} has no clip "${ref.clip}"');
      return;
    }
    final baked = await bake(
      source: source,
      sourcePath: ref.source,
      target: model.data,
      targetPath: target,
      clip: clip,
      name: key,
    );
    if (baked == null) {
      _report(
        key,
        'its bones and $target\'s are not the same, and their rigs share '
        'no humanoid bones or named chains (${RigFile.sidecarOf(target)})',
      );
      return;
    }
    // Asked for again before it was found: the newest wins.
    if (!model.clips.has(key)) model.clips.add(key, AnimationClip(baked));
  }

  /// [model]'s clip [key] (whose [ref] is mirrored): the clip as made —
  /// its own, or found from another file first — baked with left and
  /// right swapped through its rig ([Mirror3D]).
  Future<void> _mirror(GpuModel model, String key, ClipRef ref) async {
    final made = ref.unmirrored.key;
    if (ref.isExternal && !model.clips.has(made)) await _start(model, made);
    final clip = model.clips.has(made) ? model.clips[made] : null;
    if (clip == null) {
      _report(key, 'it has no clip "$made" to mirror');
      return;
    }
    final path = _pathOf[model] ?? '';
    final rig = path.isEmpty ? null : await rigOf(path, model.data);
    final mirrored = Mirror3D.clip(model.data, clip.data, rig: rig, name: key);
    if (!model.clips.has(key)) model.clips.add(key, AnimationClip(mirrored));
  }

  /// [clip] of [source] (at [sourcePath]) for [target] (at [targetPath]),
  /// called [name]: its channels moved by bone name when the skeletons
  /// share them, else retargeted through the rigs — humanoid bones first,
  /// then named chains; null when none of these can.
  Future<AnimationData?> bake({
    required ModelData source,
    required String sourcePath,
    required ModelData target,
    required String targetPath,
    required AnimationData clip,
    String? name,
    Retarget3DOptions options = const Retarget3DOptions(),
  }) async {
    final same = Retarget3D.sameBones(source, target, clip);
    if (same != null) return Retarget3D.remap(clip, same, name: name);
    final sourceRig = await rigOf(sourcePath, source);
    final targetRig = await rigOf(targetPath, target);
    if (sourceRig == null || targetRig == null) return null;
    return Retarget3D.humanoid(
          source: source,
          sourceRig: sourceRig,
          target: target,
          targetRig: targetRig,
          clip: clip,
          name: name,
          options: options,
        ) ??
        Retarget3D.chains(
          source: source,
          sourceRig: sourceRig,
          target: target,
          targetRig: targetRig,
          clip: clip,
          name: name,
          options: options,
        );
  }

  /// The rig of the model at [path] (whose data is [data]): its rig file,
  /// else its humanoid bones found by name.
  Future<RigFile?> rigOf(String path, ModelData data) async =>
      await skeletons.loadRigOf(path) ?? skeletons.autoRigOf(path, data);

  /// The model data of the file at [path], read once; null when it can't
  /// be.
  Future<ModelData?> sourceData(String path) => _sources[path] ??= () async {
    try {
      if (_readData case final read?) return await read(path);
      final bytes = await _read(path);
      return path.toLowerCase().endsWith('.jmodel')
          ? CookedModel.read(bytes, name: path)
          : await loadModelData(bytes, name: path);
    } catch (error) {
      _report(path, '$error');
      return null;
    }
  }();

  /// Forgets what was read of [path] — a model, or a rig — and the clips
  /// made from it: found again when next asked for.
  void reload(String path) {
    final model = RigFile.modelOf(path) ?? path;
    _sources.remove(model);
    _reported.removeWhere((k) => k == model || k.startsWith('$model#'));
    _models.removeWhere((w) => w.target == null);
    for (final w in _models) {
      final m = w.target;
      if (m == null) continue;
      // Its own rig, or itself: every clip it took from elsewhere or
      // mirrored.
      final mine = _pathOf[m] == model;
      bool from(String key) =>
          _isFound(key) && (mine || ClipRef.parse(key).source == model);
      m.clips.invalidate(from);
      _pending[m]?.removeWhere((key, _) => from(key));
    }
  }

  void _report(String key, String why) {
    if (_reported.add(key)) {
      debugPrint('ClipSources3D: "$key" plays nothing: $why.');
    }
  }
}
