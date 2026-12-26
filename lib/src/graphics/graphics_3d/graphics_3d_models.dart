import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/services.dart' show AssetBundle, AssetManifest;
import 'package:just_dart/just_dart.dart'
    show Aabb3, Matrix4Transforms, Vector3;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/renderer.dart';
import 'package:meta/meta.dart' show internal;

import '../../assets/assets.dart';
import '../../ecs/ecs.dart';
import '../../memory/memory.dart';

/// The models a game's scenes use, each loaded once per asset path: read
/// from [bundle], parsed, uploaded with [uploader].
final class Graphics3DModels {
  /// A cache loading through [bundle] and uploading with [uploader].
  Graphics3DModels(this.bundle, this.uploader);

  /// Where model files are read from.
  final AssetBundle bundle;

  /// Uploads parsed models.
  final ModelUploader uploader;

  final Map<String, _Entry> _entries = {};

  // Paths [reload] asked for whose new load has not landed yet.
  final Set<String> _reloading = {};

  /// Called each time a model finishes loading, and when one is let go:
  /// to be loaded again ([reload]) or no longer kept ([retainOnly],
  /// [clear]).
  final List<void Function(String path)> listeners = [];

  /// Called once a model [reload] asked for has loaded again — once per
  /// reload, after [listeners] — so what was made from the old file (3-D
  /// physics' mesh colliders) is made again from the new one.
  final List<void Function(String path)> reloadListeners = [];

  /// Reads a file in place of [bundle] when it returns bytes; null falls
  /// back to the bundle. An editor sets it to read the project's files,
  /// which the bundle — a snapshot from when the app was built — may not
  /// have yet.
  Future<Uint8List?> Function(String path)? readOverride;

  /// Every path asked for ([get], [load], [dataOf]) while it is not null:
  /// the scene renderer sets it while a render provider builds, to learn
  /// which models that provider draws.
  @internal
  Set<String>? asked;

  /// Loads the model at [path] again (its file or its cooked copy
  /// changed): until the new one arrives [get] is null for it. Tells
  /// [listeners] now and as it arrives, and [reloadListeners] once it has.
  /// Nothing happens for a path never asked for.
  void reload(String path) {
    final old = _entries.remove(path);
    if (old == null) return;
    _forget(old);
    _reloading.add(path);
    _notify(path);
    // Read now, not when next drawn: what was made from the old file waits
    // for it.
    _entry(path);
  }

  /// Lets go of every model not at a path in [keep] — what a level no
  /// longer draws leaves the GPU — and tells [listeners] of each. A model
  /// still loading is kept; one asked for again loads again. Returns how
  /// many went.
  int retainOnly(Iterable<String> keep) {
    final kept = keep is Set<String> ? keep : keep.toSet();
    final gone = [
      for (final MapEntry(:key, :value) in _entries.entries)
        if (!kept.contains(key) && value.isSettled) key,
    ];
    for (final path in gone) {
      _forget(_entries.remove(path));
      _notify(path);
    }
    return gone.length;
  }

  /// Lets go of every model that has loaded (or failed to), as
  /// [retainOnly] with nothing kept.
  void clear() => retainOnly(const <String>{});

  // ── A memory budget ──

  final Stopwatch _clock = Stopwatch()..start();

  /// How many bytes of models ([GpuModel.memoryBytes]) may stay loaded:
  /// past it, [trim] lets go of models nothing draws, those unused longest
  /// first (one asked for again loads again) — what a streamed level's
  /// cells left behind as the player moved on. Null (the default): no
  /// limit; what nothing draws stays until [retainOnly].
  int? budgetBytes;

  /// Models let go of by [trim] so far.
  int evicted = 0;

  /// About how many bytes the loaded models hold.
  int get memoryBytes {
    var n = 0;
    for (final e in _entries.values) {
      n += e.model?.memoryBytes ?? 0;
    }
    return n;
  }

  /// Marks the models at [used] as drawn now, then — over [budgetBytes] —
  /// lets go of models not in [used], unused longest first, until what is
  /// loaded fits. A model that loaded or was drawn within [keepMs] stays
  /// (one read ahead for what is about to be made). Returns how many went.
  /// The scene renderer calls it about once a second.
  int trim(Set<String> used, {int keepMs = 3000}) {
    final now = _clock.elapsedMilliseconds;
    _used = used;
    for (final path in used) {
      _entries[path]?.lastUsedMs = now;
    }
    final budget = budgetBytes;
    if (budget == null) return 0;
    final total = memoryBytes;
    if (total <= budget) return 0;
    final before = evicted;
    release(total - budget, keepMs: keepMs);
    return evicted - before;
  }

