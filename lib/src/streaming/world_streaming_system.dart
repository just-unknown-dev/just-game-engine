/// Loads and unloads a streamed level's cells and its sub-levels around its
/// sources.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:just_dart/just_dart.dart' show Aabb3, Quaternion, Vector3;
import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';
import '../ecs/serialization/entity_state.dart';
import '../scenes/scenes.dart';
import 'streaming_components.dart';
import 'world_streaming_state.dart';

Object? _decodeJson(String text) => jsonDecode(text);

/// Streams a world: every frame it finds where the sources are
/// ([StreamingSourceComponent]s, or [camera] when there are none, and the
/// places [StreamingStore.loadAround] waits on), then
///
/// - for a streamed level ([WorldStreamingComponent]), starts reading the
///   nearest cells within their grid's load range and lets go of those
///   beyond the unload range;
/// - for each sub-level ([StreamingVolumeComponent]), reads its scene when
///   a source comes into its box (or within its margin) and lets it go
///   when every source has left;
///
/// a file decoded off the main thread when big, its prefabs and
/// [prefetch]ed models read first, its entities made a hierarchy at a time
/// and removed a few dozen at a time, within the frame budget. Entities
/// marked to persist ([StreamingComponent.persist]), and those with a
/// [SaveIdComponent], are kept in [store] as their cell goes and put back as
/// it comes; [save] gives them all for a saved game.
///
/// The engine adds it with its default systems (`DefaultSystem.streaming`).
class WorldStreamingSystem extends System implements OriginShiftListener {
  /// A system reading files through [read] (the app's asset bundle by
  /// default).
  WorldStreamingSystem({
    Future<String> Function(String path)? read,
    this.camera,
    this.prefetch,
  }) : read = read ?? rootBundle.loadString {
    priority = SystemPriorities.streaming;
  }

  /// The world's, when it has one.
  static WorldStreamingSystem? of(World world) => world.getSystem<WorldStreamingSystem>();

  /// Reads a cell's or a sub-level's file.
  Future<String> Function(String path) read;

  /// Where the camera is: the source when no entity streams.
  Vector3? Function()? camera;

  /// Reads models before a cell's entities are made, so they appear whole.
  Future<void> Function(List<String> models)? prefetch;

  /// How many files are read at a time while a place is waited on fast.
  static const int _fastLoading = 24;

  /// What persists while its cell is unloaded, and the places waited on.
  final StreamingStore store = StreamingStore();

  /// Milliseconds a frame for making and removing a sub-level's entities
  /// when the world has no streamed level (whose budget is used then).
  double frameBudgetMs = 2;

  final Expando<List<StreamingCellInfo>> _builtFrom = Expando();
  final Set<StreamingCellState> _failed = {};
  final Expando<String> _persisted = Expando();
  double _deltaTime = 0;

  @override
  List<Type> get requiredComponents => const [WorldStreamingComponent];

  @override
  void onAddedToWorld() => world.floatingOrigin.addListener(this);

  @override
  void onRemovedFromWorld() => world.floatingOrigin.removeListener(this);

  /// The world moved back by [by]: the places waited on with it. Cells and
  /// their files keep true coordinates; what is in the world moved itself.
  @override
  void onOriginShift(Vector3 by) {
    for (final pin in store.pins) {
      pin.position.sub(by);
    }
    // a sub-level placed by its volume, still being made: where it goes
    for (final e in world.query(const [StreamingVolumeComponent])) {
      if (e.getComponent<StreamingVolumeComponent>()!.state?.place case (final at, _, _)) at.sub(by);
    }
  }

