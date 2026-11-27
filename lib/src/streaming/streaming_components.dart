/// A streamed level's grids and cells, what it streams around, and how an
/// entity takes part.
library;

import 'package:just_dart/just_dart.dart' show Aabb3, Vector3;

import '../ecs/ecs.dart';
import 'world_streaming_state.dart';

/// One grid a streamed level is cut into: cells [cellSize] metres a side,
/// each loaded while a streaming source is within [loadRange] metres of
/// what it holds (across the ground: x and z) and unloaded once none is
/// within [unloadRange] (a little farther, so a source at the edge does
/// not load and unload it by turns).
final class StreamingLayerInfo {
  /// A grid named [name].
  const StreamingLayerInfo({
    required this.name,
    this.cellSize = 64,
    this.loadRange = 160,
    this.unloadRange = 200,
  });

  /// Reads one saved by [toJson].
  factory StreamingLayerInfo.fromJson(Map<String, dynamic> json) {
    double n(String k, double d) => (json[k] as num?)?.toDouble() ?? d;
    final load = n('loadRange', 160);
    return StreamingLayerInfo(
      name: json['name'] as String? ?? 'near',
      cellSize: n('cellSize', 64),
      loadRange: load,
      unloadRange: n('unloadRange', load * 1.25),
    );
  }

  /// Small things: 64 m cells, loaded within 160 m.
  static const StreamingLayerInfo near = StreamingLayerInfo(name: 'near');

  /// Big things (8 m across or more): 256 m cells, loaded within 640 m.
  static const StreamingLayerInfo far = StreamingLayerInfo(
    name: 'far',
    cellSize: 256,
    loadRange: 640,
    unloadRange: 720,
  );

  /// [near] and [far].
  static const List<StreamingLayerInfo> defaults = [near, far];

  /// What the build and the ranges call it.
  final String name;

  /// Metres a side of a cell.
  final double cellSize;

  /// Within this many metres of a source, a cell loads.
  final double loadRange;

  /// Beyond this many metres from every source, a loaded cell goes.
  final double unloadRange;

  /// As saved.
  Map<String, dynamic> toJson() => {
    'name': name,
    'cellSize': cellSize,
    'loadRange': loadRange,
    'unloadRange': unloadRange,
  };
}

/// One cell of a streamed level, as the build wrote it: its grid
/// ([layer], an index into [WorldStreamingComponent.layers]), its place
/// ([cx], [cz]), its file ([path]), what it holds in the world ([bounds]),
/// and what its things draw with, to read before they are made ([models],
/// [prefabs]).
final class StreamingCellInfo {
  /// A cell at ([cx], [cz]) of grid [layer].
  StreamingCellInfo({
    required this.layer,
    required this.cx,
    required this.cz,
    required this.path,
    required this.bounds,
    this.entities = 0,
    this.models = const [],
    this.prefabs = const [],
  });

  /// Reads one saved by [toJson].
  factory StreamingCellInfo.fromJson(Map<String, dynamic> json) {
    final b = [
      for (final v in (json['bounds'] as List? ?? const [0, 0, 0, 0, 0, 0])) (v as num).toDouble(),
    ];
    List<String> strings(String k) => [for (final s in (json[k] as List? ?? const [])) s as String];
    return StreamingCellInfo(
      layer: (json['layer'] as num?)?.toInt() ?? 0,
      cx: (json['cx'] as num?)?.toInt() ?? 0,
      cz: (json['cz'] as num?)?.toInt() ?? 0,
      path: json['path'] as String? ?? '',
      bounds: Aabb3.minMax(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5])),
      entities: (json['entities'] as num?)?.toInt() ?? 0,
      models: strings('models'),
      prefabs: strings('prefabs'),
    );
  }

  /// Its grid: an index into [WorldStreamingComponent.layers].
  final int layer;

  /// Its place in its grid.
  final int cx, cz;

  /// Its file (a scene file holding its entities), asset-relative.
  final String path;

  /// What it holds, in the world.
  final Aabb3 bounds;

  /// How many entries its file holds.
  final int entities;

  /// The models its things draw: read before they are made.
  final List<String> models;

  /// The prefab files its entries are instances of.
  final List<String> prefabs;

  /// As saved.
  Map<String, dynamic> toJson() => {
    'layer': layer,
    'cx': cx,
    'cz': cz,
    'path': path,
    'bounds': [bounds.min.x, bounds.min.y, bounds.min.z, bounds.max.x, bounds.max.y, bounds.max.z],
    'entities': entities,
    if (models.isNotEmpty) 'models': models,
    if (prefabs.isNotEmpty) 'prefabs': prefabs,
  };
}