  /// What the last [trim] said is drawn.
  Set<String> _used = const {};

  /// Lets go of models nothing drew when last looked, unused longest first,
  /// until about [bytes] are free — every one of them when null. One that
  /// loaded or was drawn within [keepMs] stays. Returns how many bytes
  /// went.
  int release(int? bytes, {int keepMs = 3000}) {
    final now = _clock.elapsedMilliseconds;
    final idle = [
      for (final MapEntry(:key, :value) in _entries.entries)
        if (!_used.contains(key) && value.model != null && now - value.lastUsedMs > keepMs) (key, value),
    ]..sort((a, b) => a.$2.lastUsedMs.compareTo(b.$2.lastUsedMs));
    var freed = 0;
    for (final (path, entry) in idle) {
      if (bytes != null && freed >= bytes) break;
      freed += entry.model!.memoryBytes;
      _forget(_entries.remove(path));
      _notify(path);
      evicted++;
    }
    return freed;
  }

  /// What each loaded model holds ([GpuModel.memoryBytes]).
  List<MemoryUse> get memoryUse => [
    for (final MapEntry(:key, :value) in _entries.entries)
      if (value.model case final model?) MemoryUse(key, model.memoryBytes, used: _used.contains(key)),
  ];

  /// Every path asked for so far.
  Iterable<String> get paths => _entries.keys;

  /// The model at [path] once it has loaded; null before that (the first
  /// call starts loading it) or when it failed to load.
  GpuModel? get(String path) => _entry(path).model;

  /// The parsed data of the model at [path], once loaded.
  ModelData? dataOf(String path) => _entry(path).model?.data;

  /// Why the model at [path] did not load, or null.
  Object? errorOf(String path) => _entries[path]?.error;

  /// Loads the model at [path], or returns the load already under way.
  Future<GpuModel> load(String path) => _entry(path).future;

  void _notify(String path) {
    for (final listener in List.of(listeners)) {
      listener(path);
    }
  }

  _Entry _entry(String path) {
    asked?.add(path);
    return _entries.putIfAbsent(path, () {
      final entry = _Entry();
      // Whether it is still what [path] loads: not let go, or loaded again,
      // since.
      bool current() => identical(_entries[path], entry);
      entry.future = _load(path).then(
        (model) {
          entry
            ..model = model
            ..lastUsedMs = _clock.elapsedMilliseconds;
          if (!current()) return model;
          _notify(path);
          if (_reloading.remove(path)) {
            for (final listener in List.of(reloadListeners)) {
              listener(path);
            }
          }
          return model;
        },
        onError: (Object error) {
          entry.error = error;
          if (current()) _reloading.remove(path);
          debugPrint('just_game_engine: could not load "$path": $error');
          throw error;
        },
      );
      // A failure is reported once, here; callers polling [get] see null.
      entry.future.ignore();
      return entry;
    });
  }

  Future<GpuModel> _load(String path) async {
    // A cooked model itself (an HLOD's proxies).
    if (path.toLowerCase().endsWith(ModelImportSettings.cookedExtension)) {
      return uploader.upload(
        await _decodeCooked(await _read(path), path),
        reload: _again(() async => _decodeCooked(await _read(path), path)),
      );
    }
    // A cooked copy beside the file wins: nothing to parse or decode.
    final cooked = await _readCooked(path);
    if (cooked != null) {
      return uploader.upload(
        await _decodeCooked(cooked, path),
        reload: _again(() async => _decodeCooked((await _readCooked(path))!, path)),
      );
    }
    final folder = path.contains('/')
        ? path.substring(0, path.lastIndexOf('/') + 1)
        : '';
    Future<ModelData> parse() async => loadModelData(
      await _read(path),
      name: path,
      fetch: (uri) => _read('$folder$uri'),
    );
    return uploader.upload(await parse(), reload: _again(parse));
  }