  @override
  void update(double deltaTime) {
    _deltaTime = deltaTime;
    final clock = Stopwatch()..start();

    // Where it streams around.
    final sources = <(Vector3, double)>[];
    for (final e in world.query(const [StreamingSourceComponent, TransformComponent])) {
      final s = e.getComponent<StreamingSourceComponent>()!;
      if (!s.enabled || !e.isActiveInHierarchy) continue;
      sources.add((e.getComponent<TransformComponent>()!.position, s.rangeScale));
    }
    if (sources.isEmpty) {
      final eye = camera?.call();
      if (eye != null) sources.add((eye, 1));
    }
    var fast = false;
    for (final pin in store.pins) {
      sources.add((pin.position, pin.rangeScale));
      if (pin.fast && pin.waiting) fast = true;
    }
    // Cells are where the build put them, in true coordinates.
    final origin = world.floatingOrigin.offset;
    final trueSources = [
      for (final (p, scale) in sources) (Vector3(p.x + origin.x, p.y + origin.y, p.z + origin.z), scale),
    ];

    final toLoad = <StreamingCellState>[];
    final work = <StreamingCellState>[];
    var reading = 0;
    var maxLoading = 2;
    var budget = frameBudgetMs;
    WorldStreamingState? level;

    // A streamed level's cells.
    for (final entity in entities) {
      final c = entity.getComponent<WorldStreamingComponent>();
      if (c == null) continue;
      final state = level = _stateOf(c);
      maxLoading = c.maxLoading;
      budget = c.frameBudgetMs;
      if (!c.enabled || c.layers.isEmpty) continue;
      for (final cell in state.cells) {
        final layer = c.layers[cell.info.layer.clamp(0, c.layers.length - 1)];
        var nearest = double.infinity;
        for (final (p, scale) in trueSources) {
          nearest = math.min(nearest, _distance(cell.info.bounds, p) / math.max(layer.loadRange * scale, 1e-6));
        }
        cell.nearness = nearest;
        final keep = nearest <= layer.unloadRange / math.max(layer.loadRange, 1e-6);
        if (_plan(state.store, cell, want: nearest <= 1, keep: keep, toLoad: toLoad)) reading++;
      }
      break; // one streamed level a world
    }

    // Sub-levels.
    for (final e in world.query(const [StreamingVolumeComponent, TransformComponent])) {
      final v = e.getComponent<StreamingVolumeComponent>()!;
      var state = v.state;
      if (state != null && state.info.path != v.scene) {
        // another scene: what the old one made goes
        if (state.status != StreamingCellStatus.unloaded) _beginUnload(state);
        if (state.status == StreamingCellStatus.unloading) work.add(state);
        if (state.status != StreamingCellStatus.unloaded) continue;
        state = null;
      }
      if (v.scene.isEmpty) continue;
      state = v.state ??= StreamingCellState(
        StreamingCellInfo(layer: -1, cx: 0, cz: 0, path: v.scene, bounds: Aabb3()),
      );
      final t = e.getComponent<TransformComponent>()!;
      var nearest = double.infinity;
      for (final (p, scale) in sources) {
        nearest = math.min(nearest, _outside(t.position, v.size, p) / math.max(scale, 1e-6));
      }
      state.nearness = nearest / math.max(v.margin, 1);
      final on = v.enabled && e.isActiveInHierarchy;
      if (_plan(store, state, want: on && nearest <= v.margin, keep: on && nearest <= v.margin * 1.5 + 2, toLoad: toLoad)) {
        reading++;
      }
      if (v.relative && (state.status == StreamingCellStatus.unloaded || state.status == StreamingCellStatus.reading)) {
        final turn = Quaternion.identity();
        t.rotationInto(turn);
        state.place = (Vector3.copy(t.position), turn, Vector3.copy(t.scale));
      }
      if (!v.relative) state.place = null;
    }

    toLoad.sort((a, b) => a.nearness.compareTo(b.nearness));
    // Behind a loading screen, many side by side: each wait for the disk
    // there is a wait for the next frame.
    final most = fast ? math.max(maxLoading, _fastLoading) : math.max(maxLoading, 1);
    for (final cell in toLoad) {
      if (reading >= most) break;
      reading++;
      _startLoad(cell);
    }

    // Making and removing, within the budget: removing first (it frees),
    // then the nearest. One step always, so nothing starves.
    final all = [...?level?.cells, for (final e in world.query(const [StreamingVolumeComponent])) ?e.getComponent<StreamingVolumeComponent>()!.state];
    work
      ..addAll(all.where((c) => c.status == StreamingCellStatus.unloading && !work.contains(c)))
      ..addAll([
        for (final c in all)
          if (c.status == StreamingCellStatus.building) c,
      ]..sort((a, b) => a.nearness.compareTo(b.nearness)));
    final limit = fast ? double.infinity : budget;
    var steps = 0;
    outer:
    for (final cell in work) {
      while (cell.status == StreamingCellStatus.building || cell.status == StreamingCellStatus.unloading) {
        if (steps > 0 && clock.elapsedMicroseconds / 1000 >= limit) break outer;
        if (cell.status == StreamingCellStatus.building) {
          _buildStep(level, cell);
        } else {
          _unloadStep(level, cell);
        }
        steps++;
      }
    }

    _settlePins(level);
    if (level != null) {
      level.lastFrameMs = clock.elapsedMicroseconds / 1000;
      level.longestFrameMs = math.max(level.longestFrameMs, level.lastFrameMs);
    }
  }

