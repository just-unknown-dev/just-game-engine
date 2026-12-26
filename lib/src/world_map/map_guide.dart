/// The way there: what a satnav shows.
library;

import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import 'world_map_component.dart';
import 'world_map_picture.dart';
import 'world_markers.dart';

/// Finds a way along the roads. A traffic kit's lanes are one; a game with
/// roads of its own makes another.
abstract interface class MapRouter {
  /// The way from [from] to [to], both places in the world, as points along
  /// it; null when there is none. [going] is the way the player moves, a
  /// direction, when they do.
  List<Vector3>? routeBetween(Vector3 from, Vector3 to, {Vector3? going});
}

/// Shows the player the way to a marker: `world.guide`. Maps draw its
/// [path].
///
/// It goes to the player's own waypoint (`world.markers.setWaypoint`), else
/// to the last marker added that asks for a route ([WorldMarker.route]).
/// The way is found by [router], again when the player leaves it.
///
/// ```dart
/// world.markers.setWaypoint(shop);
/// Text('${world.guide.distance.round()} m');
/// ```
final class MapGuide {
  MapGuide._(this.world);

  /// Whose it is.
  final World world;

  /// Finds the way; null shows none.
  MapRouter? router;

  /// The level's map, read by `WorldMapSystem` from the [WorldMapComponent]
  /// in it. Null while it is read, and for a level without one. The map
  /// widgets show it unless they are given another.
  WorldMapPicture? get map => _map;
  WorldMapPicture? _map;

  /// The tag of who is guided.
  String who = EngineTags.player;

  /// How near the waypoint counts as there, and takes it away.
  double arriveWithin = 12;

  /// How far off the way the player may be before another is found.
  double strayBeyond = 30;

  String? _to;
  // In true coordinates: the world may shift.
  List<Vector3> _points = const [];
  final Vector3 _dest = Vector3.zero();
  final Vector3 _last = Vector3.zero();
  Vector3? _going;
  final Vector3 _here = Vector3.zero();
  bool _hasLast = false;
  int _at = 0;
  double _along = 0;
  double _wait = 0;
  double _distance = 0;

  /// The marker it shows the way to; null when there is none.
  WorldMarker? get destination {
    final to = _to;
    return to == null ? null : world.markers[to];
  }

  /// How far it is still, along the way; straight there when no way is
  /// known, 0 with nowhere to go.
  double get distance => _distance;

  /// Whether a way is known.
  bool get hasPath => _points.length > 1;

  /// The way still to go from where the player is, as points in true
  /// coordinates (`world.floatingOrigin`).
  Iterable<Vector3> get path sync* {
    if (!hasPath) return;
    final a = _points[_at], b = _points[_at + 1];
    yield Vector3(
      a.x + (b.x - a.x) * _along,
      a.y + (b.y - a.y) * _along,
      a.z + (b.z - a.z) * _along,
    );
    yield* _points.skip(_at + 1);
  }

  /// Finds the way again at the next step: the roads changed.
  void refresh() {
    _points = const [];
    _wait = 0;
  }

  /// A step of play; `WorldMapSystem` calls it.
  void update(double deltaTime) {
    _wait -= deltaTime;
    final player = world.allTagged(who).where((e) => e.isActive).firstOrNull;
    final position = player?.getComponent<TransformComponent>()?.position;
    if (position != null) _follows(world.floatingOrigin.toTrue(position));
    final marker = _wanted();
    final place = marker == null ? null : world.markers.placeOf(marker);
    if (position == null || marker == null || place == null) {
      _to = null;
      _points = const [];
      _distance = 0;
      return;
    }
    world.floatingOrigin.toTrue(place, place);
    if (marker.id == WorldMarkers.waypointId &&
        _between(_here, place) <= arriveWithin) {
      world.markers.setWaypoint(null);
      return;
    }
    final moved = _to != marker.id || _between(_dest, place) > 10;
    if (moved) {
      _to = marker.id;
      _dest.setFrom(place);
      _points = const [];
      _wait = 0;
    }
    final off = _follow();
    if ((!hasPath || off > strayBeyond) && _wait <= 0) _find(position);
    _distance = hasPath ? _left() : _between(_here, place);
  }

  /// The player is [here]: which way they go, every few metres.
  void _follows(Vector3 here) {
    _here.setFrom(here);
    if (_hasLast) {
      final gone = _between(here, _last);
      if (gone < 4) return;
      // Further than anyone moves in a step: put there.
      _going = gone > 40
          ? null
          : (Vector3.copy(here)
              ..sub(_last)
              ..normalize());
    }
    _hasLast = true;
    _last.setFrom(here);
  }

