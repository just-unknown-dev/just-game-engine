/// The level's map, and how the editor bakes it.
library;

import '../ecs/ecs.dart';

/// Says which map ([map]) is this level's, for `world.guide.map` and the
/// map widgets, and how the editor takes its picture (Bake Map on its
/// card).
///
/// One a level. Left out of the picture: what moves by itself (characters,
/// moving bodies), entities with a map marker, and those tagged
/// [offMapTag].
class WorldMapComponent extends Component {
  /// The map at the path [map], a `*.worldmap.json`.
  WorldMapComponent({
    this.map = '',
    this.detail = 0,
    this.centerX = 0,
    this.centerY = 0,
    this.width = 0,
    this.height = 0,
    this.ceiling = 0,
  });

  /// The tag of what is not on the map.
  static const String offMapTag = 'off_map';

  /// The path of its map; empty until it is baked.
  String map;

  /// Pixels a unit of the level; 0 for as many as make a picture of at most
  /// 4,096 pixels a side, and no more than 2 a metre in a 3-D level or 1 a
  /// unit in a 2-D one.
  double detail;

  /// The part of the level that is baked: [width] by [height] round
  /// ([centerX], [centerY]), an x and a z (3-D) or y (2-D). All there is
  /// when [width] or [height] is 0.
  double centerX, centerY, width, height;

  /// How many metres up a 3-D level is cut off, to see under a roof; 0 for
  /// not at all.
  double ceiling;
}
