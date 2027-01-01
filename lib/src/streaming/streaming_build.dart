/// Cutting a level into an always-loaded part and cells.
library;

import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Aabb3, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart' show PrefabExpander, SceneFormat;

import '../ecs/ecs.dart';
import 'streaming_components.dart';

/// One hierarchy of a level — a root and everything under it — as its
/// scene file stores it ([entries], parents named inside it, the root
/// first), and where it is: the [bounds] of what it draws, in the world,
/// or only its root's [position].
final class StreamingGroup {
  /// A hierarchy of [entries].
  StreamingGroup(this.entries, {this.bounds, this.position});

  /// Its entries, as a scene file holds them.
  final List<Map<String, dynamic>> entries;

  /// What it draws, in the world; null when unknown.
  final Aabb3? bounds;

  /// Where its root is; used when [bounds] is null.
  final Vector3? position;
}

/// What keeps a hierarchy in a level's always-loaded part, and which grid
/// a streamed one goes in.
final class StreamingRules {
  /// Rules keeping [alwaysLoaded] types loaded, putting things [largeSize]
  /// metres across or more in the `far` grid, and keeping loaded what is
  /// wider than [maxCells] cells of its grid.
  const StreamingRules({
    this.alwaysLoaded = defaultAlwaysLoaded,
    this.largeSize = 8,
    this.maxCells = 2,
  });

  /// Components whose entities must always be there: cameras, the sky and
  /// the sun, input, the listener, characters, vehicles, ragdolls, the
  /// level's HLOD and streaming, and a streaming source.
  static const Set<String> defaultAlwaysLoaded = {
    'WorldStreamingComponent',
    'StreamingSourceComponent',
    'StreamingVolumeComponent',
    'Hlod3DComponent',
    'EnvironmentComponent',
    'TimeOfDayComponent',
    'WeatherComponent',
    'WeatherSoundComponent',
    'PostProcessVolumeComponent',
    'VirtualCameraComponent',
    'CameraStateComponent',
    'CameraMixerComponent',
    'CameraBlendListComponent',
    'CameraStateDrivenComponent',
    'CameraTargetGroupComponent',
    'OrbitFollowComponent',
    'FirstPersonComponent',
    'InputComponent',
    'AudioListenerComponent',
    'CharacterBody3DComponent',
    'WheeledVehicle3DComponent',
    'VehicleWheel3DComponent',
    'Ragdoll3DComponent',
  };

  /// Component types whose entities stay loaded; a kit adds its own
  /// (a player controller, a game manager).
  final Set<String> alwaysLoaded;

  /// Metres across from which a thing goes in the `far` grid.
  final double largeSize;

  /// A thing wider than this many cells of its grid stays loaded.
  final double maxCells;

  /// Whether [entries] (a hierarchy) must always be loaded: one of them is
  /// of an [alwaysLoaded] type, a sun, or a body that moves.
  bool keepsLoaded(List<Map<String, dynamic>> entries) {
    for (final e in entries) {
      for (final c in _components(e)) {
        final type = c['type'];
        if (alwaysLoaded.contains(type)) return true;
        final fields = c['fields'];
        if (fields is! Map) continue;
        if (type == 'Light3DComponent' && fields['kind'] == 'directional') return true;
        if (type == 'RigidBody3DComponent' && fields['bodyType'] != null && fields['bodyType'] != 'static') {
          return true;
        }
      }
    }
    return false;
  }
}

/// A level cut by [StreamingBuild.cut]: the always-loaded part (a scene
/// file, holding the [WorldStreamingComponent] that lists the cells) and
/// each cell's file, by path.
final class StreamingCut {
  StreamingCut._(this.world, this.cells, this.alwaysLoaded, this.streamed, this.info);

  /// The always-loaded part, as a scene file.
  final Map<String, dynamic> world;

  /// Each cell's file, by its path.
  final Map<String, Map<String, dynamic>> cells;