  WorldMarker? _wanted() {
    if (world.markers[WorldMarkers.waypointId] case final own?) return own;
    WorldMarker? last;
    for (final m in world.markers.added) {
      if (m.route) last = m;
    }
    return last;
  }

  void _find(Vector3 position) {
    // Not found: not asked again at once.
    _wait = 1;
    final router = this.router;
    if (router == null) return;
    final found = router.routeBetween(
      Vector3.copy(position),
      world.floatingOrigin.toLocal(_dest),
      going: _going,
    );
    _points = found == null || found.length < 2
        ? const []
        : [for (final p in found) world.floatingOrigin.toTrue(p)];
    _at = 0;
    _along = 0;
    _follow();
  }

  /// Goes on along the way to where the player is nearest to it, looking a
  /// little ahead; returns how far off it they are.
  double _follow() {
    if (!hasPath) return double.infinity;
    var best = double.infinity, bestAt = _at, bestAlong = _along;
    var ahead = 0.0;
    for (var i = _at; i + 1 < _points.length && ahead < 80; i++) {
      final a = _points[i], b = _points[i + 1];
      final abx = b.x - a.x, aby = b.y - a.y, abz = b.z - a.z;
      final l2 = abx * abx + aby * aby + abz * abz;
      var f = l2 <= 0
          ? 0.0
          : ((_here.x - a.x) * abx +
                    (_here.y - a.y) * aby +
                    (_here.z - a.z) * abz) /
                l2;
      f = f.clamp(i == _at ? _along : 0.0, 1.0);
      final dx = a.x + abx * f - _here.x;
      final dy = a.y + aby * f - _here.y;
      final dz = a.z + abz * f - _here.z;
      final d = dx * dx + dy * dy + dz * dz;
      if (d < best) {
        best = d;
        bestAt = i;
        bestAlong = f;
      }
      ahead += math.sqrt(l2) * (i == _at ? 1 - _along : 1);
    }
    _at = bestAt;
    _along = bestAlong;
    return math.sqrt(best);
  }

  double _left() {
    var left = 0.0;
    Vector3? before;
    for (final p in path) {
      if (before != null) left += _between(before, p);
      before = p;
    }
    return left;
  }

  static double _between(Vector3 a, Vector3 b) {
    final dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }
}

final class _Guides {
  final Expando<MapGuide> of = Expando();
}

/// A world's guide.
extension MapGuideOfWorld on World {
  /// Shows the player the way to a marker.
  MapGuide get guide =>
      context.slot(_Guides, _Guides.new).of[this] ??= MapGuide._(this);
}

/// Keeps the guide's way (`world.guide`) up to date, reads the level's map
/// ([WorldMapComponent]), and keeps the player's waypoint in a saved game. A
/// default system.
class WorldMapSystem extends System implements SavePart {
  /// Keeps `world.guide` up to date.
  WorldMapSystem();

  @override
  int get priority => SystemPriorities.worldMap;

  @override
  List<Type> get requiredComponents => const [WorldMapComponent];

  String _path = '';

  @override
  void update(double deltaTime) {
    var path = '';
    for (final entity in entities) {
      if (!entity.isActive) continue;
      path = entity.getComponent<WorldMapComponent>()!.map;
      if (path.isNotEmpty) break;
    }
    if (path != _path) _show(path);
    world.guide.update(deltaTime);
  }

  /// Shows the map at [path], none when empty.
  void _show(String path) {
    _path = path;
    final guide = world.guide;
    guide._map?.dispose();
    guide._map = null;
    if (path.isNotEmpty) unawaited(_read(path, guide));
  }

  Future<void> _read(String path, MapGuide guide) async {
    try {
      final map = await WorldMapPicture.load(guide.world.context, path);
      if (path != _path) return map.dispose();
      guide._map = map;
    } on Object catch (error) {
      debugPrint('WorldMap: $path cannot be read: $error');
    }
  }

  @override
  void onRemovedFromWorld() => _show('');

  @override
  void dispose() {
    if (_path.isNotEmpty) _show('');
  }

  @override
  String get saveName => 'map';

  @override
  Object? saveState() {
    final at = switch (world.markers[WorldMarkers.waypointId]) {
      null => null,
      final own => world.markers.placeOf(own),
    };
    if (at == null) return null;
    final place = world.floatingOrigin.toTrue(at);
    return {
      'waypoint': [place.x, place.y, place.z],
    };
  }

  @override
  void restoreState(Object? state) => world.markers.setWaypoint(switch (state) {
    {'waypoint': [final num x, final num y, final num z]} =>
      world.floatingOrigin.toLocal(
        Vector3(x.toDouble(), y.toDouble(), z.toDouble()),
      ),
    _ => null,
  });
}