  /// What [cell] does next: starts loading (into [toLoad]) when [want]ed,
  /// stops when not [keep]. True while it is being read.
  bool _plan(
    StreamingStore store,
    StreamingCellState cell, {
    required bool want,
    required bool keep,
    required List<StreamingCellState> toLoad,
  }) {
    switch (cell.status) {
      case StreamingCellStatus.unloaded:
        if (want && !_failed.contains(cell)) toLoad.add(cell);
      case StreamingCellStatus.reading:
        if (keep) return true;
        cell
          ..generation += 1
          ..status = StreamingCellStatus.unloaded;
      case StreamingCellStatus.building:
      case StreamingCellStatus.loaded:
        if (!keep) _beginUnload(cell);
      case StreamingCellStatus.unloading:
        break;
    }
    return false;
  }

  /// Places waited on: done once all within range of them has loaded (and
  /// every sub-level whose volume holds them), streamed around a little
  /// longer.
  void _settlePins(WorldStreamingState? level) {
    if (store.pins.isEmpty) return;
    final c = world.query(const [WorldStreamingComponent]).firstOrNull?.getComponent<WorldStreamingComponent>();
    store.pins.removeWhere((pin) {
      if (!pin.waiting) {
        pin.linger -= _deltaTime;
        return pin.linger <= 0;
      }
      if (level != null && c != null && c.enabled && c.layers.isNotEmpty) {
        final at = world.floatingOrigin.toTrue(pin.position);
        for (final cell in level.cells) {
          final layer = c.layers[cell.info.layer.clamp(0, c.layers.length - 1)];
          if (_distance(cell.info.bounds, at) <= layer.loadRange * pin.rangeScale &&
              cell.status != StreamingCellStatus.loaded &&
              !_failed.contains(cell)) {
            return false;
          }
        }
      }
      for (final e in world.query(const [StreamingVolumeComponent, TransformComponent])) {
        final v = e.getComponent<StreamingVolumeComponent>()!;
        final s = v.state;
        if (!v.enabled || s == null || _failed.contains(s)) continue;
        if (_outside(e.getComponent<TransformComponent>()!.position, v.size, pin.position) <= v.margin &&
            s.status != StreamingCellStatus.loaded) {
          return false;
        }
      }
      pin.complete();
      return false;
    });
  }

  WorldStreamingState _stateOf(WorldStreamingComponent c) {
    final old = c.state;
    if (old != null && identical(_builtFrom[old], c.cells)) return old;
    // New cells (a new build): what the old ones made goes.
    if (old != null) {
      for (final cell in old.cells) {
        for (final e in cell.entities) {
          if (e.isAlive) world.saveIds.unloading(() => world.destroyEntity(e, withChildren: false));
        }
      }
    }
    final state = WorldStreamingState(c.cells, store);
    _builtFrom[state] = c.cells;
    return c.state = state;
  }

  /// How far [p] is from a cell's [b]ounds across the ground.
  static double _distance(Aabb3 b, Vector3 p) {
    final dx = math.max(math.max(b.min.x - p.x, 0.0), p.x - b.max.x);
    final dz = math.max(math.max(b.min.z - p.z, 0.0), p.z - b.max.z);
    return math.sqrt(dx * dx + dz * dz);
  }

