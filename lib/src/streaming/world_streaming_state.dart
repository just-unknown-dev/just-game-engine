/// What a streamed level has loaded, is loading and keeps.
library;

import 'dart:async';

import 'package:just_dart/just_dart.dart' show Quaternion, Vector3;

import '../ecs/ecs.dart';
import 'streaming_components.dart';

/// Where a cell is in its coming and going.
enum StreamingCellStatus {
  /// Not in the world.
  unloaded,

  /// Its file, prefabs and models being read.
  reading,

  /// Its entities being made, a few a frame.
  building,

  /// All its entities made.
  loaded,

  /// Its entities being removed, a few a frame.
  unloading,
}

/// One cell's state.
final class StreamingCellState {
  StreamingCellState(this.info);

  /// The cell as built.
  final StreamingCellInfo info;

  /// Where it is.
  StreamingCellStatus status = StreamingCellStatus.unloaded;

  /// Its file's entries, by hierarchy, while it is built.
  List<List<Map<String, dynamic>>>? pending;

  /// How many of [pending] are made.
  int built = 0;

  /// The scene format its file is in.
  int version = 0;

  /// Its entities, as made.
  final List<Entity> entities = [];

  /// How far the nearest source is from it, in its grid's ranges (1: at
  /// the load range), at the last look.
  double nearness = double.infinity;

  /// Bumped each time it starts loading: a read that finishes for an older
  /// one is dropped.
  int generation = 0;

  /// Where a sub-level placed by its volume goes
  /// ([StreamingVolumeComponent.relative]): the volume's place, turn and
  /// size when it began loading; null for things where they were saved.
  (Vector3, Quaternion, Vector3)? place;
}

/// A place streamed around until what is within range of it has loaded,
/// and for half a second after (time for the game to move the player
/// there): [WorldStreamingState.loadAround]'s.
final class StreamingPin {
  StreamingPin._(this.position, this.rangeScale, this.fast);

  /// Where.
  final Vector3 position;

  /// Its ranges as a share of each grid's.
  final double rangeScale;

  /// Whether cells for it are made without the frame budget (a loading
  /// screen).
  final bool fast;

  final Completer<void> _done = Completer<void>();

  /// Completes once every cell within range of [position] has loaded.
  Future<void> get done => _done.future;

  /// Whether it is still waiting.
  bool get waiting => !_done.isCompleted;

  /// Seconds it is still streamed around once done.
  double linger = 0.5;

  /// Done (the system calls this).
  void complete() {
    if (!_done.isCompleted) _done.complete();
  }
}

/// What a world's streaming keeps whatever is loaded: the entities marked
/// to persist as their cells (or sub-levels) went ([saved]), and the places
/// waited on ([pins]). `WorldStreamingSystem.store`; a streamed level's
/// [WorldStreamingState] shares it.
final class StreamingStore {
  /// What entities marked to persist were when their cells went, by key;
  /// null for one destroyed. Put back as their cells load again; save it
  /// with a game ([toJson]) to keep it between sessions.
  final Map<String, Map<String, dynamic>?> saved = {};

  /// Places streamed around until loaded ([loadAround]).
  final List<StreamingPin> pins = [];

  /// Streams around [position] too (ranges [rangeScale] times the grids')
  /// until everything within range of it (and any sub-level whose volume
  /// it is in) has loaded — for a teleport or a loading screen. [fast]
  /// makes what it waits for without the frame budget.
  Future<void> loadAround(Vector3 position, {double rangeScale = 1, bool fast = false}) {
    final pin = StreamingPin._(Vector3.copy(position), rangeScale, fast);
    pins.add(pin);
    return pin.done;
  }

  /// [saved], to keep with a saved game.
  Map<String, dynamic> toJson() => {'saved': saved};

  /// Puts back what [toJson] wrote: entities in cells not yet loaded come
  /// back as saved.
  void restore(Map<String, dynamic> json) {
    final s = json['saved'];
    if (s is! Map) return;
    saved
      ..clear()
      ..addAll({
        for (final MapEntry(:key, :value) in s.entries)
          key as String: value == null ? null : (value as Map).cast<String, dynamic>(),
      });
  }
}

/// What a streamed level ([WorldStreamingComponent]) has loaded and is
/// loading; kept on the component as `state`. What it keeps of entities
/// whose cells went is in [store], the world's.
final class WorldStreamingState {
  /// The state of [cells], keeping what persists in [store].
  WorldStreamingState(List<StreamingCellInfo> cells, [StreamingStore? store])
    : cells = [for (final c in cells) StreamingCellState(c)],
      store = store ?? StreamingStore() {
    for (final c in this.cells) {
      _at[(c.info.layer, c.info.cx, c.info.cz)] = c;
    }
  }

  /// Every cell.
  final List<StreamingCellState> cells;

  /// What persists and the places waited on: the world's.
  final StreamingStore store;

  final Map<(int, int, int), StreamingCellState> _at = {};

  /// [StreamingStore.saved].
  Map<String, Map<String, dynamic>?> get saved => store.saved;

  /// [StreamingStore.pins].
  List<StreamingPin> get pins => store.pins;

  /// Moves on whenever a cell finishes loading or starts going.
  int version = 0;

  // ── Numbers ──

  /// Cells loaded and unloaded so far.
  int loads = 0, unloads = 0;

  /// Entities made and removed so far.
  int made = 0, removed = 0;

  /// The longest a frame's streaming work took, in milliseconds, and the
  /// last frame's.
  double longestFrameMs = 0, lastFrameMs = 0;

  /// The cell at ([cx], [cz]) of grid [layer], if the build made one.
  StreamingCellState? cellAt(int layer, int cx, int cz) => _at[(layer, cx, cz)];

  /// Cells in each status.
  int count(StreamingCellStatus status) => cells.where((c) => c.status == status).length;

  /// Whether every cell holding things whose middle is at ([x], [z]) — in
  /// each grid of [layers] — has loaded: what the level built there is all
  /// in the world.
  bool settledAt(double x, double z, List<StreamingLayerInfo> layers) {
    for (var l = 0; l < layers.length; l++) {
      final size = layers[l].cellSize;
      final c = _at[(l, (x / size).floor(), (z / size).floor())];
      if (c != null && c.status != StreamingCellStatus.loaded) return false;
    }
    return true;
  }

  /// [StreamingStore.loadAround].
  Future<void> loadAround(Vector3 position, {double rangeScale = 1, bool fast = false}) =>
      store.loadAround(position, rangeScale: rangeScale, fast: fast);

  /// [StreamingStore.toJson].
  Map<String, dynamic> toJson() => store.toJson();

  /// [StreamingStore.restore].
  void restore(Map<String, dynamic> json) => store.restore(json);
}
