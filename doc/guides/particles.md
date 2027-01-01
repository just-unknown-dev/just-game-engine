# Particles, effects & post-processing

_Graphics_ · Particle emitters and presets, deterministic tick-based effects that replay and serialize, and fragment-shader passes over the frame.

Tools for things that burst, move and glow: 2D particle emitters, 3D particle effects, tick-based effects that play the same on every machine, and fragment-shader passes over the frame.

## Particle emitters

A `ParticleEmitterComponent` puts a `ParticleEmitter` on an entity. `ParticleSystem` (priority 48) updates every emitter, keeps it at its entity (`syncPositionFromTransform`, on by default) and, with `removeEntityWhenComplete`, destroys the entity once the emitter has finished. `RenderSystem` draws emitters in layer order, like any renderable.

`ParticleSystem` is not a default system, so add it once. An emitter built in code, as below, is not saved with a scene; for particles a scene saves and the editor places, use `Particles2DComponent` ([below](#particles-in-a-scene)).

`ParticleEffects` has ready-made emitters, each taking the `position` to start at: `explosion`, `fire`, `smoke`, `sparkle`, `rain`, `snow`, `portal`, `magic`, `bloodSplatter`, `dustKick`, `electricSparks`, `waterSplash`, `healAura`, `confetti` and `lavaEmbers`. Some take more, such as `explosion`'s `particleCount` and `color`.

```dart lib/fx.dart
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// A one-shot explosion; the entity goes when its last particle does.
void explode(World world, Vector3 at) {
  if (!world.hasSystem<ParticleSystem>()) {
    world.addSystem(ParticleSystem());
  }
  world.createEntityWithComponents([
    TransformComponent(position: at),
    ParticleEmitterComponent(
      emitter: ParticleEffects.explosion(position: at, color: Colors.amber),
      removeEntityWhenComplete: true,
    ),
  ], name: 'Explosion');
}

/// A flame on a wall torch, drawn in front of the level.
Entity addFlame(World world, Entity torch) => world.createEntityWithComponents([
  TransformComponent(),
  ParentComponent(parentId: torch.id, localPosition: Vector3(0, -40, 0)),
  ParticleEmitterComponent(
    emitter: ParticleEmitter(
      maxParticles: 120,
      emissionRate: 60,
      particleLifetime: 0.8,
      startSize: 10,
      endSize: 2,
      startColor: Colors.orange,
      endColor: Colors.red.withValues(alpha: 0),
      emissionAngle: -math.pi / 2, // up is -Y
      emissionSpread: 0.4,
      speed: 90,
      renderer: SquareParticleRenderer(),
      forces: [
        const GravityForce(Offset(0, -60)),
        WindForce(strength: 20, turbulence: 30),
        const DragForce(coefficient: 0.1),
      ],
    ),
  ),
  LayerComponent(layer: LevelLayers.foreground),
], name: 'Flame');
```

To build your own, a `ParticleEmitter` takes `maxParticles` and:

- Emission: `emissionRate` (particles per second), `duration` (seconds before it stops; null for ever), `emissionAngle` (radians from +X, so up is `-math.pi / 2`), `emissionSpread` (`math.pi * 2` emits every way), `speed` and `speedVariation`.
- Each particle: `particleLifetime`, `startSize` and `endSize`, `startColor` and `endColor`, and `angularVelocity`, with `lifetimeVariation`, `sizeVariation` and `angularVelocityVariation` for randomness.
- `renderer`: `CircleParticleRenderer` by default, or `SquareParticleRenderer`, `TriangleParticleRenderer`, `StarParticleRenderer`, `LineParticleRenderer`, `SpriteParticleRenderer`, `AnimatedSpriteParticleRenderer`, `TextParticleRenderer` or `CustomPathParticleRenderer`.
- `forces`: `GravityForce`, `WindForce`, `DragForce`, `VortexForce`, `AttractorForce`, `RepellerForce`, `NoiseForce` and `BoundaryForce`, or your own `ParticleForce`, whose `advance` runs once per update and `apply` once per particle.
- `subEmitters`: `SubEmitterConfig`s that start another emitter where a particle dies (`SubEmitterTrigger.onDeath`) or at a fraction of its life (`onLifetimeFraction`), with at most `maxInstances` alive at once.

While it runs, `burst(count)` emits at once, setting `isEmitting` to false stops new particles, `addForce` and `removeForce` change the forces, and `reset()` clears it. `isComplete` and `particleCount` say where it is.

### Particles in a scene

`Particles2DComponent` makes its emitter from settings a scene saves (as `Particles2DComponent`) and the editor shows under Effects, so particles can be placed in a level like any shape. It is filed as a `ParticleEmitterComponent`, so `ParticleSystem` runs it and `RenderSystem` draws it; read it back with `entity.getComponent<ParticleEmitterComponent>()`.

- Emission: `rate` (a second), `burst` (sent out at once when it starts), `duration` (0 for as long as it is there), `prewarm` (seconds run through before its first frame, so falling snow is already falling) and `maxParticles`.
- Each particle: `lifetime`, `shape` (`Particle2DShape`: `circle`, `square`, `triangle`, `star`, or `streak` along the way it moves), `startSize` and `endSize`, `startColor` and `endColor`, with `lifetimeVariation` and `sizeVariation`.
- Motion: `direction` and `spread` (radians, shown in degrees; 0 is right, `pi / 2` down), `speed`, `spin`, with their variations, `gravity` (an `Offset`, +Y down) and `drag` (at 1 a particle keeps about a third of its speed after a second).
- `areaWidth` and `areaHeight`: born anywhere in that area round the entity; `syncPositionFromTransform` (Follow entity) and `removeEntityWhenComplete` (Remove when done).

A changed setting makes a new emitter, its particles with it, except `rate`, which a running emitter takes as it is (set it to 0 to stop a stream). `play()` sets a one-shot effect off again; `emit(count)` sends particles out at once.

```dart lib/sparks.dart
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// Sparks from [at] in [color]; the entity goes once the last has.
void sparks(World world, Vector3 at, Color color) =>
    world.createEntityWithComponents([
      TransformComponent(position: at),
      Particles2DComponent(
        rate: 0,
        burst: 18,
        lifetime: 0.5,
        spread: math.pi * 2,
        speed: 200,
        startColor: color,
        endColor: color.withValues(alpha: 0),
        drag: 4,
        removeEntityWhenComplete: true,
      ),
    ], name: 'Sparks');
```

A subclass of `ParticleEmitterComponent` can do the same for an emitter of its own: construct with `ParticleEmitterComponent.built`, make the emitter in `buildEmitter`, call `rebuildEmitter` when its settings change, and override `advance` to do something before each step.

## 3D particle effects

A 3D particle effect is a file, `*.particles.json` (`ParticleEffectFile`): one or more emitters played together, and a light it may give off. Each emitter says how many particles it lets out (a `rate` a second, `bursts`, a rate per metre moved), where they start (`shape`: point, sphere, hemisphere, cone, box, circle, edge), how they start (lifetime, speed, size, turn, colour and brightness, each a number or a `[min, max]` range), what moves them (gravity, drag, a steady force, noise), how they change over their lives (colour, size and speed curves), what they bounce off (the surface they were played on, the ground, or anything in the world), other emitters their particles fire (on birth, death or a bounce), and how they are drawn: a built-in sprite or an image of your own (with flipbook frames), facing the camera, stretched along the way they move, or flat on a surface, light added or smoke laid over, softened where they meet the scene — or as small lit meshes — with a trail behind each if wanted.

Distances are metres and times seconds, in the engine's axes: gravity pulls toward +Y, and an effect's forward (+Z) is the way a cone points.

```json
{
  "formatVersion": 1,
  "emitters": [
    {
      "name": "sparks",
      "duration": 0.05,
      "bursts": [{ "count": [14, 20] }],
      "shape": { "kind": "cone", "radius": 0, "angle": 70 },
      "lifetime": [0.25, 0.55],
      "speed": [3, 9],
      "size": [0.012, 0.02],
      "intensity": [4, 7],
      "color": "#FFFFD08A",
      "colorOverLife": [[0, "#FFFFFFFF"], [1, "#00FF5020"]],
      "gravity": 1,
      "collision": { "mode": "ground", "bounce": 0.35 },
      "render": { "sprite": "spark", "facing": "stretched" }
    }
  ]
}
```

Play one once from game code, where something happened; it ends by itself and is kept for the next play of the same file:

```dart
final particles = world.context.particles3D;
particles?.play(
  'assets/particles/hit_spark.particles.json',
  at: hit.point,
  forward: hit.normal, // the effect faces out of the surface
);
```

Read effects ahead (`particles.effects.preload([...])`) so the first play shows. Keep one going on an entity — a torch, a chimney — with a `ParticleEffect3DComponent` (saved in scenes): it follows the entity, `playing` stops and starts it, `restart()` plays it again, and `destroyWhenDone` removes the entity once an effect that doesn't loop has played out.

The built-in sprites are made by the engine, so nothing ships: `softDot`, `dot`, `ring`, `spark`, `star`, `star6`, `flame`, `flare`, `smoke` (four puffs, one at random), `dust`, `debris`, `square` and `shockwave`.

**Cost.** Particles are simulated on the CPU at the fixed step, each a run of floats in its emitter's store, and drawn between steps. Every particle on the built-in sprites is one instanced draw call, whatever the number of effects, so light added and smoke laid over share it (an emitter with an image of its own adds a call). Prefer light added (`"blend": "additive"`) for flashes and sparks: it needs no sorting, and bright particles (`intensity` above 1) glow through the bloom. Large smoke quads cost the most on a phone, in overdraw. `Particles3D.quality` (`ParticleQuality3D`: `low`, `medium` — phones by default — or `high`) scales every effect's emission, caps the particles alive at once, and skips emitters marked `minQuality` above it; an effect further than its `cullDistance` from the camera is neither run nor drawn.

### Trails, mesh particles, world collision and soft particles

Four extras, each a few keys on an emitter, each with a cost of its own:

- **Trails** (`"trail"`, `ParticleTrailSpec`): each particle leaves a strip behind it — a tracer's streak, a swipe, a rocket's smoke. Its points are where the particle was, taken every `minDistance` metres and kept `lifetime` seconds (on after the particle has gone, so a trail fades out rather than vanishing), at most `maxPoints` of them; `width` and `color` run along it from the particle (0) to its end (1), times the particle's size and colour. A built-in sprite's middle row is laid across the strip, or an image of your own (`texture`) stretched over it. `"drawParticle": false` draws the trail alone.
- **Mesh particles** (`"render": { "mesh": … }`, `ParticleMeshSpec`): particles drawn as small lit meshes — debris, shell casings — as large across as their size, tumbling by their turn and spin about an axis of their own (or the `axis` given). The engine makes `cube`, `chunk`, `shard`, `casing` and `ball`, in the spec's `color`, `metallic` and `roughness`; or name a `model` and one of its meshes, drawn in the model's material. Colour over life doesn't apply to a mesh: shrink it away with `sizeOverLife`.
- **Collision with the world** (`"collision": { "mode": "world" }`): particles bounce off anything with a 3-D physics body (on the physics `layers` given), found by rays through physics. Each ray finds the plane ahead of its particle; never more than `ParticleQuality3D.raysPerStep` are cast a step (64 at high quality, 24 at medium, 12 at low), whatever the number of effects — a ray a particle each step while there are fewer, and beyond, shared in turn, each ray looking far enough ahead to last until its particle's next. `"lifeLoss": 1` ends a particle where it hits: a tracer meeting a wall. World-space emitters only. `surface` and `ground` stay the cheap modes: one plane each, no rays.
- **Soft particles** (`"render": { "softness": 0.4 }`): a quad fades out over that many metres before what is behind it, so smoke meets the ground without a hard line. Soft at high quality only; elsewhere the edge is hard.

A tracer, as the shooter fires one along each shot (`particles.play(tracer, at: muzzle, forward: shot)`):

```json
{
  "name": "tracer",
  "duration": 0.01,
  "bursts": [{ "count": 1 }],
  "lifetime": 0.45,
  "speed": 350,
  "size": 0.02,
  "intensity": 6,
  "collision": { "mode": "world", "bounce": 0, "lifeLoss": 1 },
  "render": { "sprite": "spark", "facing": "stretched", "speedScale": 0.006 },
  "trail": { "lifetime": 0.05, "minDistance": 0.5, "sprite": "spark" }
}
```

Effects out of the camera's view are not drawn: each emitter keeps the bounds of its particles and trails as it simulates, and an effect whose bounds are out of view is left out (its light still shines). The editor's particle window shows every extra in its preview, its grid standing in for the world.

**What the extras cost.** Draw calls are what a phone runs out of first: plan for about 100 a frame, each about 40–60 µs of CPU on a Pixel 8. Measured on Windows (a profile build, the shooter scene, 1264 × 681, `integration_test/particles_cost_test.dart` in the workspace):

| | Draw calls | CPU a step (simulating) | CPU a frame (writing) |
|---|---|---|---|
| Sparks, quads only (84 alive) | +1 | 22 µs | 13 µs |
| Tracers with trails, 30 a second (5 in flight, 12 segments) | +1 for every trail on one texture | 22 µs, rays included | 12 µs |
| Wall hits with mesh chunks (50 meshes of 176 particles) | +1 a mesh (+1 a shadow cascade with `castShadows`) | — | +20 µs over the same chunks as quads |
| World collision (51 rays a step) | none | +57 µs over the ground plane: about 1 µs a ray | — |
| Soft particles | the frame's opaque draws again behind the soft particles: +35 in the shooter scene (117 without) | — | — |
| Frustum culling (10 effects out of view) | their draws saved | bounds kept as they move | 3.5 µs instead of 47 |

Soft particles cost the most: their depth pass draws the meshes behind them again, so they are left to desktops. On a phone those 35 draws would be about 1.4–2.1 ms of CPU a frame, and its medium quality leaves them hard. The rays are bounded by the budget: 6 wall hits a step (5,689 particles) still cast 64 a step.

## Deterministic effects

Effects are small animations on an entity. They count fixed steps (ticks, 60 a second) rather than seconds, so they play exactly the same on every machine and can be sent over a network. `EffectSystem` (priority 65) advances them one tick per update; it is not a default system, so add it once.

`scheduleEffect(entity: ..., effect: ...)` starts an effect on the next tick, or at `startTick`, and returns an `EffectHandle`. Pass that to `cancelEffect(entity, handle)` to stop the effect early.

| Effect | What it does |
|---|---|
| `MoveEffect(to: ...)` | Moves to `to`; with `from`, moves by `to` minus `from` from wherever the entity is |
| `ScaleEffect(to: ...)` | Scales uniformly |
| `RotateEffect(to: ...)` | Turns `angle`, in radians |
| `FadeEffect(to: ...)` | Fades the opacity of the entity's `RenderableComponent`, 0 to 1 |
| `ColorTintEffect(to: ...)` | Tints the entity's `RenderableComponent` |
| `ShakeEffect(amplitude: ...)` | Shakes and ends where it started; `frequency`, `xOnly` |
| `PathEffect(waypoints: ...)` | Moves through `Offset` waypoints; `cubicBezier: true` with exactly four |
| `SequenceEffect(children: ...)` | Plays its children one after another |
| `ParallelEffect(children: ...)` | Plays its children together |
| `DelayEffect()` | Waits |
| `RepeatEffect(child: ..., times: ...)` | Repeats a child; `times: 0` repeats for ever |

The single effects take `durationTicks` (30 by default, 60 for `PathEffect`) and `onComplete`; all but `DelayEffect` also take `loop`, and the tweening ones an `easing` (an `EasingType`, linear by default). Transform effects add their change each tick, so two `MoveEffect`s on one entity add up; a colour tint sets the colour, so the last one wins.

```dart
import 'package:flutter/material.dart';
import 'package:just_game_engine/just_game_engine.dart';

EffectSystem effectsOf(World world) {
  var effects = world.getSystem<EffectSystem>();
  if (effects == null) {
    effects = EffectSystem();
    world.addSystem(effects);
  }
  return effects;
}

/// A hit: a short shake, then a fade out.
EffectHandle hit(World world, Entity enemy) => effectsOf(world).scheduleEffect(
  entity: enemy,
  effect: SequenceEffect(
    children: [
      ShakeEffect(amplitude: 6, durationTicks: 12),
      FadeEffect(to: 0, durationTicks: 30, easing: EasingType.easeInQuad),
    ],
  ),
);

/// A collected coin pops up, grows and turns gold, all at once.
void collect(World world, Entity coin) {
  effectsOf(world).scheduleEffect(
    entity: coin,
    effect: ParallelEffect(
      children: [
        MoveEffect(
          from: Vector3.zero(),
          to: Vector3(0, -40, 0), // up 40, from wherever it is
          durationTicks: 20,
          easing: EasingType.easeOutCubic,
        ),
        ScaleEffect(to: 1.5, durationTicks: 20),
        ColorTintEffect(to: Colors.amber, durationTicks: 10),
      ],
    ),
  );
}
```

To keep effects in step across machines, schedule them at the same `startTick` (`currentTick` says where the system is). For rollback, `snapshotState()` and `restoreSnapshot(snapshot, world)` save and restore every running effect, and `snapshotToBytes()` and `restoreFromBytes(bytes, world)` do the same in a compact binary form. `EffectSerializer` turns one effect into JSON and back (`encodeEffect`, `decodeEffect`); register effect types of your own with `engine.context.effectTypes.register`.

## Post-processing

Fragment shaders can draw over the whole frame or over one entity. Declare each shader under `flutter: shaders:` in `pubspec.yaml` and load it with `ui.FragmentProgram.fromAsset`.

A `ShaderComponent(program: ...)` draws its own entity through the shader, in a layer clipped to the entity's bounds. With `isPostProcess: true` it becomes a full-screen pass instead: add a `PostProcessSystem` once (it is not a default system), and it keeps a `PostProcessPass` on `engine.rendering` for each such component. Passes run in ascending `passOrder`, the lowest applied first, closest to the raw scene, and `enabled` switches one off without removing it. You can also skip the components and call `engine.rendering.addPostProcessPass(PostProcessPass(shader: ...))` yourself, and `removePostProcessPass` later.

The scene arrives in the shader's sampler, bound for you. Your `setUniforms` callback writes the float uniforms each frame, in the order they are declared:

```text shaders/vignette.frag
#include <flutter/runtime_effect.glsl>

uniform vec2 uResolution;
uniform float uTime;
uniform sampler2D uTexture;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uResolution;
  vec4 color = texture(uTexture, uv);
  float edge = 0.75 + 0.05 * sin(uTime);
  float shade = 1.0 - smoothstep(0.35, edge, distance(uv, vec2(0.5)));
  fragColor = vec4(color.rgb * shade, color.a);
}
```

```dart
import 'dart:ui' as ui;

import 'package:just_game_engine/just_game_engine.dart';

Future<void> addVignette(Engine engine) async {
  final world = engine.world;
  if (!world.hasSystem<PostProcessSystem>()) {
    world.addSystem(
      PostProcessSystem(engine.rendering, getTime: () => engine.time.totalTime),
    );
  }
  final program = await ui.FragmentProgram.fromAsset('shaders/vignette.frag');
  world.createEntityWithComponents([
    ShaderComponent(
      program: program,
      isPostProcess: true,
      setUniforms: (shader, width, height, time) {
        shader
          ..setFloat(0, width) // uResolution.x
          ..setFloat(1, height) // uResolution.y
          ..setFloat(2, time); // uTime
      },
    ),
  ], name: 'Vignette');
}
```

> **Warning:** Shader effects need Impeller. On the web, and on platforms still drawing with Skia, the engine skips them: the content draws unshaded and one line is logged per kind of effect. This applies to `ShaderComponent`, post-process passes and an emitter's `shader` alike. `ShaderFilterSupport.isSupported` tells you in advance.
