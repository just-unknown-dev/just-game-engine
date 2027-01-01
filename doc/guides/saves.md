# Saved games

_Core_ · Save and load a game in slots: what the player changed in the level, the game's own values, autosaves, older versions, and going back and forth between levels.

`engine.saves` keeps games in slots, each with a title and a small picture for your menu. A saved game holds what the player changed in the level, the game's variables, and what your own systems add. Everything else comes back from the level's file.

## Say what is saved

Give each thing the player can change a `SaveIdComponent`: doors, crates, pickups, enemies, the player. In the editor it is **Save ID** under Gameplay. Leave walls and trees without one.

```dart
world.createEntityWithComponents([
  TransformComponent(position: Vector3(400, 260, 0)),
  SaveIdComponent(id: 'cellar_door'),
], name: 'Door');
```

- The ID must be one of a kind in its level. Left empty, it is the entity's name.
- The entity's place, its components' saved fields and whether it is switched on are kept. A destroyed one stays destroyed.
- Something your game makes while it runs is made again. Use `SaveIdComponent.unique()`: it has an ID nothing else has, and saves the children too.
- `world.saveIds.find('cellar_door')` finds the entity again.

What only lives while the game runs is not saved: a playing sound, a running timeline, the pose of an animation, a character's fall. Moving bodies keep their speed.

## Save and load

```dart
engine.saves.level = 'harbour'; // the scene's name; load opens it again

await engine.saves.save('slot_1', title: 'The harbour');

for (final slot in await engine.saves.slots()) {
  print('${slot.title}: ${slot.playTime.inMinutes} min, ${slot.savedAt}');
  // slot.picture is a PNG for Image.memory, or null.
}

await engine.saves.load('slot_1');
```

The state is taken between two frames and written out while the game goes on: on a desktop computer that stops it for about 4 ms with 1,000 saved entities and 35 ms with 10,000. A failed save throws a `SaveException` and leaves the slot as it was. Each game is a file in the app's support folder, written whole or not at all; on the web it is in the browser's storage, which holds about 5 MB for the whole site.

`load` clears the world and opens `assets/scenes/<level>.scene.json`. If your levels need more than that, such as players placed by spawners, say how one opens:

```dart
engine.saves.openLevel = (world, level) async {
  world.destroyAllEntities();
  await startLevel(engine, spawners, name: level);
};
```

In a level that streams, changes in cells that are not loaded are kept too. Wait for `loadAround` with `fast: true` at the player before play goes on.

## The game's own values

`engine.context.variables` holds values that belong to the whole game: gold, the chapter, whether the bridge is down. They are saved with it.

```dart
final variables = engine.context.variables;
variables.add('gold', 25);
variables.set('bridge_down', true);
final stop = variables.watch('gold', (gold) => hud.gold = gold as num);
```

A dialogue reads and sets the same ones with `DialogueRunner(variables: engine.context.variables)`.

For more, such as an inventory, implement `SavePart`. A system of the world is saved without being asked; add anything else to `engine.saves.parts`.

```dart
class Inventory implements SavePart {
  final Map<String, int> items = {};

  @override
  String get saveName => 'inventory';

  @override
  Object? saveState() => items;

  @override
  void restoreState(Object? state) {
    items.clear();
    if (state is Map) items.addAll(state.cast<String, int>());
  }
}
```

`restoreState(null)` means there is nothing: a new game, or a saved one from before the part existed. A component with something to keep that its definition doesn't save can implement `SavesState`.

## Autosaves

```dart
engine.saves
  ..autosave = const AutosaveSettings(every: Duration(minutes: 5), keep: 3)
  ..canAutosave = () => !fight.isOn;
```

It saves by the clock and when a `CheckpointComponent` is reached, into `auto_1` to `auto_3` in turn. `GameSavedEvent` says when, for an icon in the corner.

## From level to level

`goTo` leaves the level and opens another. Come back, and the first is as the player left it, also after saving and loading.

```dart
await engine.saves.goTo('cellar');
```

What goes along with the player belongs in the variables or a `SavePart`.

## Try again

After a failure you can go back a few seconds without a loading screen. Only what differs is set:

```dart
final before = engine.saves.capture();
// The player fails.
await engine.saves.restore(before, reopen: false);
```

## When the game changes

Raise `gameVersion` when what you keep changes, and say how an older game becomes a newer one:

```dart
engine.saves
  ..gameVersion = 2
  ..migrations[1] = (game) {
    final variables = game['variables'] as Map;
    variables['gold'] = variables.remove('coins');
  };
```

The engine brings its own component fields up to date. A game saved by a newer version is refused, with a `SaveException`.

## Tests and other stores

Give `SaveGames` a `MemorySaveStore` in a test. To keep games elsewhere, such as in a cloud, implement `SaveStore` and set `engine.saves.store` before the first save.