  /// How far [p] is outside a box of [size] about [centre] (0 inside).
  static double _outside(Vector3 centre, Vector3 size, Vector3 p) {
    double gap(double c, double half, double v) => math.max((v - c).abs() - half, 0);
    final dx = gap(centre.x, size.x / 2, p.x), dy = gap(centre.y, size.y / 2, p.y), dz = gap(centre.z, size.z / 2, p.z);
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  void _startLoad(StreamingCellState cell) {
    cell.status = StreamingCellStatus.reading;
    final generation = ++cell.generation;
    bool current() => cell.generation == generation && cell.status == StreamingCellStatus.reading;
    unawaited(() async {
      try {
        final text = await read(cell.info.path);
        if (!current()) return;
        final decoded = text.length > 64 * 1024 ? await compute(_decodeJson, text) : jsonDecode(text);
        if (!current()) return;
        final json = (decoded! as Map).cast<String, dynamic>();
        await world.context.prefabLibrary.loadScene(json);
        final models = prefetch;
        if (models != null && cell.info.models.isNotEmpty) {
          try {
            await models(cell.info.models);
          } on Object catch (error) {
            debugPrint('WorldStreaming: a model of ${cell.info.path} could not be read: $error');
          }
        }
        if (!current()) return;
        final entries = [for (final e in (json['entities'] as List? ?? const [])) (e as Map).cast<String, dynamic>()];
        final groups = <List<Map<String, dynamic>>>[];
        final counts = json['groups'];
        if (counts is List && counts.isNotEmpty) {
          var at = 0;
          for (final n in counts) {
            final end = math.min(at + (n as num).toInt(), entries.length);
            groups.add(entries.sublist(at, end));
            at = end;
          }
          if (at < entries.length) groups.add(entries.sublist(at));
        } else if (entries.isNotEmpty) {
          // A scene of its own (a sub-level): made whole, its parents
          // named across it.
          groups.add(entries);
        }
        cell
          ..pending = groups
          ..built = 0
          ..version = (json['version'] as num?)?.toInt() ?? SceneFormat.current
          ..status = StreamingCellStatus.building;
      } on Object catch (error) {
        if (!current()) return;
        debugPrint('WorldStreaming: could not load ${cell.info.path}: $error');
        _failed.add(cell);
        cell.status = StreamingCellStatus.unloaded;
      }
    }());
  }

  void _buildStep(WorldStreamingState? level, StreamingCellState cell) {
    final pending = cell.pending;
    if (pending == null || cell.built >= pending.length) {
      _finishBuild(level, cell);
      return;
    }
    final index = cell.built++;
    List<Entity> made;
    try {
      // a cell's (or a sub-level's) file in true coordinates, brought into
      // the world's; a sub-level placed by its volume is placed below
      made = SceneLoader.load(
        world,
        {'version': cell.version, 'entities': pending[index]},
        trueCoordinates: cell.place == null,
      );
    } on Object catch (error) {
      debugPrint('WorldStreaming: an entity of ${cell.info.path} could not be made: $error');
      made = const [];
    }
    if (cell.place case (final at, final turn, final size)) _place(made, at, turn, size);
    for (var k = 0; k < made.length; k++) {
      final e = made[k];
      final s = e.getComponent<StreamingComponent>();
      final id = world.saveIds.idOf(e);
      if (id == null && !(s?.persist ?? false)) {
        cell.entities.add(e);
        continue;
      }
      // Its key: the build's, its save ID, or where it is in its file.
      final key = s != null && s.key.isNotEmpty
          ? s.key
          : id != null
          ? '${cell.info.path}@$id'
          : '${cell.info.path}#$index.$k';
      if (!_restore(e, key)) continue;
      cell.entities.add(e);
      _persisted[e] = key;
    }
    level?.made += made.length;
    if (cell.built >= pending.length) _finishBuild(level, cell);
  }

  /// Puts the top ones of [made] as a volume at [at], turned by [turn] and
  /// scaled by [size], places it: what is under them follows.
  void _place(List<Entity> made, Vector3 at, Quaternion turn, Vector3 size) {
    final own = Quaternion.identity();
    for (final e in made) {
      if (e.getComponent<ParentComponent>()?.parentId != null) continue;
      final t = e.getComponent<TransformComponent>();
      if (t == null) continue;
      final p = Vector3(t.position.x * size.x, t.position.y * size.y, t.position.z * size.z);
      turn.rotate(p);
      t.position.setFrom(at + p);
      t.rotationInto(own);
      own.premultiply(turn);
      t
        ..setRotation(own)
        ..scale.setValues(t.scale.x * size.x, t.scale.y * size.y, t.scale.z * size.z);
      world.transformHierarchy.propagateFrom(e);
    }
  }

  void _finishBuild(WorldStreamingState? level, StreamingCellState cell) {
    cell
      ..pending = null
      ..status = StreamingCellStatus.loaded;
    if (level != null && cell.info.layer >= 0) {
      level
        ..loads += 1
        ..version += 1;
    }
  }

  /// Puts [e] back as [store] saved it under [key]; false when it was saved
  /// destroyed (and is destroyed again).
  bool _restore(Entity e, String key) {
    if (!store.saved.containsKey(key)) return true;
    final saved = store.saved[key];
    if (saved == null) {
      world.destroyEntity(e);
      return false;
    }
    EntityState.restore(world, e, saved);
    return true;
  }

  /// Whether [entity] came with a cell (or a sub-level) and is kept as it
  /// goes: marked to persist, or with a [SaveIdComponent].
  bool keeps(Entity entity) => _persisted[entity] != null;

  /// What persists, of cells that went and of those that are loaded, as JSON
  /// values: for a saved game. Null when there is nothing.
  Map<String, dynamic>? save() {
    final shot = saveShot();
    if (shot == null) return null;
    return {
      'saved': <String, dynamic>{
        for (final MapEntry(:key, :value) in (shot['saved'] as Map<String, Object?>).entries)
          key: value is EntityShot ? value.toJson() : value,
      },
    };
  }

  /// [save], with an [EntityShot] for what is loaded: quicker to take, for a
  /// JSON encoder to put in order later.
  @internal
  Map<String, dynamic>? saveShot() {
    final saved = <String, Object?>{...store.saved};
    for (final cell in _allCells()) {
      if (cell.status != StreamingCellStatus.unloading) _keep(cell, saved);
    }
    return saved.isEmpty ? null : {'saved': saved};
  }

  /// Puts back what [save] gave (null: nothing was kept). What is loaded is
  /// set as it was; a cell that lost something it had then loads again.
  void restore(Map<String, dynamic>? json) {
    store.saved.clear();
    if (json != null) store.restore(json);
    for (final cell in _allCells()) {
      var again = false;
      for (final e in [...cell.entities]) {
        final key = _persisted[e];
        if (key == null) continue;
        final known = store.saved.containsKey(key);
        if (!known || (!e.isAlive && store.saved[key] != null)) {
          // As its file has it, or destroyed since.
          again = true;
        } else if (e.isAlive) {
          _restore(e, key);
        }
      }
      if (!again) continue;
      switch (cell.status) {
        case StreamingCellStatus.building || StreamingCellStatus.loaded:
          _beginUnload(cell, keep: false);
        case _:
          break;
      }
    }
  }

  /// Every cell of the streamed level, and every sub-level.
  Iterable<StreamingCellState> _allCells() sync* {
    for (final e in world.query(const [WorldStreamingComponent])) {
      if (e.getComponent<WorldStreamingComponent>()!.state case final state?) {
        yield* state.cells;
        break; // one streamed level a world
      }
    }
    for (final e in world.query(const [StreamingVolumeComponent])) {
      if (e.getComponent<StreamingVolumeComponent>()!.state case final state?) yield state;
    }
  }

  /// Puts what [cell] made and persists into [saved], as it is.
  void _keep(StreamingCellState cell, Map<String, Object?> saved) {
    for (final e in cell.entities) {
      final key = _persisted[e];
      if (key == null) continue;
      final shot = e.isAlive ? EntityShot.of(world, e) : null;
      saved[key] = identical(saved, store.saved) ? shot?.toJson() : shot;
    }
  }

  void _beginUnload(StreamingCellState cell, {bool keep = true}) {
    if (keep) _keep(cell, store.saved);
    cell
      ..pending = null
      ..status = StreamingCellStatus.unloading;
    final c = world.query(const [WorldStreamingComponent]).firstOrNull?.getComponent<WorldStreamingComponent>();
    if (cell.info.layer >= 0) c?.state?.version++;
  }

  void _unloadStep(WorldStreamingState? level, StreamingCellState cell) {
    // A few dozen at a time: removing is cheap, the budget is checked
    // between steps.
    var n = 0;
    while (cell.entities.isNotEmpty && n < 32) {
      final e = cell.entities.removeLast();
      if (e.isAlive) {
        // Gone with its cell, not destroyed by the game.
        world.saveIds.unloading(() => world.destroyEntity(e, withChildren: false));
        level?.removed++;
      }
      n++;
    }
    if (cell.entities.isNotEmpty) return;
    cell
      ..status = StreamingCellStatus.unloaded
      ..place = null;
    if (level != null && cell.info.layer >= 0) level.unloads++;
  }
}
