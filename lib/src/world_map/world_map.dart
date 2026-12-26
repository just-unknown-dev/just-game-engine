/// The world map
///
/// Where things are and the way there: a level's map, baked in the editor
/// ([WorldMapComponent], [WorldMapPicture]), a world's markers
/// (`world.markers`, [WorldMarkers]; [MapMarkerComponent] on an entity),
/// and the way to one of them (`world.guide`, [MapGuide]), found by a
/// [MapRouter]. The widgets that show them are in
/// `package:just_game_engine/widgets.dart`: `MiniMap`, `WorldMapView` and
/// `MarkerLayer`.
library;

export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show WorldMapFile;
export 'map_guide.dart';
export 'map_marker_component.dart';
export 'map_space.dart';
export 'marker_icons.dart';
export 'world_map_component.dart';
export 'world_map_definitions.dart';
export 'world_map_painter.dart' show MapStyle;
export 'world_map_picture.dart';
export 'world_markers.dart';
