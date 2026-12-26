/// Markers: what shows the player where things are, on the map and over the
/// game.
library;

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/painting.dart' show Color;
import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import 'map_marker_component.dart';

/// One marker: an icon at a place, or on an entity, which it follows.
final class WorldMarker {
  /// A marker known as [id], at [at] (in the world, as positions are) or on
  /// [entity].
  WorldMarker(
    this.id, {
    Vector3? at,
    this.entity,
    this.icon = 'dot',
    this.color = const Color(0xFFFFC94A),
    this.label = '',
    this.onMap = true,
    this.onScreen = true,
    this.staysOnEdge = true,
    this.route = false,
    this.lift = 2,
  }) : assert(at != null || entity != null, 'Say where it is.'),
       at = at == null ? null : Vector3.copy(at);

  /// What it is known as; another with the same ID takes its place.
  final String id;

  /// Where it was when it was made; null for one on an [entity].
  /// [WorldMarkers.placeOf] says where it is now.
  final Vector3? at;

  /// What it is on; null for a place.
  final Entity? entity;

  /// Its picture, by the name it has in `context.markerIcons`.
  final String icon;

  /// Its colour.
  final Color color;

  /// What it is called.
  final String label;

  /// Whether maps show it.
  final bool onMap;

  /// Whether it is shown over the game.
  final bool onScreen;

  /// Whether it stays at the edge of the map or the screen when what it
  /// marks is beyond.
  final bool staysOnEdge;

  /// Whether the map shows the way to it (`world.guide`).
  final bool route;

  /// How far above its place it is over the game, in the world's units.
  final double lift;
}

/// A world's markers: `world.markers`. What a mission, the player's own
/// waypoint and [MapMarkerComponent]s show comes together here, for the
/// widgets that draw it (`MiniMap`, `WorldMapView`, `MarkerLayer`).
///
/// ```dart
/// world.markers.add(WorldMarker('exit', at: exit, icon: 'flag'));
/// world.markers.remove('exit');
/// ```
final class WorldMarkers extends ChangeNotifier {
  WorldMarkers._(this.world);

  /// Whose they are.
  final World world;

  final Map<String, WorldMarker> _markers = {};

  // Where those at a place are, in true coordinates: the world may shift.
  final Map<String, Vector3> _places = {};

  /// The ID of the marker the player put on the map ([setWaypoint]).
  static const String waypointId = 'waypoint';

  /// Adds [marker], in place of one with the same ID.
  void add(WorldMarker marker) {
    _markers[marker.id] = marker;
    if (marker.at case final at?) {
      _places[marker.id] = world.floatingOrigin.toTrue(at);
    }
    notifyListeners();
  }

  /// Removes the marker called [id].
  void remove(String id) {
    if (_markers.remove(id) != null) notifyListeners();
  }

  /// Removes those whose ID [test] picks.
  void removeWhere(bool Function(String id) test) {
    final before = _markers.length;
    _markers.removeWhere((id, _) => test(id));
    if (_markers.length != before) notifyListeners();
  }

  /// Those added, the first first; not those on entities by component.
  Iterable<WorldMarker> get added => _markers.values;

  /// The marker called [id], or null.
  WorldMarker? operator [](String id) => _markers[id];

  /// Puts the player's own marker at [at], or takes it away (null).
  void setWaypoint(Vector3? at) => at == null
      ? remove(waypointId)
      : add(
          WorldMarker(
            waypointId,
            at: at,
            icon: 'pin',
            color: const Color(0xFFB07CFF),
          ),
        );

  /// Where [marker] is now, in the world; null when its entity is gone. A
  /// place of its own: keep it as long as you like.
  Vector3? placeOf(WorldMarker marker) {
    final entity = marker.entity;
    if (entity == null) {
      final place = _places[marker.id];
      if (place == null) return null;
      return Vector3.copy(place)..sub(world.floatingOrigin.offset);
    }
    if (!entity.isAlive) return null;
    final at = entity.getComponent<TransformComponent>()?.position;
    return at == null ? null : Vector3.copy(at);
  }

  /// Every marker there is now with its place: those added, and those on
  /// entities ([MapMarkerComponent]).
  Iterable<(WorldMarker, Vector3)> get placed sync* {
    for (final entity in world.query(const [
      MapMarkerComponent,
      TransformComponent,
    ])) {
      if (!entity.isActive) continue;
      final c = entity.getComponent<MapMarkerComponent>()!;
      yield (
        WorldMarker(
          'entity ${entity.id}',
          entity: entity,
          icon: c.icon,
          color: c.color,
          label: c.label,
          onMap: c.onMap,
          onScreen: c.onScreen,
          staysOnEdge: c.staysOnEdge,
          lift: c.lift,
        ),
        Vector3.copy(entity.getComponent<TransformComponent>()!.position),
      );
    }
    for (final marker in [..._markers.values]) {
      final at = placeOf(marker);
      if (at != null) yield (marker, at);
    }
  }
}

final class _Markers {
  final Expando<WorldMarkers> of = Expando();
}

/// A world's markers.
extension WorldMarkersOfWorld on World {
  /// What shows the player where things are.
  WorldMarkers get markers =>
      context.slot(_Markers, _Markers.new).of[this] ??= WorldMarkers._(this);
}
