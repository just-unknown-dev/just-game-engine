/// A scene's hierarchical levels of detail, as baked.
library;

import 'package:just_dart/just_dart.dart' show Aabb3, Vector3;

import '../../ecs/ecs.dart';

/// One baked HLOD cluster: where it is, what it stood for when it was
/// baked (a hash of its members), which mesh of the proxy model is its
/// proxy, and below what screen size that proxy is drawn.
final class HlodClusterInfo {
  /// A cluster of [level] (1 a cell, 2 a region) at cell ([cx], [cz]) (a
  /// region's first cell), its proxy the proxy model's node [node].
  HlodClusterInfo({
    required this.level,
    required this.cx,
    required this.cz,
    required this.node,
    required this.hash,
    required this.screenSize,
    required this.bounds,
    this.error = 0,
    this.triangles = 0,
    this.members = 0,
  });

  /// Reads one saved by [toJson].
  factory HlodClusterInfo.fromJson(Map<String, dynamic> json) {
    double n(String k) => (json[k] as num?)?.toDouble() ?? 0;
    final b = [for (final v in (json['bounds'] as List? ?? const [0, 0, 0, 0, 0, 0])) (v as num).toDouble()];
    return HlodClusterInfo(
      level: (json['level'] as num?)?.toInt() ?? 1,
      cx: (json['cx'] as num?)?.toInt() ?? 0,
      cz: (json['cz'] as num?)?.toInt() ?? 0,
      node: (json['node'] as num?)?.toInt() ?? 0,
      hash: (json['hash'] as num?)?.toInt() ?? 0,
      screenSize: n('screenSize'),
      bounds: Aabb3.minMax(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5])),
      error: n('error'),
      triangles: (json['triangles'] as num?)?.toInt() ?? 0,
      members: (json['members'] as num?)?.toInt() ?? 0,
    );
  }

  /// 1 for a cell, 2 for a region of cells.
  final int level;

  /// The cell (a region's first cell, its lowest x and z).
  final int cx, cz;

  /// The proxy model's node that is its proxy.
  final int node;

  /// What it stood for when baked: its members' hash (a region's, its
  /// cells'). Another hash at run time: the scene changed, the cluster is
  /// not used.
  final int hash;

  /// Below this screen size its proxy is drawn.
  final double screenSize;

  /// Everything it holds, in the world.
  final Aabb3 bounds;

  /// How far its proxy is off what it stands for, in metres.
  final double error;

  /// Its proxy's triangles.
  final int triangles;

  /// How many entities it stood for.
  final int members;

  /// As saved.
  Map<String, dynamic> toJson() => {
    'level': level,
    'cx': cx,
    'cz': cz,
    'node': node,
    'hash': hash,
    'screenSize': screenSize,
    'bounds': [bounds.min.x, bounds.min.y, bounds.min.z, bounds.max.x, bounds.max.y, bounds.max.z],
    'error': error,
    'triangles': triangles,
    'members': members,
  };
}

/// A scene's hierarchical levels of detail (HLOD), as the editor baked
/// them: the scene's still shapes and models grouped into [cellSize] cells
/// and regions of [regionCells] × [regionCells] cells, each drawn from far
/// away as one merged, simplified mesh — its proxy, its materials baked
/// into one atlas — from [model] (a cooked model beside the scene, a node
/// a cluster). The editor's Build HLOD makes it; one entity per scene
/// holds it.
///
/// A cluster is used only while it stands for what the scene holds: when
/// what is in a cell changes (moved, added, removed, restyled), its
/// cluster (and its region) is left out until the next bake, and its
/// things are drawn as they are. In a streamed level a cell whose things
/// are not all loaded counts as baked ([cellHashes]): its proxy stands in
/// for what is not there.
class Hlod3DComponent extends Component {
  /// HLOD from [model] for [clusters].
  Hlod3DComponent({
    this.model = '',
    this.enabled = true,
    this.cellSize = 32,
    this.regionCells = 4,
    this.fadeSeconds = 0.3,
    List<HlodClusterInfo>? clusters,
    List<(int, int, int)>? cellHashes,
  }) : clusters = clusters ?? [],
       cellHashes = cellHashes ?? [];

  /// The proxies (a cooked model, `.jmodel`), project-relative.
  String model;

  /// Whether the clusters are used.
  bool enabled;

  /// Metres a side of a cell, as baked.
  double cellSize;

  /// Cells a side of a region, as baked.
  int regionCells;

  /// How long a switch between a cluster's things and its proxy fades.
  double fadeSeconds;

  /// The baked clusters.
  List<HlodClusterInfo> clusters;

  /// Every cell's hash as baked (x, z, hash), those with no cluster of
  /// their own too: a region's hash is made of them where a streamed
  /// level has not loaded what the cell holds.
  List<(int, int, int)> cellHashes;

  // ── Runtime ──

  /// Clusters in use (their hash still the scene's), and those left out:
  /// what the renderer found at its last look.
  int clustersInUse = 0;

  /// Clusters whose cell changed since the bake.
  int clustersStale = 0;
}
