/// A marker on an entity: a shop, a friend, a parked car.
library;

import 'package:flutter/painting.dart' show Color;

import '../ecs/ecs.dart';

/// Shows where its entity is: on the map ([onMap]) and, when asked, on the
/// screen ([onScreen]).
///
/// For markers that come and go in code, use `world.markers`.
class MapMarkerComponent extends Component {
  /// A marker with [icon], in [color].
  MapMarkerComponent({
    this.icon = 'dot',
    this.color = const Color(0xFFFFFFFF),
    this.label = '',
    this.onMap = true,
    this.onScreen = false,
    this.staysOnEdge = false,
    this.lift = 2,
  });

  /// Its picture, by the name it has in `context.markerIcons`.
  String icon;

  /// Its colour.
  Color color;

  /// What it is called; shown on the world map.
  String label;

  /// Whether maps show it.
  bool onMap;

  /// Whether it is shown over the game where the entity is.
  bool onScreen;

  /// Whether it stays at the edge of the map or the screen when what it
  /// marks is beyond.
  bool staysOnEdge;

  /// How far above the entity's position it is over the game, in the
  /// world's units.
  double lift;
}