/// A streamed level: one entity of the level's always-loaded part holds
/// it, its [cells] written by the editor's Build Streaming, which cuts the
/// level into them. While [enabled], `WorldStreamingSystem` loads each
/// cell as a streaming source (a [StreamingSourceComponent], or the camera
/// when there is none) comes within its grid's load range, and lets it go
/// beyond the unload range — making its entities a few milliseconds a frame
/// ([frameBudgetMs]), reading at most [maxLoading] files at once.
///
/// What it has done is in [state] (`loaded`, `loadAround`, what entities
/// kept when their cell went).
class WorldStreamingComponent extends Component {
  /// A streamed level of [cells] in [layers].
  WorldStreamingComponent({
    this.enabled = true,
    this.scene = '',
    List<StreamingLayerInfo>? layers,
    List<StreamingCellInfo>? cells,
    this.frameBudgetMs = 2,
    this.maxLoading = 2,
  }) : layers = layers ?? [...StreamingLayerInfo.defaults],
       cells = cells ?? [];

  /// Whether cells load and unload. Off, what is loaded stays.
  bool enabled;

  /// The scene it was built from.
  String scene;

  /// The grids, each with its cell size and ranges. A range can change at
  /// any time; a cell size only with a new build.
  List<StreamingLayerInfo> layers;

  /// The cells, as built.
  List<StreamingCellInfo> cells;

  /// Milliseconds a frame for making and removing entities.
  double frameBudgetMs;

  /// Cell files read at once.
  int maxLoading;

  // ── Runtime ──

  /// What is loaded, loading and kept; made by `WorldStreamingSystem` when
  /// it first sees this.
  WorldStreamingState? state;
}

/// Streams the level around its entity: cells within range of it load.
/// Put it on the player, a vehicle, anything the world must be there for;
/// with none in the world, the camera is the source.
class StreamingSourceComponent extends Component {
  /// A source whose ranges are [rangeScale] times the grids'.
  StreamingSourceComponent({this.enabled = true, this.rangeScale = 1});

  /// Whether it streams.
  bool enabled;

  /// Its ranges as a share of each grid's (2: twice as far).
  double rangeScale;
}

/// A sub-level: the scene [scene] loaded into the world while a streaming
/// source (a [StreamingSourceComponent], the camera when there is none, a
/// place waited on) is in this entity's box — [size] metres across about
/// it, its x, y and z as the world's — or within [margin] metres of it,
/// and let go once every source is farther than half as far again. A
/// building's inside, a cave, a level's hand-made piece: made as a scene
/// of its own, placed where it was made, or ([relative]) as the volume is
/// placed, turned and scaled.
///
/// Its entities are made and removed a few milliseconds a frame like a
/// cell's, and those marked to persist are kept the same way. Build
/// Streaming leaves the volume's own entity always loaded.
class StreamingVolumeComponent extends Component {
  /// A volume loading [scene].
  StreamingVolumeComponent({
    this.scene = '',
    Vector3? size,
    this.margin = 10,
    this.relative = false,
    this.enabled = true,
  }) : size = size ?? Vector3(20, 10, 20);

  /// The sub-level: a scene file, asset-relative
  /// (`assets/scenes/cave.scene.json`).
  String scene;

  /// Its box's size, metres, about the entity.
  Vector3 size;

  /// How far outside the box a source loads it, in metres.
  double margin;

  /// Whether the sub-level is placed as the volume is (its origin at the
  /// volume, turned and scaled with it) rather than where it was made.
  bool relative;

  /// Whether it loads at all; off, what is loaded goes.
  bool enabled;

  // ── Runtime ──

  /// What it has loaded; made by `WorldStreamingSystem`.
  StreamingCellState? state;
}

/// How an entity is streamed ([StreamingComponent.mode]).
enum StreamingMode {
  /// Streamed unless it is the kind that must always be there (a camera,
  /// the sun, a body that moves, a character, a vehicle) or too big for a
  /// cell; its grid picked by its size.
  auto,

  /// Streamed, whatever it is.
  stream,

  /// Always loaded, in the level's always-loaded part.
  alwaysLoaded,
}

/// How an entity (and what is under it) takes part in streaming: in which
/// grid, whether it is streamed at all, and whether what the game does to
/// it is kept while its cell is unloaded ([persist]: a broken crate stays
/// broken, a killed enemy gone). A root's says for its whole hierarchy;
/// [persist] is each entity's own.
class StreamingComponent extends Component {
  /// Streamed as [mode] says.
  StreamingComponent({
    this.mode = StreamingMode.auto,
    this.layer = '',
    this.persist = false,
    this.key = '',
  });

  /// Whether it is streamed.
  StreamingMode mode;

  /// The grid it goes in, by name; empty: picked by its size.
  String layer;

  /// Whether its state is kept while its cell is unloaded: saved as the
  /// cell goes, put back as it comes; destroyed, it stays destroyed.
  bool persist;

  /// What its kept state is filed under; the build gives each persisting
  /// entity its own.
  String key;
}
