# AI characters

_Gameplay_ · Have characters think with behaviour trees: what they know, what they see and hear, how they move and hide, and how a squad takes turns.

A character thinks with a **behaviour tree**: a small chart of what to do, which it goes through ten times a second. What it knows is on its **blackboard**, and its **senses** put there what they notice.

## A guard

```dart
world.createEntityWithComponents([
  TransformComponent(position: Vector3(4, 0, -2)),
  SensesComponent(looksFor: 'player'),
  BehaviorTreeComponent(treePath: 'assets/ai/guard.bt.json'),
]);
```

The tree is a file you draw in the editor's **Behaviour Tree** window (the *AI Editor* plugin). The same in code:

```dart
BehaviorTreeComponent.of(
  BtSelector()
    ..children = [
      // While it knows of someone, go after them; this cuts the walk short.
      BtSequence()
        ..decorators = [BtCompare('target', takesOver: true)]
        ..children = [BtMoveTo('targetAt', speed: 4, within: 2), BtFace('targetAt')],
      // Else wander about its post.
      BtSequence()
        ..children = [
          BtFindPlace('place', around: 'post', radius: 8),
          BtMoveTo('place'),
          BtWait(1, spread: 2),
        ],
    ],
)
```

Each character needs nodes of its own, so make a new tree for each.

## How a tree runs

Every node ends in success or failure, or goes on running.

| Node | What it does |
|---|---|
| `BtSelector` | Runs its children in order until one succeeds: "the first that works" |
| `BtSequence` | Runs its children in order while they succeed: "one after another" |
| `BtParallel` | Runs them all at once |
| `BtRandom` | Runs one by chance |
| `BtUtility` | Runs the one worth most now, by the `BtScore` on each |
| `BtSubtree` | Runs another file in its place |

**Decorators** sit on a node and decide whether it runs: `BtCompare` (a value is set, equal, less, more), `BtChance`, `BtCooldown`, `BtTimeLimit`, `BtRepeat`, `BtInvert`, `BtToken`. One with `takesOver` cuts short whatever a selector is doing further down as soon as its node may run.

**Services** go on beside a node while it runs: `BtMeasure` keeps how far it is to something.

## Your own nodes

```dart
engine.context.ai.nodes
  ..task('shoot', (run, params) {
    fireAt(run.entity, run.blackboard.get<Entity>('target'));
    return BtStatus.success;
  }, label: 'Shoot')
  ..condition('isHurt', (run, params) => healthOf(run.entity) < 30);
```

Register them before a level loads, in the game and in the editor's entry point; the editor then offers them. For a task that keeps something while it runs, extend `BtTask` and add it with `nodes.add(BtNodeType(...))`.

## The blackboard

Values by name: numbers, texts, `true` and `false`, places (`Vector3`) and entities. `BehaviorTreeComponent.values` sets what one character starts with.

- `blackboard.place('target')` is a place, or where an entity is now.
- An entity that was destroyed counts as not set.
- `game.alarm` is `alarm` in `context.variables`, which missions, dialogues and saved games know too.

Give the entity a `SaveIdComponent` and a saved game keeps its blackboard.

## Senses

`SensesComponent` looks for entities with a tag. It sees in a cone, not through walls (3-D or 2-D physics), needs a moment to be sure, and remembers for a while. Set `closeRange` to have it notice what is right behind it too. What has a `HealthComponent` with none left is forgotten.

| On the blackboard | What it is |
|---|---|
| `target` | Who it knows of; not set when it knows of no one |
| `targetSeen` | Whether it sees them now |
| `targetAt` | Where they were last seen |
| `noiseAt` | Where it last heard something |

Tell characters of a noise with an event, and hear what they notice with another:

```dart
world.events.fire(AiNoiseEvent(muzzle, reach: 60, by: player));
world.events.on<AiNoticedEvent>((e) => e.lost ? calm() : alarm(e.entity));
```

## Moving

`BtMoveTo` and `BtFace` ask the character's **mover**. The engine's own goes straight there, with the character's body or velocity, and knows nothing of walls. With the Navigation kit, a character with a `NavAgent3DComponent` walks the navmesh, and trees get four more nodes: *Find cover*, *Find where to peek*, *Leave cover* and *While in cover*.

For another way of moving, extend `AiMover` and add it: `engine.context.ai.movers.add(MyMover())`.

## Squads

`SquadComponent` puts characters in a squad. Members tell each other what they notice, and `BtToken('attack', most: 2)` lets only two of them attack at once; whoever has waited longest is next.

## What it costs

Two hundred characters that look, listen and think take about half a millisecond a frame. Far from the camera they think less often: ten times a second within 40 units, once beyond 160. Set `near`, `far` and `farTicksPerSecond` on the `BehaviorTreeSystem` for a world of another size, such as a 2-D one in pixels. All characters share a few rays a frame for looking (`SensesSystem.raysPerStep`).

## When something is off

- **It does nothing:** a file that cannot be read, or a node nothing is registered as, is named in the console once.
- **What is it doing?** Select it in the editor while the game plays: its tree lights up what runs and shows its blackboard.
- `engine.context.ai.trees.validate(file)` lists what is wrong with a tree; use it in a test over your files.