  /// Entries in [world] and in the cells.
  final int alwaysLoaded, streamed;

  /// The cells, as the streaming component lists them.
  final List<StreamingCellInfo> info;

  @override
  String toString() {
    final byLayer = <int, int>{};
    for (final c in info) {
      byLayer[c.layer] = (byLayer[c.layer] ?? 0) + 1;
    }
    return '${info.length} cells (${byLayer.entries.map((e) => '${e.value} in grid ${e.key}').join(', ')}) '
        'holding $streamed entries; $alwaysLoaded always loaded';
  }
}

/// Cuts a level for streaming: each hierarchy either stays in the level's
/// always-loaded part (the kinds [StreamingRules] keep, what a
/// [StreamingComponent] says is, what has no place) or goes to the cell of
/// its grid its middle is in. The editor's Build Streaming calls it with
/// the level as Save writes it.
abstract final class StreamingBuild {
  /// Where streamed levels go: flat, declared once under `assets:`.
  static const String directory = 'assets/streaming';

  /// The always-loaded part of [scene]: what a game loads to stream it.
  static String worldPathFor(String scene) => '$directory/$scene.world.json';

  /// The file of [scene]'s cell ([cx], [cz]) of grid [layer].
  static String cellPathFor(String scene, String layer, int cx, int cz) => '$directory/$scene.$layer.$cx.$cz.cell.json';

