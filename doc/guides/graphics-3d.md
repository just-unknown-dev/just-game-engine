# 3D graphics

_Graphics_ · Opt in to 3D drawing on Flutter GPU: glTF models, lights, sky, skeletal animation and eleven built-in shapes, in metres with +Y down.

3D is opt-in. Give the engine a `Graphics3D` and it saves, loads and draws 3D components with [just_graphics_engine](https://pub.dev/packages/just_graphics_engine), a renderer built on Flutter GPU: glTF models, physically based materials, lights and shadows, a sky, skeletal animation, and eleven shapes you can build levels from without a model file.

A game without a `Graphics3D` is 2D only: it makes no GPU device and loads no shaders, and a scene holding 3D components fails to load with an `UnknownComponentTypeException` that says how to turn 3D on. 3D physics is a separate switch; see [3D physics](/docs/physics-3d).

## Turning 3D on

Import `package:just_game_engine/just_game_engine_3d.dart` and list a `Graphics3D` in `EngineConfig(services: [...])`. As the engine is made it registers the 3D components. As it initializes, it makes the GPU device and the renderer, loads models through `engine.assets`, adds a `Graphics3DSceneRenderer` to the frame and an `Animation3DSystem` to the world. `engine.graphics3D` returns the one you gave, or null in a 2D game.

```dart lib/main.dart
import 'package:flutter/material.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final engine = Engine(
    config: EngineConfig(
      defaultSystems: DefaultSystems.all,
      services: [
        Graphics3D(
          onUnsupported: (reason) => debugPrint('No 3D here: $reason'),
        ),
      ],
    ),
  );
  await engine.initialize();

  // A perspective camera, in metres: 3 m up (+Y is down), 8 m back,
  // tilted down a little.
  engine.camera.mainCamera
    ..lens = const CameraLens.perspective(near: 0.1, far: 500)
    ..position = const Offset(0, -3)
    ..z = -8
    ..pitch = -0.36;

  final world = engine.world;
  world.createEntityWithComponents([
    TransformComponent(),
    Plane3DComponent(width: 20, depth: 20, color: const Color(0xFF7A8B6F)),
  ], name: 'Ground');
  world.createEntityWithComponents([
    TransformComponent(position: Vector3(-1.5, -0.5, 0)),
    Cube3DComponent(color: Colors.orange, roughness: 0.6),
  ], name: 'Crate');
  world.createEntityWithComponents([
    TransformComponent(position: Vector3(1.5, -0.5, 0)),
    Sphere3DComponent(color: const Color(0xFFFFD54F), metallic: 1, roughness: 0.25),
  ], name: 'GoldBall');

  // The sun shines along its entity's +Z axis, here turned to point down.
  world.createEntityWithComponents([
    TransformComponent(euler: Vector3(-0.9, 0.4, 0)),
    Light3DComponent(kind: Light3DKind.directional, intensity: 3),
  ], name: 'Sun');
  world.createEntityWithComponents([
    TransformComponent(),
    EnvironmentComponent(fog: true, fogStart: 15),
  ], name: 'Sky');

  engine.start();
  runApp(
    MaterialApp(
      home: Scaffold(body: GameWidget(engine: engine)),
    ),
  );
}
```

Units are metres. The axes are the engine's own: +X right, +Y down (so up is -Y) and +Z into the screen. glTF models, which are Y-up, are turned into these axes as they load.

The 3D view is drawn as an image beneath the 2D world, so sprites, shapes, particles and Flutter UI draw on top of it, and post-processing and camera effects still apply.

## Switching on Flutter GPU

The web needs no switch: there the engine draws with WebGL 2. Everywhere else it draws with Flutter GPU, which needs Impeller and a switch in each platform's runner. The engine is made for Flutter 3.47 (3.47.1 or newer; see "Flutter versions" in [Installation](/docs/installation)): 3.47.1 is the first stable release where Flutter GPU can be switched on in Windows and Linux release builds. From the Getting started of `just_graphics_engine`:

| Platform | Where | What to set |
|---|---|---|
| Windows | `windows/runner/main.cpp`, after the `DartProject` is made | `project.set_enable_flutter_gpu(true);` |
| Linux | `linux/runner/my_application.cc` | `fl_dart_project_set_enable_flutter_gpu(project, TRUE);` |
| Android | `android/app/src/main/AndroidManifest.xml`, inside the application element | `meta-data` entries `io.flutter.embedding.android.EnableImpeller` and `io.flutter.embedding.android.EnableFlutterGPU` set to `true`, and `io.flutter.embedding.android.ImpellerBackend` set to `vulkan` |
| iOS, macOS | `Info.plist` | `FLTEnableFlutterGPU` set to `true`, and `FLTEnableImpeller` on macOS |

On Windows, `flutter run --enable-flutter-gpu` also works, but only in debug builds. Android devices without Vulkan fall back to OpenGL ES, and 3D is drawn with that: the same picture, without shadows, soft particles and projected decals on a device that can't draw into float textures. OpenGL ES has been checked on an emulator, not yet on a phone.

## The camera

A 3D scene is seen through the same main camera as a 2D one, given a perspective lens. `CameraLens.perspective` takes a `fieldOfView` (60 degrees by default, in radians), `near` and `far`. Besides its `position` (x and y), the camera has a depth `z`, a `pitch` (below 0 looks down) and a `yaw`. For a camera that follows a player, use a perspective virtual camera with an orbit, first-person or look-at rig; see [Cameras](/docs/cameras).

## Models and animation

- `ModelComponent(model: ...)` draws a glTF 2.0 model (`.glb`, or `.gltf` with its files beside it) at its entity's transform. `castShadows` and `visible` switch it, and `bounds` fills in once it has loaded. List the files under `flutter: assets:`.
- `AnimationPlayerComponent` plays the model's clips: `clip`, `speed` (negative plays backwards), `loop`, `playing` and `crossfade` (0.2 s by default). `play('Walk')` fades to another clip; set `playingSpeed` and `playingLoop` for the new clip after calling it, since the old one fades out as it was. `speed` and `loop` are what was authored and saved; runtime code leaves them alone. `playBlend(clips, weights)` plays several clips in step, and `setBlendWeights` moves the weights. To list a model file's clips without loading it (in a tool, say), `modelClipNamesOf(bytes)` reads only its JSON and names them as the player does.
- An `AnimatorComponent` on the same entity drives the player from an animator graph: a transition's `duration` crossfades, and blend trees really blend (see [Sprites & animation](/docs/sprites)). A timeline's `skeletalClip` track plays clips too.
- `Socket3DComponent(node: ...)` on a child entity pins it to a joint of its parent's model, keeping its own scale: a sword in a hand, a hat on a head.

```dart
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_game_engine/just_game_engine.dart';

Entity addKnight(World world) {
  final knight = world.createEntityWithComponents([
    TransformComponent(),
    ModelComponent(model: 'assets/models/knight.glb'),
    AnimationPlayerComponent(clip: 'Idle'),
    TagComponent('player'),
  ], name: 'Knight');

  // A sword in the right hand: a child pinned to the hand joint.
  world.createEntityWithComponents([
    TransformComponent(),
    ParentComponent(parentId: knight.id),
    Socket3DComponent(node: 'hand_r'),
    ModelComponent(model: 'assets/models/sword.glb'),
  ], name: 'Sword');
  return knight;
}

void walk(Entity knight) {
  final player = knight.getComponent<AnimationPlayerComponent>()!;
  player.play('Walk', fade: 0.3);
  player.playingSpeed = 1.2; // after play(): it applies to the new clip
}
```

Clips from other models (retargeted as they load), layers through bone masks, IK, spring bones, face shapes, sockets and ragdolls are on [3D skeletons](/docs/skeletons-3d).

## Lights and sky

`Light3DComponent` lights the scene from its entity:

- `Light3DKind.directional`: a sun, shining along the entity's +Z axis; turn the entity to aim it. The first one is the sun the renderer uses, and it casts shadows without being asked.
- `Light3DKind.point`, the default: shines every way from the entity, out to `range` metres (0 for no limit).
- `Light3DKind.spot`: a cone along +Z, at full brightness inside `innerConeAngle` and dark outside `outerConeAngle` (radians).

`color` is sRGB, as picked, and `intensity` (10 by default) is lux-like for a directional light and candela-like for the others. A scene with no lights at all gets a default sun, so a model you drop in is never black.

**Many lights.** Up to 256 point and spot lights in view light a frame, 64 on a phone, the brightest at the camera first. A light costs what it reaches of the picture, so give each a `range`: a street of a hundred lamps then costs about what eight do. Without a range a light reaches everything, and only the eight brightest of those are used. `renderer.lights` holds the limits.

**Shadows.** `castShadows: true` on a point or spot light makes what stands in its way cast shadows. A spot light needs one shadow map and a point light six, and there is room for 16 spot lights or 8 point lights at once (4 spot lights or 2 point lights on a phone), the brightest at the camera first: use spots for street lamps. A map is drawn again only when something in the light's reach moves. The sun's shadows reach 40 m; for an open world, send them further:

```dart
final renderer = engine.graphics3D!.renderer;
renderer.shadows
  ..cascades = 4 // 2 by default
  ..distance = 240
  ..filter = ShadowFilter.contact; // sharp at the caster, softer further off
renderer.lightShadows.maxLights = 8;
```

`ShadowFilter.quick` is the default and what a phone should keep; `soft` smooths edges a little more, and `contact` is for desktops.

`EnvironmentComponent` sets the sky and ambient light; the first enabled one in the scene is used. It draws a gradient sky (`zenith`, `horizon`, `ground`) or, with `sky: false`, a flat `background`, and a `skybox` (an equirectangular `.hdr`) replaces the gradient and lights the scene. `ambientSky` and `ambientGround` set the ambient light, `reflections` and `reflectionStrength` the reflections, `exposure` the brightness, and `fog`, `fogColor`, `fogDensity` and `fogStart` the distance fog.

## The world outdoors

Two components on any entity give a level a day and weather:

```dart
world.createEntityWithComponents([
  TransformComponent(),
  EnvironmentComponent(),
  TimeOfDayComponent(hour: 9, dayMinutes: 24), // a day in 24 minutes; 0 stands still
  WeatherComponent(kind: WeatherKind.cloudy, automatic: true),
]);
```

**Time of day.** `TimeOfDayComponent` puts the sun, the moon and the stars where they are at that `hour`, `latitude` and `day` of the year, and draws the sky as air makes it of their light. It is the level's sun: the scene's directional light is left out while there is one. `north` turns the whole sky, `moonPhase` is 0.5 for a full moon, and `nightBrightness` makes a night without lamps playable. Street lights come on by themselves with `Light3DComponent(byNight: true)`, and windows with `glowsAtNight` in their material file. For the same sky without a clock, set `EnvironmentComponent(atmosphere: true)`: the scene's directional light is then its sun.

**Weather.** Set `weather.kind` and it turns into that over `change` seconds: clouds gather, then rain falls, then the ground gets wet, and it dries slowly after. Rain and snow stay out from under roofs, and so does the wet. `automatic` picks a likely next one about every `changeEvery` minutes. Read what it is now from the context, for a game's own rules:

```dart
final outdoors = world.context.outdoors3D!;
final grip = 1 - 0.3 * outdoors.wetness;
if (outdoors.weather.rain > 0.3) npc.lookForShelter();
world.events.on<LightningEvent>((strike) => shake(strike.distance));
```

A `WeatherSoundComponent` beside an `AudioSourceComponent` sets how loud it is by the rain, the wind, day or night, so a loop of rain or crickets needs no code. `thunderSound` plays after each flash, as late as it is far.

**Water.** `Water3DComponent` is a sea, a lake or a pool, level with its entity; a `width` or `depth` of 0 goes to the horizon. Wind raises its waves unless `windWaves` is off. A boat asks how high it is, the same as it is drawn:

```dart
final y = outdoors.waterHeightAt(world, boat.x, boat.z, normal: up); // null: no water there
```

**Wind and grass.** `Sway3DComponent(amount: 0.05)` has a tree lean with the wind, its foot still; try 0.3 for a bush. `Grass3DComponent` grows grass over a rectangle, only as far as `reach` round the camera. On hills set its `ground`, which says how high the ground is and where no grass grows; the World Builder's terrain does that for grass on its own entity:

```dart
field.ground = (x, z) => isRoad(x, z) ? null : terrainHeight(x, z);
```

Wind, clouds, fog and wetness without a weather are on `EnvironmentComponent` (`wind`, `clouds`, `fogHeight`, `wetness` and the others).

**What it costs.** On a desktop's GPU a sky with clouds and their shadows is a few tenths of a millisecond at 1080p, grass depends on `density` and `reach`, and water on how much of the picture it fills. A phone gets coarser clouds, fewer drops and half the grass; `sceneRenderer.grassQuality` sets the last. Without an HDR target (some phones) the sky is a gradient in the same colours. Water reflects the sky and the sun but not what stands round it, and you cannot fly up through the clouds.

## How the picture is finished

These are off until you switch them on, and need a desktop's GPU. The first two are the renderer's:

```dart
final graphics = engine.graphics3D!;
graphics.renderer.contactShade.enabled = true; // soft shade in corners and under things
graphics.renderer.temporal.enabled = true;     // smooth edges that don't shimmer
graphics.sceneRenderer.renderScale = 0.7;      // the scene drawn smaller, the picture full size
```

Without temporal anti-aliasing a `renderScale` below 1 makes the whole picture softer; with it the detail is gathered over a few frames, and `dynamicResolution` works the same way. After you move the camera somewhere else at once (a cut nearer than 20 m), set `graphics.sceneRenderer.view.cut = true`.

A `PostProcessVolumeComponent` changes exposure, colours, focus and lens. It goes for every camera, or with `everywhere: false` for one inside its box, coming in over `blend` metres outside it. It changes only the parts you switch on, and later priorities go over earlier ones:

```dart
world.createEntityWithComponents([
  TransformComponent(position: Vector3(40, -2, 10)),
  PostProcessVolumeComponent(
    everywhere: false,
    size: Vector3(12, 4, 20),
    blend: 3,
    setsExposure: true,
    autoExposure: true, // the eye gets used to the dark
    setsColors: true,
    temperature: -0.4,
    saturation: 0.7,
  ),
]);
```

- **Exposure:** `exposure` in stops, and `autoExposure` between `autoMin` and `autoMax`.
- **Colours:** `temperature`, `tint`, `saturation`, `contrast`, a `filter`, `shadows`, `midtones` and `highlights` (grey leaves them), and `lookup`, a lookup table as an image 256 × 16 or 1024 × 32.
- **Focus:** what is further than `focusRange` from `focusDistance` blurs. First-person hands stay sharp.
- **Lens:** `vignette`, `grain`, `motionBlur`, and `bloom` where the renderer draws it.

The editor shows focus and motion blur in the game's view, not while you work on the scene. `renderer.post` holds what goes where no volume reaches.

## Shapes

Eleven shapes build their own meshes from their sizes, in metres, centred on their entity:

| Shape | Sizes, with defaults |
|---|---|
| `Cube3DComponent` | `width`, `height`, `depth` (1 each) |
| `Plane3DComponent` | `width`, `depth` (10 each); flat, seen from both sides |
| `Sphere3DComponent` | `radius` (0.5), `segments`, `rings` |
| `Cylinder3DComponent` | `radius` (0.5), `height` (1), `segments` |
| `Capsule3DComponent` | `radius` (0.5), `height` (2, ends included) |
| `Cone3DComponent` | `radius` (0.5), `height` (1), tip up |
| `Torus3DComponent` | `radius` (0.5, to the middle of the tube), `tubeRadius` (0.2) |
| `Ramp3DComponent` | `width` (1), `height` (1, at its back), `depth` (2), rising towards +Z |
| `Stairs3DComponent` | `width` (1), `height` (1), `depth` (2), `steps` (5) |
| `Arch3DComponent` | `radius` (1.5, outside), `thickness` (0.3), `depth` (0.5), `angle` (half a turn) |
| `Polygon3DComponent` | `points`, an (x, z) outline (a hexagon by default), and `height` (1) |

Every shape also carries its material: `color`, `metallic` (0 to 1), `roughness` (0 a mirror, 1 chalk), `emission` and `emissionStrength` for a glow, `opacity` (below 1 draws blended), `unlit`, and a `texture` repeated `tiling` times per face, or per metre with `tileInMetres`. `castShadows` and `visible` switch it, and round shapes take `smooth: false` for a faceted look.

An entity has at most one shape: find it with `entity.getComponent<Primitive3DComponent>()`. Shapes share meshes and materials, so a hundred crates are one draw: boxes, planes, spheres, cylinders and cones whatever their sizes and colours, the other shapes when their sizes are equal. What does make another draw is another texture, `metallic`, `roughness` or glow, or an `opacity` below 1. In [3D physics](/docs/physics-3d), `Collider3DComponent(shape: Collider3DShape.matchShape)` gives a body the same shape.

## Decals

A decal is a mark laid on whatever surfaces it lands on — a bullet hole, a scorch, a crack, a road arrow — saved in its own file, `*.decal.json` (`DecalFile`): a built-in decal (`sprite`) or an image of your own (`texture`, with a `normalTexture`), its size, aspect and depth (how far through it reaches), a turn chosen at random within `rotation`, a tint and opacity, its own roughness or metal, how long it stays and fades, the angle past which it fades off a surface, whether it is laid on moving things, and whether it is projected rather than cut (`projected`, below).

```json
{
  "formatVersion": 1,
  "sprite": "bulletHole",
  "size": [0.07, 0.1],
  "depth": 0.08,
  "fadeOut": 0.6
}
```

Lay one from game code where something happened; it is cut onto what it lies on when the next frame is drawn:

```dart
world.context.decals3D?.place(
  'assets/decals/bullet_hole.decal.json',
  at: hit.point,
  normal: hit.normal, // the surface's, facing out
);
```

Keep one in a scene with a `Decal3DComponent` (saved): it lays its decal on what lies ahead of its entity, along its +Z, within `reach` metres, and lays it again when the entity moves. A scene's decal is there at once — it does not fade in, as the scene loads or as it is laid again. In the editor, a decal opens in its own window (a preview laying it on test surfaces), and the 3-D designer's Stamp decal (K) makes such an entity with a click on a surface, facing into it.

The built-in decals are made by the engine, colour, relief (a normal map) and roughness together: `bulletHole` (two variants), `bulletHoleMetal`, `dent`, `crack` (two), `scorch`, `splat` (tint it), `grime` (two), `puddle`, `scratches`, `footprint`, `leak`, `arrow` and `stripe`.

**How they are made.** A decal is cut from the triangles of every drawn surface its box meets — once, on the CPU — and drawn by the lit shader, so it is lit, shadowed and fogged as the surface is. It fades on a surface met at an angle (`angleFade`), and toward the near and far ends of its depth, so a surface leaving its box (round a corner, over a bump) is not cut off with a hard line. Set a `roughness` or `metallic` of its own on a built-in decal and its own map is not used: the other is then plain (not metal, fully rough) unless set too; an image of your own is plain the same way. Decals on what stays put are merged, a draw call for every 48 of a material; those on a moving body — dynamic or kinematic, as 3-D physics tells, or an animated model — ride along with it, a draw call for each thing that has some. A mesh is built again only when a decal is laid or goes, or a fade moves a step. `Decals3D.quality` (`DecalQuality3D`: 64, 200 or 600 decals laid by game code; phones take the middle one) caps them: past it, the oldest fade out. A scene's decals are always kept.

**On characters.** A decal that lands on a skinned model — a character, an animated creature — is cut where its pose has it at that moment, kept in the model's bind pose with the joints and weights of the triangles it was cut from, and skinned with it: it bends, stretches and runs with the character, drawn with the character's own joint palette (no extra upload), a draw call per character that has some. A decal file with `onMoving: false` leaves characters alone.

**Projected decals.** Set `projected: true` in a decal file and, where `DecalQuality3D.projected` allows (`high`: desktops; phones and the web cut as usual), the decal is not cut at all: each frame it is drawn onto whatever lies in its box, found from the scene's depth. Nothing is cut, so it is as cheap to place on terrain, grass or tiles drawn as instance batches (which cut decals cannot lie on), or on a mesh of a million triangles, as on a wall, and all of a frame's projected decals are one draw call. What it costs: the scene's depth drawn again in frames that have one in view (a pass of about as many draw calls as the opaque meshes behind them — Flutter GPU cannot read the depth buffer itself; soft particles share the pass); it only darkens (its colour multiplied in — no relief, roughness or metal, so a bullet hole's crater reads flatter than a cut one's); it lies on anything passing through its box (keep `depth` small); and it needs a built-in `sprite`. A projected decal over something moving or skinned is cut instead, so it rides along; one over nothing drawn yet is kept (it lies on whatever is drawn there later). `Decal3D.isProjected` says which way one went, `Decals3D.projectedDecals` how many are; `Renderer3D.projectedDecals` turns them off in a view.

## Performance and stats

- Give what never moves a `Static3DComponent`: buildings, trees, roads, the ground. The scene and the physics then look at it when it comes and not again, so thousands cost a frame next to nothing. If you change one all the same (its place, its size, its colour), call `touch()` on the component, or it is drawn as it was. Adding or removing components, switching it on or off and destroying it need no call, and the editor shows every change as you make it.

  ```dart
  final house = world.createEntityWithComponents([
    TransformComponent(position: Vector3(20, -3, 5)),
    Cube3DComponent(width: 8, height: 6, depth: 10),
    Static3DComponent(),
  ]);
  // Later, a change:
  house.getComponent<TransformComponent>()!.position.x += 2;
  house.getComponent<Static3DComponent>()!.touch();
  ```

- `Graphics3D(renderScale: 0.75)` renders fewer pixels, and `engine.graphics3D!.sceneRenderer.renderScale` changes it later. The scene renderer's `dynamicResolution` lowers the resolution while frames run slow: set `enabled` and `targetFps`, with `minScale` and `maxScale` as limits.
- Ship models and textures cooked: `just game build <platform> --cook` ([The just CLI](/docs/cli)). On a phone textures then take a quarter to an eighth of the memory. A picture's largest side and packing are set in the editor: **Import settings…** in its menu. `engine.memory` ([Assets & storage](/docs/assets)) says what they hold and keeps them under a limit.
- `engine.graphics3D!.renderer.stats` says what the last frame did: `drawCalls`, `shadowDrawCalls`, `instances`, `skinnedInstances`, `shadowCasters`, `triangles`, `culled`, `lights`, `shadowedLights` and `joints`.
- Physics bodies and characters are drawn between their last two poses, so they move smoothly at any frame rate.

## Where 3D can't draw

In a browser without WebGL 2, on an Android device with neither Vulkan nor OpenGL ES 3, with Impeller turned off, or in a plain `flutter test`, the game still runs: scenes and models load (models for their bounds), and the 3D view shows a short note instead of the picture. `engine.graphics3D!.unsupportedReason` says why and `isSupported` is false, and `Graphics3D(onUnsupported: ...)` is told once as the engine initializes. See [Platforms](/docs/platforms) for what else differs on each platform.