  /// [read] made the model's loader for its streamed textures' big levels
  /// (`TextureStreaming`): one read shared by the textures that ask within
  /// two seconds of each other.
  static Future<ModelData?> Function() _again(Future<ModelData> Function() read) {
    Future<ModelData?>? last;
    Timer? forget;
    return () {
      final made = last ??= read().then<ModelData?>((d) => d, onError: (Object _) => null);
      forget?.cancel();
      forget = Timer(const Duration(seconds: 2), () => last = null);
      return made;
    };
  }

  /// [entry]'s model, let go of: its textures stream no more.
  void _forget(_Entry? entry) {
    final model = entry?.model;
    if (model != null) uploader.streaming?.removeModel(model);
  }

  /// [bytes] (a cooked model) read: a big one on another isolate, so a
  /// level streaming it in does not stall a frame.
  static Future<ModelData> _decodeCooked(Uint8List bytes, String name) =>
      bytes.length < 256 * 1024 ? Future.value(CookedModel.read(bytes, name: name)) : compute(_readCookedModel, (bytes, name));

  // Its vertices made ready for the GPU there too.
  static ModelData _readCookedModel((Uint8List, String) job) =>
      CookedModel.read(job.$1, name: job.$2, toUpload: true);

  Future<Uint8List?> _readCooked(String path) async {
    if (path.toLowerCase().endsWith(ModelImportSettings.cookedExtension)) {
      return null;
    }
    return _cookedBeside(ModelImportSettings.cookedOf(path), CookedModel.isCooked);
  }

  /// The cooked copy at [cookedPath] when it is there and is one ([isOne]).
  Future<Uint8List?> _cookedBeside(String cookedPath, bool Function(Uint8List bytes) isOne) async {
    try {
      // The bundle is only asked for a copy its manifest lists: on the web a
      // missing asset is a failed request the browser console reports.
      final bytes =
          await readOverride?.call(cookedPath) ??
          (await _bundleMayHave(cookedPath)
              ? await _fromBundle(cookedPath)
              : null);
      return bytes != null && isOne(bytes) ? bytes : null;
    } on Object {
      return null;
    }
  }

  Future<Set<String>?>? _bundleAssets;

  /// False only when the bundle's asset manifest is readable and lacks
  /// [path].
  Future<bool> _bundleMayHave(String path) async {
    final assets = await (_bundleAssets ??= AssetManifest.loadFromAssetBundle(
      bundle,
    ).then<Set<String>?>((m) => m.listAssets().toSet(), onError: (_) => null));
    return assets == null || assets.contains(path);
  }

  /// The bytes of the file at [path], through [readOverride] or [bundle].
  Future<Uint8List> read(String path) => _read(path);

  /// The bytes of the picture at [path], a material's map: the copy
  /// `just game cook` made of it for this platform when the build has one
  /// ([Ktx2.cookedOf]), else the file itself. Either is
  /// [ModelUploader.uploadImage]'s to take.
  Future<Uint8List> readMap(String path) async =>
      await _cookedBeside(Ktx2.cookedOf(path), Ktx2.isKtx2) ?? await _read(path);

  /// The data of the model file at [path], read afresh: the file as it
  /// was made, or, in a build that ships only its cooked copy, that.
  Future<ModelData> readData(String path) async {
    if (path.toLowerCase().endsWith(ModelImportSettings.cookedExtension)) {
      return CookedModel.read(await _read(path), name: path);
    }
    final folder = path.contains('/') ? path.substring(0, path.lastIndexOf('/') + 1) : '';
    try {
      return await loadModelData(await _read(path), name: path, fetch: (uri) => _read('$folder$uri'));
    } on Object {
      final cooked = await _readCooked(path);
      if (cooked == null) rethrow;
      return CookedModel.read(cooked, name: path);
    }
  }

