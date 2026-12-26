# Maps & the way there

_Gameplay_ · Show a minimap and a world map baked in the editor, mark places on them and over the game, and lead the player along the roads.

The map is a picture of the level, taken once in the editor. In the game it is laid under a few icons, so it costs the 3-D scene no draws. It works for 2-D levels too.

## Bake it

1. Add a **World Map** (Gameplay) to an entity in the level.
2. Press **Bake Map** on its card. The picture goes to `assets/maps/`, cut into tiles, and the folder is added to `pubspec.yaml`.
3. Bake again when the level has changed.

The level is drawn as it stands in the editor, by its own light. What moves by itself is left out: characters, falling bodies, and things with a map marker. Tag anything else that should not be there `off_map`.

| Setting | Meaning |
|---|---|
| Pixels a unit | How sharp it is; 0 chooses by the level's size |
| Middle, width, height | The part to bake; all of the level when 0 |
| Cut off above | How many metres up a roof is cut away |

The game reads the map with the level: `world.guide.map`. Only the tiles in view are in memory.

## Show it

```dart
import 'package:just_game_engine/widgets.dart';

Positioned(
  right: 16,
  bottom: 16,
  width: 180,
  height: 180,
  child: MiniMap(
    world: engine.world,
    camera: engine.camera.mainCamera,
    radius: 120,
    onTap: openMap,
  ),
)
```

`MiniMap` turns with the camera (`turns: false` keeps north up). `WorldMapView` is the big one: drag, pinch or scroll to move about, tap to set a waypoint. A `WorldMapController` moves it from keys or a controller. `MapStyle` sets the colours and sizes.

North is +z in a 3-D level. Without a baked map both still show the markers and the way, on a plain ground.

## Markers

Put a **Map Marker** on an entity: a shop, a friend, a parked car. For ones that come and go, use code:

```dart
world.markers
  ..add(WorldMarker('shop', at: shopDoor, icon: 'house', label: 'Shop'))
  ..add(WorldMarker('van', entity: van, route: true))
  ..setWaypoint(place); // the player's own; null takes it away

world.markers.remove('shop');
```

`MarkerLayer(world: …, camera: …)` over the game shows them where they are, or at the edge of the screen when that is out of sight. Those with `onScreen: false` are only on the map. Add pictures of your own to `engine.context.markerIcons`.

## The way there

`world.guide` leads to the player's waypoint, or else to the last marker with `route`. The maps draw its path.

```dart
Text('${world.guide.distance.round()} m')
```

It needs something that knows the roads. The Traffic kit does: with its `TrafficSystem` in the world, the way follows the lanes, keeps to one-way streets, and is found again when the player strays. A game with other roads sets a router of its own:

```dart
class Trails implements MapRouter {
  @override
  List<Vector3>? routeBetween(Vector3 from, Vector3 to, {Vector3? going}) =>
      trails.shortest(from, to);
}

world.guide.router = Trails();
```

While the player drives, tag the car `player` as well and switch the character off: maps, missions and the guide follow the tagged entity that is on.

In a [streamed level](https://pub.dev/packages/just_streaming_kit) only loaded roads are known, so keep the road network in the part that is always loaded.

The waypoint is kept in a saved game.