  /// Cuts [groups] (the level's hierarchies, in its order) of [scene],
  /// whose file's other sections are [header]. [codecs] encodes the
  /// streaming component; its grids are the level's own
  /// [WorldStreamingComponent]'s, when it has one, else the default ones.
  static StreamingCut cut({
    required String scene,
    required Map<String, dynamic> header,
    required List<StreamingGroup> groups,
    required ComponentDefinitionRegistry codecs,
    StreamingRules rules = const StreamingRules(),
    int version = SceneFormat.current,
  }) {
    // The level's own streaming settings, if it has them.
    WorldStreamingComponent? settings;
    int? settingsGroup;
    for (var g = 0; g < groups.length && settings == null; g++) {
      for (final e in groups[g].entries) {
        for (final c in _components(e)) {
          if (c['type'] != 'WorldStreamingComponent') continue;
          final decoded = codecs.decode(c);
          if (decoded is WorldStreamingComponent) {
            settings = decoded;
            settingsGroup = g;
          }
        }
      }
    }
    final streaming = settings ?? WorldStreamingComponent();
    final layers = streaming.layers.isEmpty ? [...StreamingLayerInfo.defaults] : streaming.layers;
    streaming
      ..layers = layers
      ..scene = scene;
    final far = layers.indexWhere((l) => l.name == 'far');

    final kept = <Map<String, dynamic>>[];
    final cells = <(int, int, int), _CellBuild>{};
    var streamed = 0;
    for (var g = 0; g < groups.length; g++) {
      final group = groups[g];
      if (group.entries.isEmpty) continue;
      if (g == settingsGroup) continue; // written last, with the cells
      final own = _componentOf(group.entries.first, 'StreamingComponent');
      final fields = own?['fields'] is Map ? (own!['fields'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
      final mode = StreamingMode.values.firstWhere((m) => m.name == fields['mode'], orElse: () => StreamingMode.auto);
      final box = group.bounds ?? (group.position == null ? null : Aabb3.minMax(group.position!, group.position!));
      if (mode == StreamingMode.alwaysLoaded || box == null || (mode == StreamingMode.auto && rules.keepsLoaded(group.entries))) {
        kept.addAll(group.entries);
        continue;
      }
      final size = math.max(box.max.x - box.min.x, box.max.z - box.min.z);
      final named = fields['layer'] is String && (fields['layer'] as String).isNotEmpty
          ? layers.indexWhere((l) => l.name == fields['layer'])
          : -1;
      final layer = named >= 0 ? named : (size >= rules.largeSize && far >= 0 ? far : 0);
      final info = layers[layer];
      if (mode == StreamingMode.auto && size > info.cellSize * rules.maxCells) {
        kept.addAll(group.entries);
        continue;
      }
      final cx = ((box.min.x + box.max.x) / 2 / info.cellSize).floor();
      final cz = ((box.min.z + box.max.z) / 2 / info.cellSize).floor();
      final cell = cells[(layer, cx, cz)] ??= _CellBuild(cellPathFor(scene, info.name, cx, cz));
      cell.add(group.entries, box);
      streamed += group.entries.length;
    }

    // Each cell's file; persisting entities given their keys.
    final files = <String, Map<String, dynamic>>{};
    final infos = <StreamingCellInfo>[];
    final ordered = cells.entries.toList()
      ..sort((a, b) {
        final (la, xa, za) = a.key;
        final (lb, xb, zb) = b.key;
        return la != lb ? la - lb : (xa != xb ? xa - xb : za - zb);
      });
    for (final MapEntry(key: (layer, cx, cz), value: cell) in ordered) {
      var n = 0;
      final models = <String>{};
      for (final e in cell.entries) {
        for (final c in _components(e)) {
          final f = c['fields'];
          if (f is! Map) continue;
          if (c['type'] == 'ModelComponent' && f['model'] is String && (f['model'] as String).isNotEmpty) {
            models.add(f['model'] as String);
          }
          if (c['type'] == 'StreamingComponent' && f['persist'] == true) {
            f['key'] = '$scene/${layers[layer].name}.$cx.$cz/${n++}';
          }
        }
      }
      files[cell.path] = {
        'version': version,
        'entities': cell.entries,
        'groups': cell.groups,
      };
      infos.add(
        StreamingCellInfo(
          layer: layer,
          cx: cx,
          cz: cz,
          path: cell.path,
          bounds: cell.bounds,
          entities: cell.entries.length,
          models: models.toList()..sort(),
          prefabs: PrefabExpander.pathsIn(cell.entries).toList()..sort(),
        ),
      );
    }
    streaming.cells = infos;

    // The always-loaded part, with the streaming component listing them.
    final encoded = codecs.encode(streaming)!;
    final List<Map<String, dynamic>> settingsEntries;
    if (settingsGroup != null) {
      settingsEntries = [
        for (final e in groups[settingsGroup].entries)
          {
            ...e,
            'components': [
              for (final c in _components(e)) c['type'] == 'WorldStreamingComponent' ? encoded : c,
            ],
          },
      ];
    } else {
      settingsEntries = [
        {
          'name': 'World Streaming',
          'components': [encoded],
        },
      ];
    }
    final world = <String, dynamic>{
      ...header,
      'version': version,
      'entities': [...kept, ...settingsEntries],
    }..remove('editor');
    return StreamingCut._(world, files, kept.length + settingsEntries.length, streamed, infos);
  }
}

final class _CellBuild {
  _CellBuild(this.path);

  final String path;
  final List<Map<String, dynamic>> entries = [];
  final List<int> groups = [];
  final Aabb3 bounds = Aabb3()..setEmpty();

  void add(List<Map<String, dynamic>> group, Aabb3 box) {
    // Deep enough copies that keys written into one cell's entries touch
    // nothing else.
    for (final e in group) {
      entries.add({
        ...e,
        'components': [
          for (final c in _components(e))
            {
              ...c,
              if (c['fields'] is Map) 'fields': Map<String, dynamic>.of((c['fields'] as Map).cast<String, dynamic>()),
            },
        ],
      });
    }
    groups.add(group.length);
    bounds.addBox(box);
  }
}

List<Map<String, dynamic>> _components(Map<String, dynamic> entry) => [
  for (final c in (entry['components'] as List? ?? const [])) (c as Map).cast<String, dynamic>(),
];

Map<String, dynamic>? _componentOf(Map<String, dynamic> entry, String type) {
  for (final c in _components(entry)) {
    if (c['type'] == type) return c;
  }
  return null;
}