  /// The bytes of the file at [path] — through [readOverride], else from
  /// [bundle] when its manifest lists it — or null when there is none: for
  /// a file that may well not be there (a model's rig), asked for without
  /// a failed request.
  Future<Uint8List?> readIfPresent(String path) async {
    final override = readOverride;
    if (override != null) {
      final bytes = await override(path);
      if (bytes != null) return bytes;
    }
    if (!await _bundleMayHave(path)) return null;
    try {
      return await _fromBundle(path);
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _read(String path) async {
    final override = readOverride;
    if (override != null) {
      final bytes = await override(path);
      if (bytes != null) return bytes;
    }
    return _fromBundle(path);
  }

  Future<Uint8List> _fromBundle(String path) async {
    final data = await bundle.load(path);
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

final class _Entry {
  late Future<GpuModel> future;
  GpuModel? model;
  Object? error;

  /// When it was last drawn (or loaded), on the models' clock.
  int lastUsedMs = 0;

  /// Whether its load is over: loaded, or failed.
  bool get isSettled => model != null || error != null;
}

/// The models of the `Graphics3D` running on the engine whose context this
/// is: for what knows only the context — a timeline scrubbing a clip needs
/// its length.
extension ContextGraphics3DModels on EngineContext {
  /// The models of the `Graphics3D` started on this context's engine; null
  /// when none runs.
  Graphics3DModels? get graphics3DModels =>
      slot(_Graphics3DModelsSlot, _Graphics3DModelsSlot.new).models;

  /// Set by `Graphics3D` as it starts and stops.
  @internal
  set graphics3DModels(Graphics3DModels? models) =>
      slot(_Graphics3DModelsSlot, _Graphics3DModelsSlot.new).models = models;
}

// Where [ContextGraphics3DModels] keeps them; its type is the slot's key.
final class _Graphics3DModelsSlot {
  Graphics3DModels? models;
}

/// The engine's view of a model loaded by just_graphics_engine: its bounds
/// and triangles in engine axes (+Y down), for picking and mesh colliders.
final class Graphics3DModelAsset extends ModelAsset {
  /// The model at [path], loaded through [models].
  Graphics3DModelAsset(super.path, this.models);

  /// Where it is loaded.
  final Graphics3DModels models;

  final Aabb3 _bounds = Aabb3();
  final Map<String, ModelGeometry?> _geometry = {};
  List<String> _meshNames = const [];
  ModelData? _data;

  @override
  Aabb3 get bounds => _bounds;

  @override
  List<String> get meshNames => _meshNames;

  /// Reads the model again — after [Graphics3DModels.reload] — so its
  /// bounds, mesh names and triangles are the new file's.
  Future<void> reload() async {
    _geometry.clear();
    await load();
  }

  @override
  Future<void> load() async {
    final model = await models.load(path);
    _data = model.data;
    model.data.bounds.transformInto(gltfToEngine, _bounds);
    _meshNames = [
      for (var i = 0; i < model.data.meshes.length; i++)
        model.data.meshes[i].name ?? 'mesh $i',
    ];
    markAsLoaded();
  }

  @override
  ModelGeometry? geometryOf(String meshName) {
    final data = _data;
    if (data == null) return null;
    return _geometry.putIfAbsent(meshName, () {
      final index = _meshNames.indexOf(meshName);
      if (index < 0) return null;
      return trianglesOf(data, mesh: index);
    });
  }

  /// The triangles of [data] in engine axes (+Y down), placed by its nodes
  /// in its rest pose: of mesh [mesh] alone, or of every mesh when null.
  /// Null when there are none.
  static ModelGeometry? trianglesOf(ModelData data, {int? mesh}) {
    final positions = <double>[];
    final indices = <int>[];
    final point = Vector3.zero();
    data.forEachNode((node, modelFromNode) {
      final index = data.nodes[node].mesh;
      if (index == null || index >= data.meshes.length) return;
      if (mesh != null && index != mesh) return;
      final m = gltfToEngine.multiplied(modelFromNode);
      for (final p in data.meshes[index].primitives) {
        final base = positions.length ~/ 3;
        for (var v = 0; v < p.vertexCount; v++) {
          final o = v * kVertexFloats;
          point.setValues(p.vertices[o], p.vertices[o + 1], p.vertices[o + 2]);
          m.transformPointInto(point, point);
          positions.addAll([point.x, point.y, point.z]);
        }
        indices.addAll(p.indices.map((i) => i + base));
      }
    });
    if (indices.isEmpty) return null;
    return ModelGeometry(
      Float32List.fromList(positions),
      Uint32List.fromList(indices),
    );
  }

  @override
  void unload() {
    _data = null;
    _geometry.clear();
    markAsUnloaded();
  }

  @override
  int get memoryUsage => 0;
}

/// Creates [Graphics3DModelAsset]s for the engine's asset manager.
final class Graphics3DModelLoader extends AssetLoader {
  /// A loader using [models].
  Graphics3DModelLoader(this.models);

  /// Where models are loaded.
  final Graphics3DModels models;

  @override
  Asset createAsset(String path) => Graphics3DModelAsset(path, models);
}
