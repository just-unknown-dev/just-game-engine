# Missions

_Gameplay_ · Give the player things to do from `.mission.json` files: objectives in order or all at once, time limits, failing and trying again from a checkpoint, rewards, and markers that show the way.

A mission says what there is to do, when it goes wrong and what comes of it. `MissionSystem`, one of the default systems, plays it. How far it is belongs to the saved game.

```json assets/missions/harbour_job.mission.json
{
  "formatVersion": 1,
  "title": "The harbour job",
  "objectives": [
    {
      "id": "go",
      "type": "reach",
      "text": "Go to the harbour",
      "params": {"target": "Harbour Gate", "radius": 5}
    },
    {
      "id": "guards",
      "type": "defeat",
      "text": "Deal with the guards",
      "params": {"tag": "harbour_guard"},
      "checkpoint": true
    },
    {
      "id": "van",
      "type": "signal",
      "text": "Take the van",
      "params": {"name": "van_taken", "target": "Van"},
      "seconds": 90
    }
  ],
  "failWhen": [
    {
      "id": "died",
      "type": "defeat",
      "text": "You died",
      "params": {"target": "Player"}
    }
  ],
  "onDone": [{"type": "add", "params": {"name": "money", "by": 500}}]
}
```

## Begin one

Put a **Mission Trigger** (Gameplay) on an entity: the mission begins when the player comes near. Or begin it in code:

```dart
final missions = engine.world.missions!;
await missions.start('assets/missions/harbour_job.mission.json');
```

A mission that names others in `after` begins only when those are done.

## Objectives

| Type | Done when |
|---|---|
| `reach` | The player is within `radius` of `target` (an entity's name) or `at` (`[x, y, z]`), for `seconds` |
| `leave` | The player is more than `radius` away from it, for `seconds` |
| `defeat` | `target`, or everyone tagged `tag` (or `count` of them), is dead or destroyed |
| `signal` | The signal `name` was given `count` times: `engine.context.signals.emit('van_taken')` |
| `value` | The game's value `name` (`context.variables`) compares with `to` as `is` says: `equals`, `more`, `less`, `isSet`, … |
| `wait` | `seconds` have passed |
| `task` | The game says so: `missions.complete(path, 'id')` |
| `sequence` | All its `objectives` are done, one after another |
| `all` | All its `objectives` are done, in any order |
| `any` | One of its `objectives` is done |

Any of them can have:

- `optional`: the mission goes on without it.
- `seconds`: how long there is for it. The mission fails when they are over.
- `checkpoint`: a retry comes back to here.
- `marker`: what shows the way: `target` or `tag`, `icon`, `color`, and `route` for a line along the roads on the map. One that names a place (`target`, `at`) has a marker there by itself; `"hidden": true` takes it away.
- `onDone`: effects, as below.

`failWhen` holds objectives nobody should reach, such as `leave` with a radius round the van. Their text says why it failed.

## Rewards and other effects

`onStart`, `onDone` and `onFail` are lists of effects: `set` and `add` change a game's value, `signal` gives a signal, `start` begins another mission, and `show`, `hide` and `destroy` do that to an entity (`target`) or everyone with a `tag`.

## Show it

```dart
import 'package:just_game_engine/widgets.dart';

Positioned(
  left: 16,
  top: 16,
  width: 280,
  child: MissionTracker(world: engine.world),
)
```

It shows the title, what to do now, how much of it is done and the time left. Give it a `builder` for a look of your own, `translate` for other languages. Markers appear on the maps and, with a `MarkerLayer`, over the game: see [Maps & the way there](maps.md).

## When it goes wrong

```dart
world.events.on<MissionFailedEvent>((e) => showFailed(e.mission.failure));

await missions.retry(path); // back to the last checkpoint
missions.abandon(path);     // as if it had never begun
```

A retry puts back the level and the game's values as they were. That works for what a saved game would keep, so give enemies, pickups and the player a Save ID: see [Saved games](saves.md). `MissionStartedEvent`, `MissionStepEvent` and `MissionDoneEvent` tell of the rest.

## Your own kinds

```dart
class PhotoGoal extends MissionGoal {
  @override
  bool update(double deltaTime) => camera.hasPictureOf(params.text('of'));
}

engine.context.missions
  ..goals.add('photo', PhotoGoal.new)
  ..effects.add('fireworks', (world, params) => launch(world));
```

Register them before a mission that uses them begins. `save` and `restore` keep what your objective counts in a saved game.

## When something is off

- **It does not begin:** a file that cannot be read is named in the console, and so is an objective or effect nothing is registered as.
- **Is the file right?** `MissionFile.parse(text).validate()` lists what is wrong with it. Use it in a test over your files.
