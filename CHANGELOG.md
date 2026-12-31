# Changelog

All notable changes to the Just Game Engine will be documented in this file.

## [2.3.1] - 2027-01-01

### Fixed

- 2-D materials on the web draw right again when a frame has more than one of them. Since 2.1.1 every draw went through one shader, and a browser reads a shader's values only when the finished frame is drawn, so every sprite, shape and tile with a material came out with the last one's size, sheet and effects. On the web each draw has a shader of its own again; elsewhere nothing changes.
- A vehicle's anti-roll bars cannot lift it any more. A bar pushed as hard as the lean asked, so a stiff one threw a vehicle off its wheels at a kerb and rolled it over; now it moves no more load than the axle's lighter wheel carries. Bends are as they were, and kerbs tip a vehicle less. The fix is in just_jolt 0.5.1, which just_physics_engine 2.3.1 brings.
- `WheeledVehicle3DComponent.antiRollStiffness` is described as what it is, in the code, the editor and the guide. It was called a force (N/m), so a bus was given a car's number times its weight; it is how fast the bar rights a lean, the same for any weight.

### Changed

- Requires just_physics_engine ^2.3.1.

## [2.3.0] - 2026-12-31

### Fixed

- `FootPlacement3DComponent` keeps feet out of the ground while one clip blends into another (a crouch into standing, a landing), toes too. It eased them out over `smoothing`, so for a moment they were several centimetres under. A foot that reaches into a wall is no longer put up on it, half a metre high.
- A limp character's feet lie on the ground: `Ragdoll3DComponent`'s ragdoll has feet, two more parts from the ankles past the toes (or as far ahead as a person's, for a model without toe bones). Its legs ended at the ankles, so the toes went up to 15 cm into the floor. A push can name `leftFoot` or `rightFoot`.
- A limp character's knees and elbows bend one way only, from straight to about 140 degrees. They swung as far either way from the pose it went limp in, so a hard blast or a kick could fold a leg forward at the knee. `RagdollPart3D` has a `middlePosition` and `middleRotation`: where a part is with every joint in the middle of its limits, for one that does not start there.
- A limp character's hips and ankles are limited from how it stands, not from the pose it went limp in: a fall that started with a knee up held the leg up and pressed the foot into the floor. While a ragdoll moves, the 3-D physics takes three passes a step (`Physics3DSystem.ragdollSteps`): a body that fell on its own foot pressed it up to 8 cm into the floor. Getting up, its hands and feet stay above the lower of the two poses it is between, so none swings through the floor on the way.
- A third-person camera with a `CameraCollision3DComponent` no longer jumps when something passes between it and the player. A car, a person or a lamp post leaves it where it is unless it stays there for `patience` seconds (0.35); then the camera eases in over `easeIn` (0.5). A wall still brings it in at once, its corner over a moment, and it starts back out gently instead of at full speed. Before, a passing car threw it from 6.5 m to 1.9 m from the player in one frame.
- A checkpoint in a 3-D scene is reached by distance in depth as well.
- Far surfaces close to each other in a 3-D scene no longer flicker.
- The floating origin no longer moves a 2-D scene in a game with 3-D graphics started: the engine's `FloatingOriginSystem` followed the camera whenever 3-D graphics ran, so a 2-D level loaded alongside them shifted by thousands of pixels once its camera passed x 2000, while its level bounds and parallax stayed where they were. It now follows the camera only outside a scene whose file says `"mode": "2d"`.
- `shaders/material_2d_normals.frag` no longer returns early from `main()`, which Flutter 3.50 warns can fail to compile on Windows.

- A static batch made again after the floating origin moved is drawn where its shapes are.
- HLOD stand-ins no longer wanted are not drawn over the things they stood for.

### Added

- Multiplayer: players on several devices in one game, one of them the host.
  - `NetSession`: who is there, reliable messages between them, their pings, and the host's time.
  - `NetSystem`: what the host spawns, moves, changes and destroys is the same in every player's world. Each player's own character moves at once and is put right, unseen, where the host says otherwise; the others' things are shown a moment late, so they move evenly. Only what changed is sent, and a player can't move faster than the host's clock allows.
  - `NetLan` for devices on the same Wi-Fi, found by themselves; `NetRelay` for players anywhere, with a code of five letters, through the small relay in the package's `relay/` folder. A browser can join both. `NetTransport` is there for a way of your own.
  - `NetMemory` and `NetTrouble` try a game in a test or on one computer, over a line as slow and lossy as you like.
  - The new guide is Multiplayer. `JustCloudMatch` in just_game_services finds players for each other.
- What a level makes as it plays is read while it loads. A component says what it will need with `context.sceneNeeds.register`, and `SceneLoader.loadAsset` waits for those prefabs, models and material files before the level's entities are there: just_traffic_kit's cars and just_crowd_kit's people are there from the first step. `loadAsset(needs: false)` doesn't wait; `context.sceneNeeds.loadFor(world)` does it for a level made in code. `Engine.releaseUnused` keeps them with the level.
- `Material3DLibrary.load`: a material file with its parents, layers and maps, read before it is drawn. `Physics3DQueries.sphereCastAll`: everything a swept sphere hits.
- `engine.profiler` (`FrameProfiler`): what each frame's time goes on, piece within piece — steps, systems, drawing, and what a game marks with `span` and `count` — with Flutter's UI and raster thread times beside it. `ProfileCapture` saves a recording and compares two; `Graphics3D.measureGpuCost` says what each part of a 3-D picture costs the GPU; `MemoryReport` lists what is in memory. A debug or profile build answers the editor's Profiler over the VM service.
- Saved games: `engine.saves` keeps the level's state, the game's values and what your systems add, in slots with a title and a picture. Give what the player changes a `SaveIdComponent`; the rest comes back from the level's file, streamed levels included. Autosaves by the clock and at checkpoints, levels that stay as they were left (`goTo`), and steps from an older version of your game to a newer (`gameVersion`, `migrations`). `SavePart` and `SavesState` add your own, `SaveStore` keeps games elsewhere. The new guide is Saved games.
- AI characters: `BehaviorTreeComponent` runs a behaviour tree, from a `.bt.json` file or made in code, over a blackboard that a saved game keeps. `SensesComponent` sees (a cone, not through walls, and all round up close), hears (`AiNoiseEvent`) and remembers; `SquadComponent` shares what is noticed and takes turns (`BtToken`); `BtUtility` picks what is worth most. Your own nodes go in `context.ai.nodes`, your own way of moving in `context.ai.movers`. Far from the camera characters think less often: 200 of them cost about half a millisecond a step. The new guide is AI characters.
- Missions: `.mission.json` files say what the player has to do, played by `MissionSystem` (`world.missions`, a default system). Objectives in order, in any order or one of several; time limits, fail conditions, optional ones; rewards and other effects; `MissionTriggerComponent` begins one where the player walks in. `retry` goes back to the last checkpoint, the level with it, and a saved game keeps how far each is. `MissionTracker` (`widgets.dart`) shows what to do. Your own kinds go in `context.missions`. The new guide is Missions.
- Maps: `WorldMapComponent` names the level's map, baked in the editor, and `MiniMap` and `WorldMapView` (`widgets.dart`) show it, the 3-D scene drawing nothing for it. Markers (`world.markers`, `MapMarkerComponent`) are on the maps and, with a `MarkerLayer`, over the game. `world.guide` leads to the player's waypoint or a mission's, along the roads when something that knows them is its `MapRouter`, such as just_traffic_kit. The new guide is Maps & the way there.
- `SaveGames.mark`: the level and the game's values as they are now, to go back to on the spot (`SavedMoment.restore`).
- A character with an animator can play a part in a cutscene: while a `SkeletalClipTrack`'s block plays on it, its `AnimatorComponent` waits (`hold`, `letGo`, `isHeld`) and then goes on where it was.
- `context.physics3DAccess` (`Physics3DAccess`): looking and walking through 3-D physics for code that does not import it.
- `engine.context.variables` (`GameVariables`): values for the whole game, watched for changes and saved with it. Dialogues can share them.
- `RigidBody2DComponent` and `RigidBody3DComponent` keep their speed in a saved game.
- `Static3DComponent`: says its entity stays where it is and as it is (a building, a tree, a stretch of road). The 3-D scene then looks at it when it comes and not again, so ten thousand of them cost a frame next to nothing; changed all the same, it is drawn as it was until `touch()`. Adding, removing or replacing components, switching it on or off and destroying it need no call. Under 3D in the editor, which goes on showing every change as it is made.
- The world outdoors:
  - `TimeOfDayComponent`: the sun, the moon, the stars and their light by the hour, with a real sky, for any latitude and day of the year; `dayMinutes` has the day go by.
  - `WeatherComponent`: clear, cloudy, overcast, fog, rain, storm or snow, one turning into another over `change` seconds, or by itself. It drives clouds, fog, wind, rain, wet ground, puddles and lightning (`LightningEvent`, `thunderSound`). `WeatherSoundComponent` sets how loud an entity's sound is by the rain, the wind, day or night.
  - `Water3DComponent`: a sea, a lake or a pool; `context.outdoors3D!.waterHeightAt` says how high its waves are at a place.
  - `Grass3DComponent`: grass grown round the camera. `Sway3DComponent`: a model, a shape or what a kit draws leans in the wind.
  - `EnvironmentComponent.atmosphere`, `haze`, `clouds`, `wisps`, `cloudHeight`, `cloudShadows`, `fogHeight`, `fogBase`, `fogSun`, `wind`, `windDirection`, `wetness` and `puddles`, for a scene without a clock or weather.
  - `Light3DComponent.byNight`: a street light; `glowsAtNight` in a material file: a lit window.
  - `Graphics3D.outdoors` and `context.outdoors3D` (`Outdoors3D`): the weather as it is now. `RenderProviderOutput.addBatch(sway:)`. `Outdoors3D.showAtRest` shows it in a level that isn't running, as the editor does; `SunPath.daylight` says when the sun rises and sets.
- `engine.memory` (and `context.memory`, `MemoryBudget`): what the game's textures, models, sounds, particles, decals and files hold, in one place. Give it `maxBytes` and what is not in use goes, the least missed first; a system that is short of memory asks for the same (`relieve`). A game adds its own with `MemoryPool`.
- `just_game_engine_3d.dart` exports `TextureImportSettings`: how a material's picture ships.
- Models, material maps and `Graphics3D` read what `just game cook` packs: a texture in the GPU's own format takes a quarter to an eighth of the memory and loads faster.
- `PostProcessVolumeComponent`: exposure (which can adapt), colours, focus and lens of a 3-D picture, everywhere or for a camera inside a box, blended by distance, weight and priority.
- Soft shade where surfaces meet and temporal anti-aliasing, with `renderer.contactShade` and `renderer.temporal`. With the second on, `renderScale` and `dynamicResolution` draw the scene smaller and still give a full-size picture. Both are off by default.
- Many lights: up to 256 point and spot lights in view light a 3-D scene (64 on a phone), where the 8 brightest did. Give each `Light3DComponent` a `range`; only the 8 brightest without one are used.
- `Light3DComponent.castShadows`: a point or spot light whose light things stand in the way of. The brightest at the camera have shadows, up to 16 spot lights or 8 point lights at once.
- The sun's shadows reach 200 m and more: `renderer.shadows` takes up to four cascades, and a `ShadowFilter` for softer edges. `just_game_engine_3d.dart` exports `ShadowFilter`, `LightSettings3D` and `LightShadowSettings`.
- 3-D graphics on the web, drawn with WebGL 2: until now `Graphics3D` showed a note there. Nothing to turn on. Verified in Chrome on Windows.
- 3-D physics on the web: `Physics3D` runs Jolt there as WebAssembly, with every component, event and query it has natively. The browser downloads it (406 KB gzipped) while the engine initializes, and only for a game with a `Physics3D`. Until now `initialize()` failed there. `Physics3D.isSupported` is now true on the web, so a game that left 3-D physics out by asking it gets it. Verified in Chrome on Windows.
- 3-D on Android devices without Vulkan, drawn with OpenGL ES 3: until now `Graphics3D` turned 3-D off there. Verified on an emulator, not yet on a phone. Devices with only OpenGL ES 2, and MediaTek MT6762 and MT6765 devices on Android 10 or older, still run without the 3-D view.
- `World.sceneMode`: how the scene in a world was authored, from the `mode` of the first scene file loaded into it since it was last cleared (`SceneLoader.load`); null for a world built in code or a file with no mode.
- `TilesetData.smooth`: a tileset whose tiles are sampled smoothly when drawn bigger or smaller than they are, for painted (HD) tiles; saved as `"smooth": true`. Off (the default), tiles are drawn pixel by pixel as before, which keeps pixel art crisp.

### Performance

- A 3-D model takes half the memory for its shape, and is made ready for the GPU off the main thread.
- 3-D boxes, planes, spheres, cylinders and cones of every size draw one mesh each, and those that differ only in colour one material: a street of buildings of every size and colour is one draw, not one each. A box or a plane textured by the metre too. `Graphics3DShapes` has `sharedMeshFor`, `tintedFor`, `layoutOf` and `dataFor` beside `meshFor` and `materialFor`, which are as they were. An instance's `primitive` is then a unit mesh, its size in its `world`, and its colour its `tint`.
- 3-D physics: a static or sleeping body whose entity has a `Static3DComponent` costs a step nothing, and a body that comes or goes no longer has every other one looked over.
- A change to a 3-D world (something spawned, picked up or destroyed) looks over only the archetypes that changed, not every model and shape.
- Static batching: a shape that leaves a batch only has its triangles taken out of it, one that joins waits for others before the batch is made again, and a frame merges only so much. Entities with a `Static3DComponent` join at once.
- HLOD works out what a thing is to it once, not again each time the level's structure changes.
- Streaming's `loadAround(fast: true)` (a loading screen) reads 24 files at a time, not `maxLoading`: a big level stands in a fraction of the time.
- `Decals3D` goes through the scene only while some decal rides on something that moves.

## [2.2.0] - 2026-12-11

The 2-D look on every renderer, text and particles a scene saves, and crisp pixel art. Requires just_game_engine_formats ^0.4.1, whose screen effects the new glow draws.

### Added

- Screen materials glow: three new effects of the `screen` kind (just_game_engine_formats), drawn by `ScreenMaterialPass` and `shaders/material_2d_screen.frag` — **bloom** (`bloom.amount`, `threshold`, `radius`: what is brighter than the threshold, by its brightest channel so saturated colours glow too, spills over what is around it), **chromatic aberration** (`aberration.amount`: red and blue drawn apart towards the edges) and **film grain** (`grain.amount`, `size`: noise fresh 24 times a second). A screen material is the 2-D look that is drawn on the web too, where post-process passes are skipped.
- `Particles2DComponent`: 2-D particles a scene saves and the editor places (`Particles2DDefinitions`, under Effects): an emitter made from settings — rate, burst, duration, prewarm, most alive; lifetime, shape (`Particle2DShape`: circle, square, triangle, star, streak), sizes and colours; direction and spread (radians, shown in degrees), speed, spin, gravity, drag; the area particles are born in; follow the entity, remove it when done — and made again when one changes (but `rate`, taken live). `play()` sets it off again, `emit(count)` sends particles at once. It is filed as a `ParticleEmitterComponent`, so `ParticleSystem` runs it and `RenderSystem` draws it.
- `ParticleEmitterComponent.built`, `buildEmitter`, `rebuildEmitter` and `advance`: a subclass can make (and remake) its own emitter. `ParticleEmitterComponent` is filed under its own type whatever the subclass (`componentType`), so a subclass is run and drawn; `syncPositionFromTransform` and `removeEntityWhenComplete` can be changed after it is made. `ParticleSystem` advances emitters through `advance`.
- `OutputCamera.pixelArtUnit`: pixel art kept crisp. Above 0 (world units an art pixel is), the camera draws with its zoom brought down to whole device pixels an art pixel, from a position on whole device pixels (`drawnZoom`, `drawnPosition`; `devicePixelRatio`, set by the rendering engine each frame); its own `zoom` and `position` are kept, so easing by a fraction of a pixel still arrives. Conversions, bounds and matrices use what is drawn. A 2-D camera with no roll only. `VirtualCameraComponent.pixelArtUnit` sets it while the shot is live.
- `Text2DComponent`: text in a 2-D world, saved with its scene (`Text2DDefinitions`): `text`, `size` (world units), `color`, `weight` (100–900), `font` (a family the game declares; empty for the default), `align` (`Text2DAlign`) inside a wrap `width`, and an outline (`outlineColor`, `outlineWidth`). Drawn centred on its entity, turned, scaled, faded and sorted like a shape; an editor's box scales its letters.

## [2.1.1] - 2026-12-11

### Fixed

- `GameWidget` passes cancelled pointers to `engine.input`: a touch the system took away (a notification, a system gesture) stayed down for good.
- `RenderSystem.cullOffscreen` culls under 2-D lighting: the lit frame was drawn into a picture with no bounds, so nothing was ever off screen. The frame's picture and the lighting pass's images are bounded by the view, and the frame's normals leave out what the frame culled.

### Performance

- A 2-D material batch draws every flush through one shader a program instead of a new one each: `FragmentProgram.fragmentShader` goes through every shader the program has made that is not yet garbage collected, so with a few dozen flushes a frame each call got slower the longer a game ran. It was most of the drawing time of a lit, material-drawn 2-D level: a long street with normal-mapped house fronts went from about 7 ms to 1 ms a frame to draw on Windows (profiled). With this and culling under 2-D lighting (above), a lit 2-D story game on a Pixel 8 builds 90% of its frames within 6.4 ms instead of 11.7, and its frames over 8.3 ms (120 Hz) went from 24% to 2.6%.

## [2.1.0] - 2026-11-29

The animator grows to Unity's Animator and the best of Unreal's: layers, sub-state machines, conduits and aliases, interruption, state events and behaviours, actions (montages) on slot layers, and root motion — run by a world-free runtime an editor can step. Everything is additive: a graph that uses none of it runs as before. 3-D worlds get levels of detail, HLOD, streaming and a floating origin, occlusion culling, static batching, decals and particle effects.

Requires just_game_engine_formats 0.4.0 (animator graph format 3, override sets, actions, rigs, bone masks, springs and expressions, particle effect and decal files), just_graphics_engine 0.2.0 (skeleton topology, clip sets, the animation writer, morph targets, HLOD clusters, texture mip streaming), just_physics_engine 2.2.0 (ragdolls and wheeled vehicles, on just_jolt 0.4.0; thin polygons, rounded boxes and short capsules collide on native Box2D; a wheel joint's motor drives a car in pure Dart) and just_audio_engine 2.1.0 (`engine.sfx.setPitch` and `setSpeed` change a playing sound, for an engine note that follows its rpm; `shiftOrigin` for the floating origin).

Requires just_storage ^2.0.0 too. A store file that can't be read — the engine's own, or the app's shared one — is no longer reset without a word: each read and write of it fails, logged, and the file is kept until it is cleared.

Requires just_database ^2.0.0 as well. The binary cache database moves to the app's support directory the first time it is opened, and is rewritten in just_database's format 2.

### Added

- **`AnimatorRuntime`**: one animator's graph run without a world. `step(parameters, dt, clips:, measure:, layerWeights:)` returns a reused `AnimatorOutput` — every layer's state path, motions and shares (`AnimatorLayerOutput.leaves`), weight, blending and mask, crossfade (`transitionProgress`, `transitionFrom`), progress on its own clock, tags and open windows, and the step's events (`AnimatorFiredEvent`). It keeps each state's progress from the clips' lengths (`AnimatorClips`, `AnimatorClipLengths`; `animationCycleOf` as the 3-D player counts a blend's cycle), so a layer that isn't shown keeps its time and an editor stepping it at the game's fixed step decides on the same steps. Takes conduits, aliases, sub-machines and their exits, entry transitions, offsets, interruption sources, per-loop exit time, speed and cycle-offset parameters, and drivers. `jumpTo`, `restart`, `snapshot` (`AnimatorLayerSnapshot`).
- **Layers**: upper layers over the base, by weight and blending, through a mask of bones. A sprite shows the topmost layer that plays something (`SpriteAnimationTarget`, the built-in sprite target, tried first); a 3-D model samples each layer on its own clock, masked or added (`AnimationPlayerComponent.layers`, `AnimationLayerPlayback`). A crossfade cut short fades out from the mix that showed, not the old clip: no pop.
- **`AnimatorComponent`**: `output`, `stateOf(layer)`, `isInState(path, layer:)`, `hasTag`, `isWindowOpen`, `setLayerWeight` and `clearLayerWeight`; `applyRootMotion` (saved).
- **`AnimatorSystem`**: `events` (every state event, as sent: `AnimatorEventSignal`), `actionEnded`, `runtimeOf`; `stateChanges` carries the layer. Override sets (`*.animoverride.json`, through `context.animatorOverrideSets`) run their graph with their clips, and reload with it.
- **Typed bindings**: `AnimatorBindings.register(id, read, type:)` and `typeOf`, so an editor can say a parameter is bound to a value of another kind.
- **State behaviours** (Unity's StateMachineBehaviour): `AnimatorBehaviour` (`onEnter`, `onUpdate`, `onExit`, described settings: `AnimatorBehaviourParam`), registered by id in `context.animatorBehaviours` (`AnimatorBehaviours`); each call gets an `AnimatorBehaviourCall`. A state left because its animator stops is left too; one that throws is reported and the rest run.
- **Actions** (Unreal's montages): `AnimatorComponent.playAction` (an `.animaction.json`, through `context.animatorActions`, or a clip by name) on a slot layer, with `stopAction`, `setNextSection`, `jumpToSection` and `isPlayingAction`; the runtime's `playAction`, `stopAction`, `setNextSection`, `jumpToSection`, `actionOn`, `slotIndex`, and `AnimatorOutput.actionEnds` (`AnimatorActionEnd`). An action fades in, plays its sections, and fades out before its end, to what the layers below show.
- **Root motion (3-D)**: a graph's `rootMotion` and an animator's `applyRootMotion` move the entity by how far its clips' root bone travels — across a loop's wrap, through blends and crossfades — and take that travel out of the pose drawn. `RootMotionSystem` (`SystemPriorities.rootMotion`, added with `Graphics3D`) moves the transform, or what `context.rootMotionMovers` says (`RootMotionMover`): `Physics3D` registers `CharacterRootMotion`, which gives a character body the travel as its move velocity. `RootBone`, `rootSpeedOf`.
- **Skeletons (3-D)**, for Rig Studio (`just_rig_editor`):
  - **Rigs**: a model's rig is the `<model>.rig.json` beside it (`RigFile`, from just_game_engine_formats): which of its bones is each humanoid bone (`HumanoidBone`, VRM 1.0's 55), its root and axes. A model with none gets its humanoid bones found by their names (`HumanoidAutoMap`: Mixamo, Unreal, VRoid, Unity, Rigify and Blender names, then the tree's shape), said once when required ones are missing. `Skeletons3D` (`Graphics3D.skeletons`) reads rigs and masks once each, and again after `reload`. `RigBinding.of(model, rig)` puts a rig on a model's nodes.
  - **Bone masks v2**: a layer's mask can name a `.bonemask.json` (`AnimatorMask.asset`; `BoneMaskFile`): body parts that fit every humanoid, bones, a weight each, a ramp down a chain (`blendDepth`), later rules over earlier ones. `resolveBoneMask`, `resolveBoneList`. A layer can blend in the model's space (`AnimatorMask.meshSpace`, or the file's `space: mesh`): what it moves keeps the way its clip faces it however the bones under it turn. An action can play through a mask of its own (`AnimatorAction.mask`), kept through its fade out. A layer whose mask file is not read yet shows nothing, never the whole body.
  - **Clips from other files, retargeted**: a state, a blend motion, an action or an override set can name another model's clip (`assets/anims/run.glb#Run`, a `ClipRef`). `ClipSources3D` reads that file's model data once and binds the clip to the model's skeleton — moved over by bone name when the two share their bones, else retargeted through the two rigs (`Retarget3D.humanoid`: axes lined up, limbs lined up with the clip's rest, each bone turned as the source's turns from its rest, the hips moved by the ratio of hip heights; else `Retarget3D.chains`: the chains both rigs name, each target bone turning as the source's at the same share of the chain's length, a chain with `ik` moved by FABRIK so its end lands where the source's does, scaled as the body is — planted feet stay planted) — into the model's clip set (`GpuModel.clips`, a `ModelClipSet`). Retargeted clips fade, blend, layer and carry root motion as the model's own.
  - **Mirrored clips**: a state, a blend motion or an action marked `mirror` (or a clip key ending `~mirror`) plays its clip with left and right swapped, baked once per model by `Mirror3D` — each bone taking its twin's pose seen in a mirror (twins from the rig's `mirror` pairs, its humanoid bones, else the names: `hand.L`/`hand.R`, `LeftHand`/`RightHand`), the root's travel across turned round — and ready before the state first plays.
  - **Pose modifiers**: `AnimationPlayerComponent.modifiers` (`PoseModifierStack3D` of `PoseModifier3D`s) change a pose after its clips and layers — IK, a look-at — wherever it is sampled (drawn, for sockets, in an editor's preview), told where the model stands (`PoseModifier3DContext.modelRoot`); `samplePlayer(modelRoot:)`.
  - **IK**, one component per job (Unity's Animation Rigging): `TwoBoneIK3DComponent` (a limb's tip — a humanoid bone or a node — reaching a goal, bending toward a pole, turning with the goal by `rotationWeight`), `ChainIK3DComponent` (a chain following a goal by FABRIK or CCD), `LookAt3DComponent` (the spine, neck and head sharing a turn toward a target, clamped and smoothed), `FootPlacement3DComponent` (feet on what is under them, the hips lowered to reach, each foot tilted to the ground, through the `GroundProbe3D` 3-D physics registers). On the model's entity, or an entity below it whose place is the goal; weights from an animator parameter (`weightParam`). `PoseModifiers3DSystem` (`SystemPriorities.poseModifiers`, added with `Graphics3D`) feeds them each step; they solve where the pose is sampled. The maths is shared with 2-D: `solveTwoBone`, `solveFabrik`, `ccdPass3D`, `IKQuat`, `IKVecs`.
  - **2-D skeletons** (`lib/src/skeleton2d/`, Spine-like): `Skeleton2DComponent` draws a `.skeleton2d.json` — parts from an atlas on bones that are data, not entities — every part in one pass (`Skeleton2DRenderItem`: `drawVertices` batched by atlas page and blend, trimmed and rotated regions, lit and shadowed by 2-D lighting), drawn between fixed steps; plays a clip of its own, or an animator plays its clips (`Skeleton2DAnimationTarget`, `BonePlayer2D`: states, crossfades, blend trees in step, layers through bone masks — bones, or a `.bonemask.json` naming the skeleton's groups — override or additive, clips' events as `Skeleton2DEvent`). The file's IK constraints solve after the clips (`solveIk2D`): one bone aiming at a target bone, or a two-bone limb bending to put its tip on it, at the mix the clips key. Parts can bend: a mesh attachment's points are held by up to four bones each (`Mesh2DData`, compiled once per part by `Skeleton2DData.meshOf`), skinned on the CPU and drawn in the same batches as stiff parts. Skins are worn together (`skin: 'goblin, red hat'`, a later one's parts over an earlier's); the game sets a slot's part over the clips (`Skeleton2DInstance.setAttachment`); clips key the draw order (`Pose2D.drawOrder`: a hand behind the body, then in front); flip-book parts turn with the skeleton's `elapsed`; box parts are hitboxes, read in the world with `skeletonBoxes2D` and `boxContains2D`. Gameplay IK and springs pose a skeleton after its clips and its file's IK, one component a job, on the skeleton's entity or one below it (`PoseModifiers2D`): `TwoBoneIK2DComponent` (a limb reaching a goal entity — by default the holder itself), `ChainIK2DComponent` (CCD, `ccdIk2D`), `LookAt2DComponent` (the spine sharing a clamped turn), `FootPlacement2DComponent` (feet on the ground a 2-D ray finds, the hips dropping over a dip) and `SpringBones2DComponent` (chains that lag, swing and spring back, starting over after a teleport); the solvers are public (`aimBone2D`, `twoBoneIk2D`). A clip key ending `~mirror` plays the clip on the twin bones (`Skeleton2DData.clipNamed`), so animator states' mirror flag works on 2-D skeletons. `Ragdoll2DComponent` lets a skeleton go limp (`goLimp(impulse:, bone:)`): nothing exists until then; its bones become capsule bodies joined by hinges with limits (one collision group), moving as the bones were, the pose blended in from them; `recover()` moves the entity to where it lies, lets the bodies go and blends back to the clips (an optional get-up trigger) — its own character body resting meanwhile (`Ragdolls2D`). Smooth on Box2D; the pure-Dart (web) backend's soft hinges let a ragdoll sag. `HingeJoint2DComponent`: two bodies turning about one point — limits in degrees, a motor — on both backends. `Socket2DComponent` keeps an entity on a bone. `Skeleton2DSystem` (`SystemPriorities.skeleton2D`, a `DefaultSystem`); `context.skeletons2D` reads the files (`Skeletons2D`, read again on `reload`). `AnimationTarget.face`: an animator facing its velocity turns any target round, not only sprites.
  - **Ragdolls**: `Ragdoll3DComponent` lets a humanoid go limp (`goLimp`, with a push at a humanoid bone) and get up (`recover`). Nothing is in the physics world until it falls: then a ragdoll of up to eleven capsules is made from the humanoid bones where the clips have them (hips, chest, head, arms, legs — sized from the body's height, its `mass` shared as a person's), moving as the entity was, and the pose blends into it over `blendIn`. Getting up takes the ragdoll away, moves the entity to where the hips lie, sets the animator's `faceUpParam` and `recoverTrigger`, and blends from where it fell back to the clips over `getUpSeconds`. 3-D physics makes them (`Ragdolls3D`, `context.ragdolls3D`, `Physics3DRagdolls`); just_physics_engine 2.1.0.
  - **Face shapes**: morph targets play from clips (through layers, masks and additive layers as bones do), and `MorphTargets3DComponent` sets them by name over the clips — an expression from the rig (`RigExpression`, its weight from a parameter or its own), weights of its own, weights from animator parameters, and `weightsNow` game code sets each step (lip sync, a blink) — drawn between steps. The pose-modifier system reads a model's rig file itself when no animator has.
  - **Spring bones**: `SpringBones3DComponent` swings the springs a model's rig names (`RigSpring`: hair, a tail, a cape's edge) as VRM does — pulled back toward the clips' pose by `stiffness`, losing `drag` of their swing, pulled down by `gravity`, and kept out of the rig's balls and capsules (`RigCollider`), each tip placed on the collider's skin where the bone can reach. They step with the fixed step from the pose the clips and the IK make, and are drawn between steps, so they swing the same at any frame rate; a jump past `resetDistance` starts them again. `SpringBones3DModifier` runs last in the model's stack. Definitions for the IK and spring components are `Skeleton3DDefinitions`.
  - `AnimationTarget.prepare`: what a graph needs on an entity — clips from other files, masks, a rig — is loaded before its animator plays.
  - The 3-D library exports `Pose`, `SkeletonTopology`, `AnimationClip`, `AnimationData` and its parts, `ModelClipSet` and `writeAnimationGlb`.
- `Animation3DSystem.advancePlayer` and `SkeletalAnimationTarget.applyTo`, for a player on no entity (an editor's preview); the 3-D library exports `samplePlayer` and `PlayerScratch`.
- `overrideLoaders(animatorOverrideSets:, animatorActions:)`; the animator's graph field also takes `.animoverride.json`.
- `LookAt3DComponent.maxAngleDegrees` (110° by default) and `maxDistance` (0, any distance by default): a target further round than the angle from where the body faces (behind it), or further away than the distance, fades the look out over its smoothing, instead of the head turning as far as its clamp allows over its shoulder.
- `SceneRenderer.redrawLast(canvas, view)`: a view's last image drawn again without rendering, for a view drawn less often than the frames it shows in (an editor's preview of the game's camera). The 3-D scene renderer keeps one; the default keeps none.
- `CameraTargetResolver.standIns`: what stands in for a camera target nothing in the world answers to. An editor sets it while authoring, so a camera following the player — made only at play — frames the spawn point the player will appear at, and the game preview shows the shot play opens on. Asked only when the world has no answer, never for `self` or `EntityTarget.none`; null (the default) in a game.
- **Levels of detail (3-D)**: a model whose import settings build levels of detail (cooked with them, see just_graphics_engine) is drawn at the level its size on screen picks, its instances one `LodGroup`; every shape is a group too (culled by size and distance). `Lod3DComponent` (saved, in the inspector) changes that for one entity: a bias, a level forced, cross-fade or pop, a cull size, a draw and a shadow distance, how many levels coarser its shadow is, and **animation LOD** — a far character's pose (and its sockets') worked out every second or fourth frame, its IK, look-at, foot placement and springs left out when small, not at all off screen (now and then for its sockets) unless `animateOffscreen`; the component is told what the renderer saw (`level`, `screenSize`, `inView`, `culled`). `samplePlayer` takes `modifiers`.
- **Floating origin**: a world's positions are kept near (0, 0, 0), where the GPU's, physics' and the navmesh's 32-bit floats are exact. `World.floatingOrigin` (`FloatingOrigin`): `offset` is where the world's (0, 0, 0) is in true coordinates (64-bit; `toTrue`, `toLocal`); `shift(by)` moves every transform (its previous pose too) back by `by`, then each `OriginShiftListener` (physics, particles, decals, cameras, streaming, kits), then fires `OriginShiftedEvent` for game code. `FloatingOriginSystem` (a default system, `DefaultSystem.floatingOrigin`, first in the frame) shifts on its own once the player — the first `StreamingSourceComponent`, or the camera — is more than `threshold` (2 km) from the origin, by its position snapped to `snap` (256 m), x and z unless `vertical`. A streamed level's cells, HLOD and kept state stay in true coordinates, so they agree across shifts.
- **Streaming (3-D)**: a big level cut into cells that load and unload around the player. `WorldStreamingSystem` (a default system, `DefaultSystem.streaming`) streams a level's `WorldStreamingComponent`: its grids (`StreamingLayerInfo`: cell size, load and unload ranges; `near` 64 m cells within 160 m, `far` 256 m within 640 m) and cells (`StreamingCellInfo`, each a scene file), around `StreamingSourceComponent`s (the camera when there are none). A cell's file is read off the main thread when big, its prefabs and models read first, its entities made a hierarchy at a time and removed a few dozen at a time within the frame budget (`frameBudgetMs`, 2 ms); `WorldStreamingState` says what is loaded. `StreamingBuild.cut` cuts a level (the editor's Build Streaming, just_streaming_kit): hierarchies kept loaded by `StreamingRules` (cameras, the sun, the sky, characters, vehicles, moving bodies, sources, volumes, the HLOD, things wider than two cells) or by a `StreamingComponent`, the rest in the cell of their grid their middle is in. An entity whose `StreamingComponent.persist` is on is saved as its cell goes and put back as it comes (destroyed, it stays destroyed): `StreamingStore.saved`, `toJson`/`restore` for saved games. `StreamingStore.loadAround` waits until a place is loaded (a teleport, a loading screen; `fast` without the budget). In a streamed level, HLOD clusters of cells not loaded count as baked (`Hlod3DComponent.cellHashes`): their proxies stand in.
- **Sub-levels (3-D)**: `StreamingVolumeComponent` loads a scene of its own while a source is in its box or within its margin, and lets it go once every source has left: made where it was made, or (`relative`) placed, turned and scaled as the volume is; paced, persisting and waited on like a cell.
- **A memory budget for 3-D models**: `Graphics3DModels.budgetBytes` — past it, models nothing draws are let go of, unused longest first (`trim`, about once a second; `memoryBytes`, `evicted`); a model just loaded or drawn stays a few seconds. A big cooked model is read off the main thread.
- **HLOD (3-D)**: far off, the still things of a cell of the level (32 m) are drawn as one merged, simplified mesh, and those of a region (4 × 4 cells) as one more, farther still — fewer draws and triangles where a view takes in much of the level. `Hlod3DComponent` (one in a scene) holds the baked proxies' model, the cell size, the region's cells, the fade time and the clusters (`HlodClusterInfo`: level, cell, proxy node, hash, screen size, bounds, error, triangles); just_lod_kit bakes them in the editor (Build HLOD). Shapes and models that are not animated or skinned, not moved by a body other than a static one, opaque or cut out, visible, in the world's layer and no wider than two cells are members; `Lod3DComponent.hlod` (default on) leaves one out. Each cluster is used only while its cell's (or region's) members hash as they did when it was baked: a thing moved, added or taken away leaves its cell, and its region, drawn as it is until the next bake (`Hlod3DComponent.clustersInUse`, `clustersStale`). Shapes drawn by a static batch are hidden with their cell. `Graphics3DSceneRenderer.hlodMembers` lists the members, by cell, as the bake reads them.
- A `ModelComponent` path ending `.jmodel` is read as a cooked model.
- **3-D spatial queries**: `AabbTreeSpatialIndex` (a `SpatialIndex` in 3-D over just_graphics_engine's `AabbTree`: kept by `sync` or `update`; by box, sphere, frustum, ray and nearest). `Graphics3DSceneRenderer.spatial`: every entity's drawn bounds (its posed model, its shape, what kits draw for it), brought up to date when asked; `raycast` finds the first entity a ray meets on its drawn triangles (`precise`), its distance and point, without asking physics.
- **Occlusion culling (3-D)**: with a culler installed (`Renderer3D.occlusion`, just_occlusion's), opaque shapes block on their own with their own triangles (each still blocking while a static batch draws it), what kits draw blocks when they say so (`RenderProviderOutput.addMesh`'s `occluder`), and a model only with `Occluder3DComponent` (saved, in the inspector: a box inside it, its own triangles at a level of detail, none; whether it may be hidden itself). The 3-D library exports `OccluderMesh`, `OcclusionCuller`, `OcclusionSettings3D` and `AabbTree`.
- **Levels of detail for what kits draw (3-D)**: `RenderProviderOutput.addMesh` takes `lod` (`ProvidedLod`: a `ModelLodInfo`, a shadow offset, a cull size) — the mesh a level-of-detail group of its own (a terrain's chunks), its entity's `Lod3DComponent` applied to it; `addBatch` takes `lod` (`BatchLod`: each copy at its own level, impostors far off, fading before its reach) and `bounds`. `RenderProviderContext.impostorOf` (the renderer's). The 3-D library exports `BatchLod`, `GpuImpostor`, `ImpostorSettings`, `ImpostorSlot` and `InstanceBatch`. Models fade out at their cull size and draw distance rather than popping.
- **Static batching (3-D)**: `Graphics3DSceneRenderer.staticBatching` (off by default) draws shapes that stay put merged — those of one material in one `staticBatchCell` (16 m) square of the world as one mesh in world space (a mirrored shape's triangles turned back), one draw and one shadow draw instead of one each. A shape that moves or changes leaves its batch at once; one still for `staticBatchFrames` (30) joins one. Batches survive the scene being built again (an entity added), and decals are cut onto them. `staticBatches`, `staticBatchedShapes`.
- **3-D decals**: `*.decal.json` files (`DecalFile`, just_game_engine_formats) laid by `Decals3D` — from game code where something happened (`context.decals3D.place(path, at:, normal:)`), or kept in a scene by a `Decal3DComponent` (saved, in the inspector), which lays its decal on what lies ahead of its entity within `reach`. A decal is cut from the triangles of every drawn surface its box meets (`DecalCutter`: clipped to the box, its texture laid along its facing, fading on surfaces it meets at an angle, lifted off them) once, when the next frame is drawn, and drawn by the lit shader: lit, shadowed and fogged as the surface is. Decals on what stays put share a mesh per 48 of a material; those on a moving body (dynamic or kinematic, told by 3-D physics through `MovingBodies3D` — `context.movingBodies3D` — or an animated model) ride along with it. Meshes are built again only when decals come or go or a fade steps. Built-in decals (colour, normals, roughness and metal), images of a decal's own, lifetimes and fades; `DecalQuality3D` (64, 200 on phones, 600) caps those game code lays, the oldest fading out. `Graphics3D.decals`, `Graphics3DSceneRenderer.surfacesIn`. A decal fades toward the ends of its depth (`DecalLook.depthFade`), so one wrapping a corner past its box is not cut off hard; a scene's decal (`permanent`) does not fade in; `Decal3D.width` and `height` say the size it was laid at; `Decals3D.clear(seed:)` starts its random sizes and turns again (an editor laying the same decals again after an edit); a `Decal3DComponent` is framed and picked by its box (its definition's extent). An image decal, or a built-in one with only its own roughness or metal set, is not drawn as metal. A decal on a skinned model (a character) is cut where its pose has it (`DecalCutter.cutSkinned`), kept in its bind pose with the joints and weights of what it was cut from, and skinned with it by the model's own palette. A file with `projected: true` is, at `DecalQuality3D.high` (`DecalQuality3D.projected`), drawn each frame onto whatever lies in its box from the scene's depth instead of cut (`ProjectedDecal3D`, one call for all of them) — on instance batches and terrain too — unless something moving is in its box; `Decal3D.isProjected`, `Decals3D.projectedDecals`.
- **3-D particle effects**: `*.particles.json` files (`ParticleEffectFile`, just_game_engine_formats) played by `Particles3D` — once from game code (`context.particles3D.play(path, at:, forward:, follow:)`, kept for the next play when it ends) or on an entity by a `ParticleEffect3DComponent` (saved, in the inspector). Emitters with rates, bursts and rates over distance; point, sphere, hemisphere, cone, box, circle and edge shapes; ranges for lifetime, speed, size, aspect, turn, spin, colour and brightness; gravity, drag, a steady force and noise; colour, size and speed over life; bounces off the surface played on or the ground (`GroundProbe3D`); sub-emitters on birth, death or a bounce; local or world space; prewarm; and a light an effect gives off. Simulated at the fixed step with nothing allocated per particle and drawn between steps: every particle on the engine's built-in sprites in one instanced call, back to front (`Particles3DSystem`, `SystemPriorities.particles`). `ParticleQuality3D` (`low`, `medium` on phones, `high`) scales emission, caps the particles alive and skips emitters marked `minQuality` above it; effects beyond their `cullDistance` are neither run nor drawn. Images of an effect's own, with flipbook frames, through `ParticleTextures3D`. `Graphics3D.particles`.
- **3-D particle extras**:
  - **Trails** (`ParticleTrailSpec`): each particle leaves a strip behind it — tracers, swipes, smoke trails — kept in rings of points in its emitter's flat arrays (nothing allocated as particles come and go), fading out after its particle is gone. Every trail on one texture is one draw call.
  - **Mesh particles** (`ParticleMeshSpec`): particles drawn as small lit meshes, tumbling by their turn and spin — the engine's built-in meshes or a model's, made by `ParticleMeshes3D` — written each frame into one streamed `InstanceBatch` per mesh: one draw call a mesh, whatever the number of effects.
  - **Collision with the world** (`ParticleCollisionMode.world`): rays cast through 3-D physics (the world's `GroundProbe3D`, `Physics3DQueries` underneath), never more than `ParticleQuality3D.raysPerStep` a step (64 high, 24 medium, 12 low), whatever the number of effects: a ray a particle each step while there are fewer, and beyond, each emitter owed a share by how many it holds and taking it in turn; each ray finds the plane ahead of its particle, far enough to last until its next. A tracer ends where it hits (`lifeLoss: 1`). `Particles3D.raycast`, `raysCast`. `GroundProbe3D.cast` takes a `layerMask`.
  - **Soft particles** (`ParticleRenderSpec.softness`): at high quality only (`ParticleQuality3D.softParticles`), where the renderer draws the scene's depth once more for them.
  - **Frustum culling**: each emitter keeps its bounds as it simulates (its particles where they are and were, and its trails), and effects outside the view are not written (their lights still shine). `Particles3D.writeScene` writes a view's particles, trails and mesh particles into a `Render3DScene`; `frustumCulled`, `trailSegments`, `meshesDrawn`.
  - `Graphics3DSceneRenderer.view`: the view the last frame was drawn from.
- **Wheeled vehicles (3-D)**: `WheeledVehicle3DComponent` beside a dynamic `RigidBody3DComponent` and its collider makes the body a car, truck or kart — Jolt's own wheeled vehicle: four wheels on springs (the left wheels' attachment points, mirrored for the right; radii, width, suspension lengths, stiffness, damping, anti-roll bars), steering, front, rear or all-wheel `drive` (`VehicleDrive3D`), front and rear cornering grip and traction, brakes and a rear hand brake, an engine (torque, idle, redline), a gearbox that shifts by itself (`gearRatios`, reverse, shift points), a final drive, a pitch/roll limit and a centre-of-mass offset. Gameplay writes `throttle`, `steering`, `brake` and `handBrake` each update and calls `reset()` to put a car back on the road; after each step it holds `forwardSpeed`, `rpm`, `gear`, `wheelsOnGround` and `state` (each wheel's contact, slip and spin). `Physics3DSystem` makes the vehicle once the body exists, and again when a setting changes or the body is made again. A wheel stands on anything but a vehicle: another car's side or roof is not road. Saved, and shown in the inspector in the Physics group.
- **`VehicleWheel3DComponent`** puts its entity on one wheel of the vehicle it names (or of its parent) after every step, steered and rolling, drawn between its last two poses like a body: give it the wheel's model.

- **First-person hands (3-D)**: `ModelComponent.layer` — `Model3DLayer.viewmodel` draws a model after the world and over it, through a lens of its own (`Graphics3DSceneRenderer.viewmodelFieldOfView`, `viewmodelNear`), so first-person hands never sink into a wall and keep their shape whatever the camera's field of view; lit and shadowed by the world, casting no shadow. `ModelComponent.shadowOnly` draws a model into the shadow maps alone (a first-person body seen only by its shadow). Both saved, shown in the inspector.
- **Even frame pacing**: `RenderingEngine.pacing` (`FramePacing`) runs and draws the game on every refresh of the display, as before, or evenly on every few (`vsyncs`). A frame that takes a little longer than a refresh was shown for one refresh or two, as it fell (5.6 ms and 11.1 ms by turns at 180 Hz), and turning the view juddered though every frame was right for its time; every second refresh, the same machine shows a steady 90 frames a second. With `auto`, the refreshes follow how the frames keep time, read from their vsync stamps whatever held them up: one more once more than one frame in five has come late for two windows of 30 frames in a row (a moment's load moves nothing); one fewer tried once frames have kept the beat for a while and fit it on the UI and raster threads with a tenth to spare, kept unless frames come late on it, a failed try doubling the wait for the next; never below `minFrameRate` (50) frames a second. The refreshes skipped neither run nor draw the game; time is told by the frames' vsync stamps, so it runs at the same speed. Off by default.

### Changed

- `AnimationTarget.apply(entity, animator, output)` writes only what changed, so timeline clip tracks keep what they saved; the default maps the base layer onto `enter`/`update`. `progress` and `isComplete` are read only by a target that gives no clip lengths (`clipsFor`).
- `AnimatorSystem` runs before `Animation3DSystem` at the same priority.
- `OutputCamera` keeps its world-to-screen matrix between calls and makes it again only when the camera moves. `worldToScreen3`, which editors' overlays call thousands of times a frame, made it afresh for each point.
- **`SocketComponent` is now `Socket3DComponent`**, the twin of the new `Socket2DComponent`. Scenes saved with the old name still load (and save under the new one): the built-in extension registers the rename (`BuiltInComponents.renamed`), applied on every load. Code naming the class changes to the new name.
- **`Engine.initialize` no longer waits for the audio device.** It starts audio and goes on: opening the device took 0.4–0.7 s of a Windows game's start. A sound asked for meanwhile plays once the device is open, including an `AudioSystem.playOneShot`, which used to be dropped. To wait for it, `await engine.audio.initialize()`. `EngineConfig.deferAudioUntilInput` (the web) is unchanged.

### Fixed

- **A joint's motor, spring and limits change on the joint as it is.** A change to a `WheelJoint2DComponent`'s motor (`enableMotor`, `motorSpeed`, `motorMaxTorque`) or spring (`stiffness`, `damping`), or a `SliderJoint2DComponent`'s motor or limits, made the joint again where its bodies were at that moment. A wheel's spring then rested where the wheel had sagged to, and a slider's limits moved with it: a car driven with the keys sank on its wheels a little more at every press, the nose most when braking, and a slider driven back and forth wandered off. They are now set on the live joint (`Joint2D.setMotor`, `setSpring`, `setLimits`) and wake its bodies, on both backends; a change to what a joint joins (its anchors, axis, `collideConnected`, a distance joint's settings) still makes it again.
- **The FPS badge and the developer terminal draw plain text** wherever a `GameWidget` is placed. With no `Material` above it (straight under `MaterialApp`), their text took Flutter's fallback style, underlined twice in yellow; they now set their own base style.
- **Textures look right on Windows.** Colour maps (models', materials', shapes'), emissive maps, layered materials, decals and particle textures were drawn washed out in the Windows app: its GPU backend does not decode sRGB textures as it samples. just_graphics_engine now finds that out at start and decodes them in its shaders (see its changelog).

- A limp figure's ragdoll leaves the physics world with it: destroying a `Ragdoll3DComponent`'s entity while it lay as a ragdoll, or taking the component off, left the ragdoll's parts and joints in the 3-D physics world until the scene changed. `PoseModifiers3DSystem` destroys it when the model's modifier stack goes or loses its ragdoll, and on dispose.

- **`TwoBoneIK3DComponent` with a `pole` reaches its target.** `solveTwoBone` measured the limb's angles in the plane it bent in, but bent it about the pole's plane: with the pole off that plane, the tip fell short of a target in reach (a hand 26 mm short of a rifle's handguard). It now bends the limb where it is, aims it, and swings it about the line from the root to the target until the middle joint is in the plane of the root, the target and the pole, on the pole's side.
- **`TwoBoneIK3DComponent.rotationWeight` gives the tip its target's frame.** The tip ended half a turn about x from it (the glTF-to-engine turn, once too few). It now takes the frame a model hung on the target is drawn with: a target with a `Socket3DComponent` on a node gives the tip that node's frame, and an unturned target on an unturned model leaves the tip's axes square with the model's. A node authored with a half turn to make up for it needs it taken out.
- **A 3-D orbit camera no longer shakes behind a running target when frames are uneven** (a busy frame, a debug build). `OrbitFollowComponent`'s damping eased only towards where the target ended each frame, so it trailed less in long frames than in short ones. It now follows the target's way across the frame (`CameraStage.follow`, new), trailing a steady run by the same distance at any frame length.
- **`CameraCollision3DComponent` no longer pulls the camera in with nothing in the way.** It eased its distance back out, so when the way from the target to the camera lengthened by itself (the orbit's pivot trailing a running target), the camera was pulled in, then let go at once as the way shortened. It now eases how far in it is pulled.

## [2.0.0] - 2026-11-07

2.0.0 is the first stable 2.0 release. It gathers everything in the dev releases: what changed since 2.0.0-dev.3 follows, and the 2.0.0-dev.1 to dev.3 entries come after it. Coming from 1.6.1, read them all, and [MIGRATION.md](MIGRATION.md). It is made for Flutter 3.47 (3.47.1 or newer; tested on 3.47.9): see "Flutter versions" in the [README](README.md#flutter-versions). Verified on Windows, Android (Vulkan) and the web; Linux, iOS and macOS are untested (they are expected to build, but have never been run).

Requires just_game_engine_formats 0.3.0 (scene format 11, timeline format 3, 2-D material format 2), just_physics_engine 2.0.0 (with just_box_2d 0.2.0 and just_jolt 0.2.0), just_graphics_engine 0.1.0, just_inputs 0.2.0, just_tiled 0.5.0 (with just_zstd 0.3.0), just_audio_engine 2.0.0 and just_dart 0.3.0: publish them first.

A release of names and structure, and of an audit's fixes: every component, system and definition is named by one rule, `lib/src` is organised by feature, and the deprecated API of 2.0.0-dev.1 is gone. Scenes, prefabs and timelines saved by any earlier version still load: they are renamed as they are read. Coming from dev.3, [MIGRATION.md](MIGRATION.md#renamed-in-200-dev4) lists every rename and removal below in its two tables.

The guides ship with the package, so each version carries the guides written for it.

### Breaking changes

- **Every component's name ends in `Component`**, and one with separate 2-D and 3-D versions says which: `RigidBody2D` → `RigidBody2DComponent`, `Collider2D` → `Collider2DComponent`, `CharacterBody2D` → `CharacterBody2DComponent`, `Joint2D` → `Joint2DComponent` and its joints (`DistanceJoint2D` → `DistanceJoint2DComponent`, …), the same with `3D`, and `CameraCollision3D` → `CameraCollision3DComponent`; `Light2D` → `Light2DComponent`, and the 3-D `LightComponent` → `Light3DComponent`; `CircleComponent`, `RectangleComponent`, `LineComponent`, `CapsuleComponent` and `PolygonComponent` → `Circle2DComponent`, … `Polygon2DComponent` (files `*_2d_component.dart`); `Primitive3D` and `Cube3D` … `Polygon3D` → `Primitive3DComponent` and `Cube3DComponent` … `Polygon3DComponent`; `Lighting2D`, `ShadowCaster2D`, `Material2D`, `ScreenMaterial`, `MaterialOverrides3D` and `PrefabLink` → `…Component`.
- **Scene format 11** (`V10ToV11`): scenes and prefabs save the new names, and older files are renamed as they load; the fields whose 2-D and 3-D twins were named differently are renamed too (below). **Timeline format 3** (`TimelineV2ToV3`) does the same for what a track keys.
- **Systems follow the components' 2-D/3-D naming**: twins are `X2DSystem` and `X3DSystem`, and a one-dimension system puts its tag before `System`. `PhysicsSystem` → `Physics2DSystem`, `PhysicsSystem3D` → `Physics3DSystem`, `AnimationSystem3D` → `Animation3DSystem` (files `physics_2d_system.dart`, `physics_3d_system.dart`, `animation_3d_system.dart`). `ParticleSystemECS` → `ParticleSystem` and `EffectSystemECS` → `EffectSystem` (files `particle_system.dart`, `effect_system.dart`). Scenes are unaffected: they save no system names.
- **Other names put the 2-D/3-D tag after their subject and say `Definitions`, never `Schemas`**: `PhysicsDefinitions2D` → `Physics2DDefinitions`, `ShapeDefinitions2D` → `Shape2DDefinitions`, `PhysicsCharacters2D` → `Physics2DCharacters`, `PhysicsHit2D`/`PhysicsHit3D` → `Physics2DHit`/`Physics3DHit`, `ColliderShapes3D` → `Collider3DShapes`, `ColliderGeometry3D`/`AssetColliderGeometry3D` → `Collider3DGeometry`/`AssetCollider3DGeometry`, `ColliderGeometry` → `Collider2DGeometry`, `MaterialLibrary` → `Material3DLibrary` (the twin of `Material2DLibrary`), `GraphicsSchemas`/`ShapeSchemas`/`Physics3DSchemas` → `Graphics3DDefinitions`/`Shape3DDefinitions`/`Physics3DDefinitions`, and `Graphics3D.registerSchemas`/`Physics3D.registerSchemas` → `registerDefinitions`. `ComponentSchema` is gone: pass `id:` to `ComponentDefinition`. `SchemaField` → `FieldDefinition`.
- **One-dimension names beside tagged siblings say their dimension too**: `GraphicsModels`, `GraphicsModelAsset`, `GraphicsModelLoader`, `GraphicsSceneRenderer` and `GraphicsShapes` → `Graphics3DModels`, `Graphics3DModelAsset`, `Graphics3DModelLoader`, `Graphics3DSceneRenderer` and `Graphics3DShapes` (files `graphics_3d_models.dart`, `graphics_3d_scene_renderer.dart`, `graphics_3d_shapes.dart`), with `ContextGraphicsModels.graphicsModels` → `ContextGraphics3DModels.graphics3DModels` (`graphics3D.models` and `graphics3D.sceneRenderer` keep their names); `CameraCollisionStage` → `CameraCollision3DStage`; `ColliderDebuggerSystem` → `Collider2DDebuggerSystem` (file `collider_2d_debugger_system.dart`).
- **Enums say their dimension after their subject**: `ColliderShape2D` → `Collider2DShape`, `CharacterShape2D` → `CharacterBody2DShape`, `ColliderShape3D` → `Collider3DShape`, `LightKind` → `Light3DKind`. Saved values are unchanged.
- **Twin members are named alike**: `Light2DComponent.colour` → `color` and `castsShadows` → `castShadows`, `MapLayerData.castsShadows` → `castShadows`, `AudioSourceComponent.is3d` → `is3D`, `Physics2DSystem.entityForBody` → `entityOf`, `Material2DShader.isColour`/`colour(…)` → `isColor`/`color(…)`, `MapLayerPainter.casterColour` → `Lighting2DItem.casterColor` (below), and `TimelineTriggerComponent.onEnter`/`onExit` → `enterAction`/`exitAction`. Saved scenes, prefabs and timelines are renamed as they load (scene format 11, timeline format 3).
- **More renames**: `CameraSystem` → `CameraEngine` and `engine.cameraSystem` → `engine.camera` (it is not an ECS system; `CameraBrainSystem(cameraSystem:)` → `cameraEngine:`), the output camera `Camera` → `OutputCamera` (`GameCamera`, `CameraEngine.mainCamera` and `engine.camera` keep their names), `FrameSystem` → `PerFrame`, `TimelineContext` (a track's view of its playback) → `TrackContext`, `MapOrientation` → `LevelMapOrientation`, `ReactiveEntityExtension`/`ReactiveWorldExtension` → `EntityReactive`/`WorldReactive`, `L10nContext` → `BuildContextLocalization`, `DialogueBoxWidget`/`DialogueChoicesWidget` → `DialogueBox`/`DialogueChoices` (files `dialogue_box.dart`, `dialogue_choices.dart`).
- **Getters for what reads like a value**: `Renderable.getBounds()` → `bounds`, `Asset.getMemoryUsage()` → `memoryUsage`, `Camera.getVisibleBounds()` → `visibleBounds`, `AssetManager.getCacheStats()` → `cacheStats`, `SystemManager.getSystemNames()` → `systemNames` and `getSystems()` → `systems` (typed; `registerSystem<T extends Object>`); `initialized` → `isInitialized` on `SpriteAnimationComponent`, `TimelinePlayerComponent` and `CameraRigMemory`; `CustomRenderable(getBoundsCallback:)` → `boundsOf:`, `MotionBlurEffect(velocityFn:)` → `velocity:`; and `update(double deltaTime)` throughout.
- **Per-engine state is read from the context**: `PrefabLibrary.of(context)` → `context.prefabLibrary`, `Material2DLibrary.of(context)` → `context.material2DLibrary`, `RenderProviders.of(context)` → `context.renderProviders`, `CameraRegistries.of(context)` → `context.cameraRegistries`. Their slot keys are private.
- **`lib/src` is organised by feature.** Each feature folder holds its components, systems, definitions and per-engine state (`timeline/`, `level_map/`, `sprites/`, …); `ecs/` is the ECS core, which imports no feature; `core/` wires them together. No import loop crosses features any more (the ECS core used to sit in one of 34 folders). Public imports are unchanged; see ARCHITECTURE §2.
- **`EngineContext` knows no feature.** Its feature members are extensions in their features (`ContextTimeline`, `ContextLevelMap`, `ContextSprites`, …), read as before (`context.trackKinds`, `context.tiles`); `overrideLoaders` and `useBundle` are `ContextLoaders`. A bare `EngineContext()` or `World()` holds only the ECS core's components (transform, parent, children, tags) and field types (`FieldTypes`): `BuiltInComponents.extension`, which an `Engine` installs first, brings every feature's, and `World(extensions: [...])` installs extensions into a world's own context. `ComponentDefinitionRegistry.core()` → `BuiltInComponents.registry()`. After `dispose()` a context keeps its slots (released) instead of making them again.
- **Definitions live with their feature.** `CoreDefinitions`, `CoreComponentSchemas`, `registerCoreCodecs` and `refreshCoreCodecs` are gone: `EcsDefinitions` (the core's own), `Shape2DDefinitions`, `GameplayDefinitions`, `PhysicsDefinitions` (velocity), `SpriteDefinitions`, `InputDefinitions`, `EffectDefinitions`, `Material2DDefinitions`, `Lighting2DDefinitions`, `RenderingDefinitions`, `AnimationDefinitions` and `AudioDefinitions`; `TimelineDefinitions` gains `timelinePlayer`. `BuiltInComponents.all` lists them in the order an editor shows them. The camera definitions are split by family: `CameraFramingDefinitions` (`framing`, `confiner`, `bounds`), `CameraNoiseDefinitions`, `CameraTargetDefinitions` (`targetGroup`, `groupFraming`, `trigger`), `CameraManagerDefinitions` and `CameraRig3DDefinitions`; `CameraDefinitions` keeps `virtualCamera` and `all`, in the same order.
- **Field types belong to the feature that owns them**: `FieldTypes.physicsLayer`/`physicsLayerMask`/`physicsShape` → `PhysicsDefinitions.layerType`/`layerMaskType`/`shapeType`; `MaterialOverridesFieldType` → `Material2DOverridesFieldType` (`Material2DDefinitions.overridesType`) and `Material3DOverridesFieldType` (`Material3DDefinitions.overridesType`, registered by `Graphics3D`). `BuiltInComponents.extension` registers the physics and 2-D material types (and the input action types, see Added); `Physics3D` registers the layer types too.
- **`UnknownComponentTypeException.hint`** replaces the static `builtInHint`: the hint comes from `ComponentDefinitionRegistry.registerUnknownTypeHint`/`unknownTypeHint`, which `BuiltInComponents.extension` fills for every 3-D component (`BuiltInComponents.graphics3DTypes`, `physics3DTypes`). A bare `World()` without it gives the generic text for a 3-D type.
- **3-D graphics and physics are services.** `EngineConfig.graphics3D` and `physics3D` are gone: `EngineConfig(services: [Graphics3D(), Physics3D()])`. A service that is also a `ContextExtension` is installed as the engine is made; `engine.graphics3D` and `engine.physics3D` are extensions in the 3-D library, so core names no 3-D type. A reloaded model reaches 3-D physics through `AssetManager.reloadListeners` (`notifyReloaded`).
- **One library for 3-D.** `package:just_game_engine/just_game_engine_3d.dart` replaces `graphics_3d.dart` and `physics_3d.dart`: one import brings `Graphics3D`, `Physics3D` and everything they draw and simulate. A game that never makes them still carries none of it. It re-exports only what a game names of just_graphics_engine and of just_physics_engine's 3-D side (`show` lists): the GPU plumbing, test doubles and model cooking, and `Body3DPoses`, come from those packages directly. (`Render3DView` and `PhysicsEngineFactory` are re-exported: see the graphics and physics entries below.)
- **Graphics by dimension**, 3-D only: `Light3DComponent`, its kind (`Light3DKind`), `EnvironmentComponent` and `MaterialOverrides3DComponent` have files of their own, and their definitions left `Graphics3DDefinitions` (now models, animation players and sockets) for `Lighting3DDefinitions` (`light3D`, `environment`) and `Material3DDefinitions` (`materialOverrides3D`); `GraphicsShapes.linear` → `LinearColor.of`.
- **2-D physics**: `PhysicsJointBindingSystem` is gone: `Physics2DSystem` makes and keeps the 2-D joints itself (`Physics2DJoints`), so `DefaultSystem.physics` adds only it. `Physics2DSystem` no longer draws or takes a camera: `Physics2DSystem(camera:)`, `.camera`, `.drawsOutlines`, `.outlineFilter`, `.render` and `debugPaintFor` are gone, and a `Collider2DDebuggerSystem(camera:, outlineFilter:)` in the world draws the outlines. `Physics2DSystem.massOf`/`autoMassPerSquareUnit` → `Collider2DGeometry.massOf`/`autoMassPerSquareUnit`; `Physics2DSystem.scaleTolerance` and `Physics3DSystem.scaleTolerance` → `BodyRebuild.scaleTolerance`; the shared field descriptions (`bodyTypeDescription`, `layerDescription`, `frictionDescription`, …) moved from `Physics2DDefinitions` to `PhysicsDefinitions`; `Physics2DQueries(physics, system)` → `Physics2DQueries(system)`, or `Physics2DSystem.queries`. `Collider2DDebuggerSystem` takes no `color:` (bodies are coloured by kind), its `camera` is a `GameCamera?`, its default `strokeWidth` is 2, and `Physics2DBodyRefComponent.body` is a getter.
- **One ray system: rays hit the physics colliders.** `RaycastSystem` and `RaycastColliderComponent`, a second 2-D collision model beside the bodies with maths of its own, are gone (see Removed): ask `Physics2DSystem.queries` (`Physics2DQueries.raycast`, `raycastAll`) and give what a ray should hit a `Collider2DComponent`. Multi-bounce traces are `RayTracer2D`, built on that ray (see Added); which colliders reflect, and how much, is the collider's saved `reflectivity`.
- **Requires just_physics_engine 2.0.0; publish it first.** Its names follow the same rule, and the engine re-exports them: `PhysicsEngine` → `Physics2DEngine` (`engine.physics`, `EngineConfig.createPhysics`), `PhysicsBody` → `Physics2DBody`, `CollisionShape` → `Shape2D` and the shapes `CircleShape` … `RoundedPolygonShape` → `Circle2DShape` … `RoundedPolygon2DShape`, `BodyType` → `Body2DType` (`RigidBody2DComponent.bodyType`; saved values unchanged), `Ray` → `Ray2D`, `RayBodyHit` → `Ray2DHit`, `ShapeCastResult` → `CircleCast2DHit`, `JointConstraint` → `Joint2D`, `JointType` → `Joint2DKind`, `DistanceJoint`, `MouseJoint`, `WeldJoint`, `RevoluteJoint` → `DistanceJoint2D`, `MouseJoint2D`, `WeldJoint2D`, `RevoluteJoint2D` (dev.3's `Joint2D`, `DistanceJoint2D` and `WheelJoint2D` components are the `…Component`s above; those names are now just_physics_engine's joints, which the components drive), `GroundState2D` → `Ground2DState` (`CharacterBody2DComponent.groundState`), `MoverShape` → `Mover2DShape`; in the 3-D library `PhysicsEngine3D` → `Physics3DEngine` (`Physics3D(engine:)`), `PhysicsWorld3D` → `Physics3DWorld`, `PhysicsWorldSettings3D` → `Physics3DWorldSettings`, `BodyType3D` → `Body3DType` (`RigidBody3DComponent.bodyType`), `JointKind3D` → `Joint3DKind`, `MotorState3D` → `Motor3DState`, `SixDofAxisMode3D` → `SixDofAxis3DMode`, `GroundState3D` → `Ground3DState`, `BoxShape3D` … `CompoundShape3D` → `Box3DShape` … `Compound3DShape`, and the rest in just_physics_engine's CHANGELOG. `RigidBody` is gone from both. On `engine.physics`, `castRay`, `castRayAll` and `castCircle` are `raycast`, `raycastAll` and `circleCast`. The engine's names that echoed the old ones follow: `PhysicsBodyRefComponent` → `Physics2DBodyRefComponent` (file `physics_2d_body_ref_component.dart`; never saved) and `PhysicsShapeFieldType` → `Shape2DFieldType` (`PhysicsDefinitions.shapeType`; its id is still `physicsShape`).
- **Requires just_audio_engine 2.0.0 and just_dart 0.3.0; publish them first.** The engine re-exports their new names: `AudioSpatial` → `Audio3DSettings`, `AudioRolloff` → `Audio3DRolloff` (the saved values `inverse`, `linear` and `none` are unchanged), `AudioSpatialMix` → `Audio3DMix`, `Ray3` → `Ray3D`, `JustMatrix4` → `Matrix4Transforms`. `AudioBus`, `AudioBusGraph` and `AudioClip` are no longer re-exported: just_audio_engine 2.0.0 removed the buses and made `AudioClip` internal. An `AudioEngine` subclass that overrides `playSfx` names its parameters `position3D` and `settings3D` (were `position3d` and `spatial`); `setSfxSpatial` → `setSfx3DSettings`.
- **Requires just_graphics_engine 0.1.0; publish it first.** The 3-D library re-exports its new names: `RenderScene` → `Render3DScene`, `RenderStats` → `Render3DStats`, `RenderViewMode` → `Render3DViewMode`, `LightData` → `Light3DData` (its `type` → `kind`), `DirectionalLight` → `Directional3DLight`, `PunctualLight` → `Punctual3DLight` (`type` → `kind`), `MaterialData` → `Material3DData`, `MaterialOverride` → `Material3DOverride`, `ShapeMesh` → `Shape3DMesh` (the engine's extension on it, `ShapeMeshGeometry` → `Shape3DMeshGeometry`), `ShapeUv` → `Shape3DUv`. `LightType` is gone: there is one light enum, `Light3DKind`, which just_graphics_engine now owns and the engine re-exports for `Light3DComponent.kind` (its values, and so saved scenes, are unchanged). `Render3DView` is re-exported too: under its old name it clashed with Flutter's `RenderView`.
- **just_physics_engine 2.0.0's last changes** (with just_box_2d 0.2.0 and just_jolt 0.2.0), in what the engine re-exports: `Physics2DEngine()` is gone, and the platform's engine is `PhysicsEngineFactory.create2D()`, now re-exported; `Shape2D.getBounds` → `boundsAt`, `getManifold` → `manifoldWith`, `Physics2DBody.getCompoundBounds` → `boundsAt`; `Physics2DBody.applyImpulse` and `checkCollision` are removed (`Physics2DEngine.applyLinearImpulse`, `setBodyActive`); a joint's limits, motor and spring are `Joint2D.setLimits`, `setMotor` and `setSpring` on every joint (the pure-Dart joints' fields are private, and `setWheelSpring`, `setWheelMotor` and `Box2DJoint`'s `set…Limits`, `set…Motor` and `set…Spring` are gone); `Box2DPhysicsEngine.create…Joint` and `destroyJoint` → `add…Joint` and `removeJoint`; `addDistanceJoint` takes `springHertz` and `dampingRatio`, and every `add…Joint` anchors and `collideConnected`; `Physics2DEngine.bodies` and `joints` are live views. The 3-D library also re-exports `Physics3DEvents` and `Character3DContacts`, what `Physics3DWorld.readEvents` and `readCharacterContacts` fill.
- `AtlasParser.parse` — and `TexturePackerAtlasParser`, `AsepriteAtlasParser` and `GridSheetAtlasParser` — returns a `SpriteAtlas`, not a `Future<SpriteAtlas>`: a parse reads only its JSON, so a tool lists an atlas's clips at once (`AtlasParser.detect(json).parse(json, '').clipNames`). Drop the `await`.
- **Requires just_inputs 0.2.0; publish it first.** The engine re-exports `InputNotifier` (was `InputEvent`; `emit` → `notify`) and `InputServicePlayers`: `InputService.players` and `actionsFor` are that extension now, so through the engine they read as before. `InputAction.isPressed()` → the getter `isPressed`; `InputService.releaseKeyboard()` → `releaseHeld()`, which lets go of the mouse buttons too; `engine.input.overrideStore` → `engine.input.players.overrideStore`; `InputActionMap.enabled` → `isEnabled`; `BindingOverrides` is no longer `const` (`BindingOverrides.none` for none).
- **Requires just_tiled 0.5.0 (with just_zstd 0.3.0); publish them first.** Its renames stay inside `TiledInterop` and `TileAssets`; a game that reads Tiled files itself follows just_tiled's CHANGELOG (`TileMapParser` → `TmxParser`, `TsxProvider` → `TiledFileProvider`, `TileLayer.gids`).
- **Assets are counted per path and type**: `AssetManager.release(path)` → `release(path, type)` and `refCount(path)` → `refCount(path, type)`; `unload(path, [type])`. An asset a plain `load` asked for is no longer unloaded by the last `release`.
- **`DefaultSystem.sprites` means the sprite systems only** (`SpriteLoadSystem`, `SpriteAnimationSystem`): add `DefaultSystem.animation` (`AnimatorSystem`) and `DefaultSystem.timelines` (`TimelineTriggerSystem`, `TimelineSystem`) to a set that names it. `DefaultSystems.all` and `headless` have all three.
- `ReactiveComponent.propertySignal<T>(name, T initialValue)` → `propertySignal<T>(name, T Function() read)`; it carries the new value on each change.
- `GraphicsSceneRenderer(engine:)` → `Graphics3DSceneRenderer(world: () => world, …)`; `MaterialOverrides3DComponent.values` is a read-only view, not a copy.
- **No longer exported**: the Yarn tokenizer and expression evaluator; the migration steps (`V0ToV1` … `V10ToV11`, `SceneMigration`, `SceneMigrations`, `TimelineV1ToV2`, `TimelineV2ToV3`, `TimelineMigration`) and `MigrationRun`: `SceneFormat` and `TimelineFormat` run them, and they are internal to just_game_engine_formats 0.3.0, whose `SceneFormat.renamedComponents` and `renamedFields` list format 11's renames (were `V10ToV11.renames` and `renamedFields`); the pure-Dart 2-D physics internals (`CollisionDetector`, `CollisionManifold`, `ForceManager`, `SpatialGrid`, `BodyPair`); `ShapePaintCache`, `Material2DBatch`, `ShapeSheet`, `ShapeSheets`, `PropertyTrackRunner`, `UnknownFieldType` (`FieldTypes.unknown` stays), `cameraForward` and `cameraAnglesOf` (`CameraState.forward` gives the direction a shot looks) and `ShapeValues`.
- **Level maps are format 3**: a layer's `castsShadows` is saved as `castShadows`; formats 1 and 2 still read, and an older engine refuses a format-3 map instead of losing its shadows. **2-D material files are format 2** (just_game_engine_formats): colour values are keyed `color` and `edgeColor` (`tint.color`, `dissolve.edgeColor`); format 1 still reads.
- **`ServiceContext.engine` is a `GameEngine`**, not an `Engine`: the engine as a service sees it — `world`, `context`, `assets`, `rendering`, `camera`, `input`, `audio`, `services`, `service<T>()`, `maybeService<T>()`, `isInitialized` and `isDisposed`. `Engine` implements it, and a service that used more of its engine (its clock, music or storage) casts (`context.engine as Engine`). `engine.graphics3D` and `engine.physics3D` are extensions on `GameEngine`, so they read the same on an `Engine`. The service contract (`EngineService`, `ServiceHost`, `ServiceContext`, `SceneCacheService`) moved from `core/` to `services/` with it; the names and the public import are unchanged.
- **`MapLayerPainter.flatNormal` and `MapLayerPainter.casterColour` → `Lighting2DItem.flatNormal` and `Lighting2DItem.casterColor`**: they are how 2-D lighting's buffers are drawn, and a level map's layers now reach 2-D lighting through `Lighting2DItem`, which `MapLayerRenderItem` implements.

### Added

- **Guides in the package**: `doc/guides/` holds the docs site's 30 guides as Markdown, listed in order in `doc/guides/README.md`. `just game mcp` (just_game_engine_cli) serves them to AI assistants from the version a game resolved; a test keeps the list, the pages and the libraries they import in step.
- `tool/llms_txt.dart` writes the docs site's `llms.txt`, `llms-full.txt` and a Markdown page per guide (`/docs/<slug>.md`), so AI tools can read the docs: the site itself is a Flutter app that a plain fetch sees only as its loading shell.
- **`Engine.releaseUnused()`**, for a game going from level to level: called once the next level is built, it lets go of what the world no longer uses — the level maps' files, tilesets and the tileset images only those drew from (`LevelMaps.evictUnused`, which now has the sprite loader forget those images; `TileAssets.retainOnly` returns them), the 2-D material files and the images only they named (`Material2DLibrary.retainOnly`, `LevelMaps.materialsIn`), and what each `SceneCacheService` keeps. `SceneCacheService` is an `EngineService` with `releaseUnused()`; `Graphics3D` is one, and lets go of the 3-D models, material files and maps the world no longer draws (`Graphics3DSceneRenderer.releaseUnused()`, `Graphics3DModels.retainOnly`, `Material3DLibrary.retainOnly`, `Graphics3DShapes.releaseUnused`). What an `acquire` holds, or a plain `load` asked for, stays; `AssetManager.retainOnly(paths)` lets go of every asset not named and not acquired. The engine never swaps scenes itself: the platformer template calls it as each level starts.
- `Graphics3DSceneRenderer.reload(path)` reads material files, maps, shape textures and the skybox again; maps and textures read again are drawn as they were until the new image arrives. `Graphics3DModels.reloadListeners`.
- ECS: `World.clearCount` (moved by `destroyAllEntities`), `EventBus.hasListeners<T>()`, `TransformComponent.capturedInUpdate` and `settlePrevious()`, `FieldTypeRegistry.registerAll(types, {override, ifAbsent})`, `ComponentDefinitionRegistry.registerUnknownTypeHint` / `unknownTypeHint`, `BuiltInComponents.fieldTypes`, `graphics3DTypes` and `physics3DTypes`, and the `fieldTypes` lists of `PhysicsDefinitions`, `Physics3DDefinitions`, `Material2DDefinitions` and `Material3DDefinitions`.
- Context: `ContextPrefabs.prefabLibrary`, `ContextMaterials2D.material2DLibrary`, `ContextCameraRegistries.cameraRegistries`, `ContextRenderProviders.renderProviders` and `ContextGraphics3DModels.graphics3DModels` (3-D library).
- Systems: `registerAnimatorSystems`, `registerTimelineSystems`, `registerSpriteSystems(animators:, timelines:)`; `DefaultSystem.animation` and `DefaultSystem.timelines`.
- Physics: `Physics2DSystem.queries`, `Physics2DJoints`, `BodyRebuild`; `SolidShape2DSource` and the 2-D solids (`SolidCircle2D`, `SolidCapsule2D`, `SolidBox2D`, `SolidPolygon2D`, `SolidLine2D`), which the five 2-D shapes give (`solidShape2D`), as the 3-D shapes give `SolidShapeSource`; `Collider2DGeometry.shapeOfSolid`, `solidMirrors`, `largestSize`, `massOf`, `autoMassPerSquareUnit`; `Collider2DDebuggerSystem`'s `includeCharacters` and `outlineFilter`.
- **`RayTracer2D`**: multi-bounce rays on the physics ray. Each stretch is a `Physics2DQueries.raycast` with the trace's `layerMask`, `ignore` and `includeSensors`, so a trace hits exactly what the physics ray hits; a hit collider whose `reflectivity` is above 0 (and at least `minReflectivity`) mirrors the ray about the hit normal, which goes on with what is left of its length times the reflectivity, less `RayTracer2D.bounceOffset`, up to `maxBounces` (3). `trace(origin, direction, {maxDistance, layerMask, ignore, includeSensors})` gives a `RayTrace2D` (`segments`, `hits`, `totalLength`) of `RayTrace2DSegment`s (`from`, `to`, `hit`); `RayTracer2D.reflectivityOf(hit)`.
- Rendering: `RenderingEngine.drawingFrame` (the number of the frame `render` is drawing, shared by every view drawn in it) and `Graphics3DSceneRenderer(frame:)`; `Renderable.dispose()` (called when its `RenderableComponent` leaves), `TextRenderable.dispose()`, `CullStateComponent.onDetach`; `Material2DLibrary(…, ownsImages:)` and `dispose()` (it is a `ContextResource`); `Shape2DLook` and `look` on the five 2-D shapes; `MapLayerPainter.dispose()`.
- Sprites: `Sprite.pivot`; `SpriteAssetLoader.acquireAtlas`, `releaseAtlas`, `acquireImage`, `releaseImage`; `SpriteAtlas.acquire`; `AtlasParser.stripImageExtension`; `SpriteAnimationComponent.restarts`; `SpriteAnimationSystem.maxPassesPerStep`.
- Particles and parallax: `ParticleForce.follow`, `relativeToEmitter` on `AttractorForce`, `RepellerForce` and `VortexForce`; `ParticleEmitter.spawnArea`, `ownsRenderer` and `dispose()`; `ParticleRenderer.dispose()`; `ParticleEffects.sparkle(duration:)`; `ParallaxLayer.repeatX`, `repeatY` and `dispose()`; `ParallaxBackground.cameraZoom` and `dispose()`.
- Level maps: `LevelMapData.parallaxOriginX` / `parallaxOriginY`, saved as `parallaxOrigin` and imported from and exported to Tiled; `LevelMapRuntime.hiddenRevisionOf` and `hiddenInChunk`; `WangTemplate.representative`.
- Timelines and cameras: `TimelinePlayback.direction`, `laps` and `holdsOwnerOff`; `TimelinePlayerComponent.stopTimeline()` and `resetSpeed()`; `TrackContext.switchActive`, `isFinished`, and `emit(name, payload, time)`; `KeyCurve.withAutoTangents`, `withKey` and `withoutKeyAt` take `isColor`; `CameraState.forward`.
- Storage and other: `CacheManager(maxMemoryBinaryBytes:)` and `CacheManager.defaultMaxMemoryBinaryBytes`; `SubtitleController.dispose()`.
- New saved fields: `Collider2DComponent.reflectivity` (0 to 1, in the inspector's Rays group; a collider saved without it absorbs rays); `AudioSourceComponent.speed`; `AudioStreamComponent.channel` and `fadeIn` (seconds); `ParentComponent.inheritTransform` ("Follow parent").
- `World.structureVersion` and `World.markStructureChanged()`: one number for the whole world that moves on when an entity is made or destroyed, gains, loses or replaces a component, is switched on or off, or is re-parented (also through `TransformHierarchy.adopt`), and never for a field — for code that walks part of the tree each frame; just_ui_editor's screen layer skips its walk while it holds.
- `CharacterBody3DComponent.heightOverride` (run time, never saved) and `effectiveHeight`, which sizes the capsule: gameplay that resizes a character for a while (a crouch) sets the override and leaves the saved `height` as authored.
- The same for gravity and collisions, in 2-D and 3-D: `gravityScaleOverride` (run time, never saved) and `effectiveGravityScale` on `RigidBody2DComponent`, `CharacterBody2DComponent`, `RigidBody3DComponent` and `CharacterBody3DComponent`, which the bodies and characters fall by; and `RigidBody2DComponent.collidesWithNothing` (run time, never saved) and `effectiveCollidesWith`, which empties the body's mask for a while (a crumbled platform) on both 2-D backends, its saved `layer` and `collidesWith` left as authored. Gameplay that changed `gravityScale` (a platformer's jump gravities) or set `collidesWith = 0` had those values saved by a save in the meantime; it sets these instead. The 3-D bodies have no `collidesWith`, so no collision switch.
- The 3-D library shows just_graphics_engine's `modelClipNamesOf`: a model's clip names as the loader names them, read at once from its JSON.
- `GameEngine`, what a service sees of its engine (`ServiceContext.engine`), which `Engine` implements; `Lighting2DItem`, a render item 2-D lighting draws too — its normals and its shadow silhouette — which `MapLayerRenderItem` is.
- **Input action field kinds**: `InputDefinitions.actionType` (`InputActionFieldType`, id `inputAction`) for a field holding an input action's name, and `actionListType` (`InputActionListFieldType`, `inputActionList`) for several, with `InputDefinitions.fieldTypes` (registered by `BuiltInComponents.extension`) and `InputDefinitions.isActionKind(kind)`. Metadata only: the value is saved as text (a list of text) exactly as before, so no scene changes or migrates. The editor offers the project's actions for such a field, and the Input Actions editor finds it when an action is renamed, moved or deleted — by its kind, not its name: a kit's or a game's own action fields should use it.

### Changed

- **Layout** (public imports unchanged): `ecs/world.dart` is the ECS core's library and holds its parts; `ecs.dart` only exports. One barrel per top-level folder of `lib/src/`, exporting the whole folder (`ecs/serialization/serialization.dart`, `ecs/spatial/spatial.dart` and `rendering/post_processing/post_processing.dart` are folded into `ecs.dart` and `rendering.dart`); a file is exported by a public library or is an internal helper whose declarations are `@internal` (`test/library_layout_test.dart` checks it). `physics_2d/` and `physics_3d/` sit inside `physics/`, beside what both share, and `graphics_2d/` and `graphics_3d/` inside `graphics/`, each with `shapes/`, `materials/` and `lighting/` (the 2-D ones were `shapes_2d/`, `materials_2d/` and `lighting_2d/`). The solid parts colliders are fitted to (`SolidShapeSource`, `SolidBox`, …) moved to `foundation/`. The scene format names come from the scenes barrel.
- **The features sit in one layer order, and no import loop crosses from one to another** (ARCHITECTURE §2.3). Thirteen features — rendering, graphics, level maps, particles, sprites, physics, cameras, animation, timelines, gameplay, effects, parallax and `core/` — still made one loop. `VelocityComponent` moved into the ECS core (`ecs/transform/`; its definition is still `PhysicsDefinitions.velocity`); the 2-D renderer — `RenderSystem`, its draw list, batcher and passes, `RenderPass`, `ComponentPainterPass` and `Lighting2DPass` — moved from `rendering/system/` to `graphics/graphics_2d/`, leaving `rendering/` the contracts what is drawn builds on; 2-D lighting draws a level map's layers through `Lighting2DItem` instead of knowing level maps; and the service contract moved from `core/` to `services/`, so `Graphics3D` and `Physics3D` import nothing of `core/`, which nothing imports now. `test/library_layout_test.dart` holds the layers and fails on an import that goes up a layer or closes a loop between features. Public names and imports are unchanged.
- Files are named after what they hold (`asset_manager.dart`, `physics_2d_events.dart`, `timeline_playback.dart`, `camera_engine.dart`, `collider_2d_geometry.dart`, `particle_effects.dart`, …), and folders say what they hold: the `impl/` and `base/` folders and the one-file folders are gone, `effects/built_in/` holds the eleven effects, `narrative/graph/` and `narrative/widgets/` the dialogue model and its widgets, `storage/` and `foundation/` have barrels, and `registerCameraSystems` has a file of its own. `VelocityComponent` lives in `physics/`, `AnimationEvent` in `sprites/`, `FrameView` in `interfaces/`, `ShapePaintStyle` in `foundation/`, `TextReader` in `assets/`; `SceneLoader` and the prefab files are in `scenes/`. `ESP_ARCHITECTURE.md` is now the App structure guide (`doc/guides/app-structure.md`).
- `RenderSystem` and the physics systems are split into parts: the render system into its draw list, batcher, bounds, shaded draw and 2-D lighting drawer; `Physics2DSystem` and `Physics3DSystem` into bodies, joints, characters and contacts; shared physics code (`ContactPairs`, the field descriptions, `BodyRebuild`) lives in `physics/`.
- **Draw order**: things that tie on layer, zOrder, sub-order and y draw renderables, then emitters, then render items, then in the order their entities were made, then by item index — no longer in archetype-row order, so they no longer swap when another entity is destroyed. Component painters tie by definition order, then entity id.
- **Interpolation**: `RenderSystem` decides whether a transform it sees for the first time is drawn between its poses from `TransformComponent.capturedInUpdate`, not from `Physics2DBodyRefComponent`, so 2-D characters and children of moving bodies are interpolated from their first frame. Static 2-D bodies settle their previous pose rather than capture it. Text labels, buttons and other component painters, and 2-D lights, follow a moving body between fixed steps as its sprite does, and so do entities drawn by a render provider.
- **Collider outlines have one drawer**, `Collider2DDebuggerSystem`, for the game's debug view and the editor alike: coloured by body kind, characters included, `showDebugOutline` and an outline filter heeded, above everything else.
- **Errors**: removing systems, disposing a world or an engine carries on past a callback that throws and rethrows the first error at the end; a plugin that throws on detach no longer keeps the engine alive. `GameWidget` reports what a frame's systems, plugins and layers throw through `FlutterError.reportError` instead of throwing out of its ticker.
- `World.update` applies the commands queued before it, before its first system, and a world with no systems applies them too; `destroyAllEntities` and `dispose` drop pending commands. Adding a component the entity already has (the same instance) does nothing. Removing a parent's `ChildrenComponent` cuts its children loose, and the inspector no longer offers to remove it.
- `DialogueManager.disposeRunner` no longer disposes signals given to `createRunner(signals:)`.
- A per-entity `ShaderComponent` is given `RenderSystem.clock` as its time. On shapes, a 2-D material's effect lengths are in world units. `ColorTintEffect` writes `null` instead of opaque white. Parallax layers scroll with the camera's zoom. `ParticleEffects.sparkle` is a 0.3 s burst, and an emitter's bounds include its sub-emitters.
- A timeline's default audio-track player plays a cue from the bound entity when it is a 3-D sound source (`AudioSourceComponent.is3D`), with its distances; flat otherwise. A trigger's Restart plays at the authored speed, backwards for a negative one.
- `Graphics3DShapes.keepFrames` counts frames, not views. `Material3DLibrary.maxOverridden` caps the materials no shape holds, letting go of the least recently asked (it cleared them all). `Graphics3DShapes.reloadTexture` and a material map read again keep drawing the old picture until the new one arrives. `Graphics3D.stop()` lets go of its GPU models.
- **2-D joints take their anchors and `collideConnected`, on both backends** (just_physics_engine 2.0.0, just_box_2d 0.2.0): a distance joint keeps its `anchor` and `connectedAnchor` its length apart, a fixed joint welds at its `anchor`, and a slider's axis and a wheel's axle run through the other body's `connectedAnchor`; with `collideConnected` off the two bodies pass through each other on the web too (the engine used to only keep their events back), and with it on they collide on native platforms too (Box2D used to keep them apart regardless). The inspector shows the anchors each joint takes. Native welds, sliders and wheels keep the angle between their bodies as made. Saved values are unchanged.
- **View culling takes a 2-D body or character out of the simulation on both backends** (`Physics2DEngine.setBodyActive`): held where it is, keeping its velocity, touching and sensed by nothing until it is back. Natively it used to be made static and unfiltered meanwhile. A changed `RigidBody2DComponent.lockRotation` reaches the live body (`setBodyFixedRotation`) instead of making it again.
- **A 3-D collision grid edited while a scene plays reaches the running world** at the next update (`Physics3DWorld.setLayerMasks`); it used to wait for the next world. 3-D contact events are read into one buffer each update (`readEvents`), with no object per event.
- **Input** (just_inputs 0.2.0): a device plugged in or pulled out, and a change to a player's devices, scheme or overrides, takes effect at the next `update`; the control a rebind binds waits to be let go before it acts; after `attachGamepads`, Android's own gamepad key events no longer reach the keyboard.
- **Tiled maps** (just_tiled 0.5.0): Zstandard-compressed layers load; a layer whose data does not hold its width × height tiles is refused with a `FormatException` naming it; a TMJ map's object templates load.
- **3-D drawing** (just_graphics_engine 0.1.0): the scene renderer tells the renderer which engine frame it draws (`frame:`), so render targets age by displayed frames, and while the GPU is behind (`Renderer3D.isBusy`) it skips a frame, every view of one engine frame together, showing each view's last image. Without a GPU, the stand-in device keeps no log and decodes no texture. Cooked models are format 2: the game loads the model file in place of an older cook, and the editor cooks it again.
- **A package's renamed components and fields apply at every load** (just_game_engine_formats 0.3.0): `MigrationHooks.renamedTypes` and the new `renamedFields` rename a scene's components, a prefab instance's changes and the timelines kept inline whatever the file's format, the current one included, so a kit can rename a saved component at any time. `SceneLoader`'s `onMigrated` hears a current-format file a rename changed (`SceneMigrationResult.migrated`).
- `TagLibrary` and `PhysicsLayers` read and write their files through just_game_engine_formats' `TagsFile` and `PhysicsLayersFile`, the readers the editor and `just game check` use: a `version` that is not a whole number is a `FormatException` (it was a `TypeError`, or read as version 1), and a tag's name or description that is not text no longer throws. `TagLibrary.formatVersion` / `defaultPath` and `PhysicsLayers.formatVersion` / `defaultPath` are the files' own.
- **Streams through the audio engine**: `AudioSystem` opens an `AudioStreamComponent`'s stream with `AudioEngine.openStream` (just_audio_engine 2.0.0), so the channel's volume applies to it and it stops reporting `isPlaying` when it plays to its end; `AudioStreamComponent.stream` is set once the stream has opened. `Engine.dispose` no longer guards `AudioEngine.dispose`, which never throws now.
- `SimpleMovementComponent.action` is an input action field (`InputDefinitions.actionType`, was text); it saves and loads as before.

### Fixed

- **Assets**: a load cancelled by a release no longer takes another owner's count; JSON assets are measured once, when they load, and the memory total is kept as assets come and go; `release`, `unload` and `unloadAll` no longer dispose atlas pages the sprite systems still draw.
- **ECS and core**: a system added from another system's `initialize` is initialized; a system that throws no longer freezes the game view, its layers or plugins, and no longer causes a burst of catch-up steps; a service whose start replaces an earlier one no longer leaves the next unstarted; `BuiltInComponents.all` installs every feature's definitions even when the editor's list misses one; `ReactiveSystem`'s first update processes every entity, also when some are dirty; `ReactiveComponent.propertySignal` carries the new value; `LifetimeComponent.progress` is 1, not NaN, for a lifetime of 0.
- **Audio**: a sound stops as soon as its component or entity goes, also while the game is paused; a stop after a play asked while the entity was off wins; a stream whose backend fails is let go; sounds of entities destroyed while the engine is paused are let go.
- **Dialogue**: a choice set with nothing available is skipped instead of hanging the dialogue; restarting a runner keeps the dialogue active; a dialogue box made after the first line shows it; a trigger naming a missing graph logs instead of throwing; the manager no longer listens to, or disposes, signals it was given, and stops listening to a runner it lets go.
- **Input and navigation**: the values of actions that left with a replaced input asset are cleared; the flow field ignores a switched-off entity of the target's name.
- **Prefabs**: a prefab loaded twice at once waits for its nested prefabs, and a reload during a read reads again.
- **Rendering**: removing a post-process `ShaderComponent` switches its pass off at once, so it no longer draws with a disposed shader while the game is paused; `RenderingEngine.dispose` releases the frame images the screen passes drew from; 2-D lighting lets go of a lit frame's images, and its hold on the old scene, while it is off; removing `ViewCullingSystem` or a `CullStateComponent` shows again what was culled and wakes frozen entities; `TextRenderable` bounds are never inside out, and a `Line2DComponent`'s grow, not shrink, when its start lies past its end; shapes over about 4,094 units keep their material.
- **Sprites**: pivots are honoured; a backwards clip that does not loop replays instead of finishing at once; a signal listener can switch or restart a clip; a large frame step fires the frame events of every loop it passes; trimmed, rotated and flipped frames batch; the sprite systems hold their assets, and removing `SpriteLoadSystem` no longer disposes images entities still draw; TexturePacker names keep their dots; Aseprite `pingpong_reverse` and `repeat` play.
- **2-D materials**: effects keep their world size on shapes at any zoom; a missing or loading material file costs no exception per frame; a variant refreshes when its parent appears or changes; `Material2DLibrary` disposes only the images it owns.
- **Particles and effects**: force centres follow the emitter (`portal`, `magic`, `healAura`); `rain` uses its `width`; an emitter without a `duration` completes; opacity and tint apply, and a shader layer covers sub-emitters; renderers release their images; a composite effect calls its children's `onComplete` and `onLoopComplete`; a snapshot restore clears every effect first, also those of entities scheduled after it; a tint flash leaves no white tint.
- **Level maps**: on the web, cells left of or above a map's origin are stored, drawn and saved in the right chunk, and a layer near the origin no longer disappears; a map piece on a layer other than the first draws above that layer again; isometric tiles wider than a cell draw back to front across chunk borders, and tiles moved by their tileset's offset no longer pop in and out at the screen edge; a Tiled map's parallax origin is kept; changing tiles at runtime keeps every collision body it does not touch, and a moving map carries its bodies instead of rebuilding them every frame; removing `MapCollisionSystem` destroys the bodies it built, and adding one again no longer duplicates them; tileset images are disposed when replaced and with the runtime, and the painter's material batches with it; the Wang corner template's set icon is the all-terrain tile in any tileset width.
- **Tiled ramps**: a sharp-cornered body running off level ground over a ramp's crest caught on the vertical edge of the ramp's top tile, buried flush with the level ground (it stuck there on both physics backends), and every ramp tile had a seam and box corners at its surface. On an orthogonal map, for a kind merged by area (`solid`), a run of floor slopes is now one convex polygon with the whole cells beneath it and the level ground or slope down beyond its crest; the bodies still cover exactly what the tiles do, and a lone slope with nothing beside it is the triangle it was.
- **2-D physics**: a kinematic body moved by its transform no longer loses moves on updates that run no physics step (slow motion, high refresh rates); `CollisionStay2DEvent` fires once per physics step, never on an update with no step, and not for a pair that parted in that step; a body that first touched something from the side and then stands on it is grounded, and `groundNormal` follows the surface it stands on; 2-D joints are made in the step their bodies are, and a weld made again because a body was rebuilt holds the bodies where it did; `Physics2DQueries.overlapBox` tests shapes, not their bounds; rebuilding a body keeps its `Physics2DBodyRefComponent`.
- **3-D physics**: a teleported character starts from rest in the air instead of keeping its fall and ground; a joint whose connected body is its own entity makes no joint; reloading a model rebuilds the colliders made from it once, not twice.
- **3-D graphics**: clips and blends played backwards play from their end to their start, complete and count their loops, so exit-time transitions fire; a blend motion with a negative speed plays backwards; turning an Environment's Reflections off works with a skybox; a material variant whose parent was missing is drawn right once the parent exists or is previewed; a timeline's skeletal-clip block over an animator's blend tree hands the blend back when it ends, and scrubbing a looping block wraps its clip; registering a render provider in place of another rebuilds the entities it draws; 3-D views that stop drawing let go of their GPU surfaces; a missing material file costs no exception per shape per frame; a layered material's empty layer slot (`""`) is no layer — `Material3DLibrary.complete` no longer reads it as a file and throws, and drawing frame by frame no longer tries to read it.
- **Timelines and the animator**: an Activation track bound to its own entity (or a parent) no longer switches its player off for good, and a new Activation track starts with one block (`TimelineAsset.validate` warns about one with none); on a change of state the old state's timeline ends before the new state's clip is set, and a state without a timeline stops the previous one's; an animator that goes ends its state's timeline; an exit-time transition out of a state whose timeline loops fires once the timeline has gone round; a sprite blend tree plays its heaviest motion at the state's speed times the motion's; colour keys blend at an even pace with auto handles and ease with flat ones; `pause()` from an event handler ends the step on that event; `forwards()` / `reverse()` on a ping-pong's way back go the way asked; reloading a timeline file restarts the players that were playing; a camera shot reaching the end of a `once` timeline is released when the timeline finishes.
- **Cameras**: a switched-off manager camera's children no longer compete as ordinary cameras; orbit-follow and first-person rigs no longer change the target position later stages read; a lowest pitch above the highest, or a minimum zoom above the maximum, no longer throws every frame; orbit and first-person rigs hold while their target is missing and snap to one that appears late, and framing snaps to the first target it frames; the brain resets itself when its world is emptied, so a level restart starts with a cut; a camera's first frame is a snap for every stage (a damped confiner starts inside its bounds); group framing holds its zoom while its group is empty for a moment; noise holds during a hit-stop; the confiner keeps a rolled view inside its bounds; removing `CameraTriggerSystem` gives back its boosts; `GameCameraControls` follows zoom changes made elsewhere and a camera swapped in a rebuild; `OutputCamera.isRectVisible` accepts inside-out rectangles.
- **Storage**: the cache's in-memory binary fallback is held to a byte budget (`maxMemoryBinaryBytes`, 32 MB).
- **Definitions**: `EnvironmentComponent.skyboxBlur` declares its range (0 to 1), so an inspector no longer offers values it would clamp.
- **3-D outlines**: a selected skinned model's outline, and its faint x-ray, follow its pose; they were drawn in its bind pose.

### Performance

- Spawning or destroying entities no longer rebuilds and re-sorts the whole draw list: only what changed is updated (10,000 renderables with one spawn and one destroy a frame went from about 3–8 ms to about 1 ms).
- Flipped sprites batch, and trimmed or rotated atlas frames no longer break a batch; a 2-D material batch is built without a map or strings per draw, and material-drawn shapes are no longer JSON-encoded every frame.
- A level-map layer drawn through a 2-D material is no longer queued and uploaded every frame: it is drawn again with only the time moved on. Hiding cells rebuilds only their chunk's drawing; tall-tile layers are banded only when their own tilesets need it and rebuild without sorting; staggered and hexagonal layers send only the tiles in view.
- Collision stay and enter events are built only when someone listens (`EventBus.hasListeners`); rebuilding a 2-D body no longer churns the world's structure; collider debug outlines keep their paths.
- `OutputCamera.visibleBounds` under a 3-D camera is about 5× faster.
- Repeating parallax layers keep their image shader while they scroll.
- 3-D: the scene renderer looks the world over (shapes, render providers, lights, posing) once per frame, however many views it draws — an editor's split panes cost one look, not four; a collider matching a 3-D shape no longer makes a record every step (`Primitive3DComponent.solidKey` hands back the same key while the shape stays); idle or paused animated models are no longer re-sampled and re-skinned every frame (with no GPU, a frame only keeps their bounds up to date); a shape whose size or look animates keeps one mesh and one material instead of one a frame; render-provider rebuilds remove instances in one pass; the material override map is no longer copied per draw.

### Removed

- **The APIs deprecated in 2.0.0-dev.1**: `Engine.getSystem` (use `subsystem<T>()`) and `Engine.parallax`; the legacy `RenderingEngine` renderable path — `addRenderable`, `removeRenderable`, `renderables`, `renderableCount`, `layerCount`, `useSpatialIndex`, `markLayerOrderDirty`, `markSpatialIndexDirty` and `spriteBatchFactory` (use `RenderSystem(spriteBatchFactory:)`), with `RectangleRenderable`, `CircleRenderable` and `LineRenderable`; `onRenderBackground` / `onRenderOverlay` (use `backgroundHooks` / `overlayHooks`); `ParallaxSystem`, its subsystem and its `parallax` update task (put a `ParallaxComponent` on an entity); `TagComponent.tag` (use `tags`); `HierarchySystem` (every world keeps its hierarchy); `Entity.generation` and `Entity(generation:)` (ids are never reused); the unused lifecycle interfaces `ILifecycle`, `IUpdatable`, `IRenderable`, `IPausable`, `IEnableable` and `LifecycleStateMixin`; and `ViewCullingSystem`'s unused `gridCellSize`.
- `RenderingEngine.addManagedEmitter`, `removeManagedEmitter` and `updateManagedEmitters`, and the engine's `particles` update task: an emitter goes on an entity (`ParticleEmitterComponent`), which `ParticleSystem` updates.
- `SpriteSheet` (use an atlas); `ParallaxLayer.repeat` (use `repeatX` / `repeatY`); `offload` and `offloadUnit`; the `GameLoop` typedefs `UpdateCallback`, `RenderCallback` and `FrameCallback` (it takes `UpdateTask`, `VoidCallback?` and `FrameTask?`); `VelocitySignals` and `HealthSignals`, which tied the reactive layer to physics and gameplay; `TrackBindingKind` (use `EntityTargetKind`); `RenderingEngine.debugSpriteBatchCount`; `MaterialOverridesFieldType.all`; `Physics2DSystem.contactPoint` and `jointedPair`, and `ColliderGeometry.visualKeyOf` (compare `SolidShape2DSource.solidShape2D`).
- `TagDefinition.fromJson`: the tags file is read as a whole, by `TagLibrary.fromJson` (through just_game_engine_formats' `TagsFile.read`).
- `PhysicsJointBindingSystem.dartSpring`, with no replacement: just_physics_engine 2.0.0 takes springs in hertz and a damping ratio on both backends.
- `RaycastSystem` (`castRay`, `castRayAll`, `hasLineOfSight`), `RaycastColliderComponent`, `RaycastHit`, `RayTracer`, `RayTrace` and `RayTraceSegment`: rays go through the physics (`Physics2DQueries`), and bounces through `RayTracer2D`. With them go `ColliderDebuggerSystem`'s ray-collider outlines (`includeRaycastColliders`, and the colour that was `color:`).

## [2.0.0-dev.3] - 2026-10-24

What an animator or a timeline plays is runtime state: a scene saved while they run is the scene as it was authored.

- **Saved fields stay as authored**: `AnimatorSystem` no longer writes the fields a scene saves. An editor runs it while a scene is edited (ticking at 0), so characters animate there — and its next save used to write what the animator had chosen into the scene: a hero saved mid-jump (`clip: jump`, `loop: false`) because its `grounded` binding read false before anything had moved it. What it chooses now lives beside the authored fields and is never saved; the players read it in preference to them.
- `SpriteAnimationComponent`: `playingClip`, `playingSpeed` and `playingFlipX` (runtime) are what plays; `clip`, `speed` and `flipX` are what was authored. `switchClip` changes `playingClip`; `isDriven` says whether anything at run time has taken over; `release()` goes back to what was authored. `SpriteAnimationSystem` plays the `playing…` values.
- `AnimationPlayerComponent`: `playingClip`, `playingSpeed`, `playingLoop` and `isPlaying` (runtime) are what plays; `clip`, `speed`, `loop` and `playing` are what was authored. `play` and `playBlend` change the runtime ones; `isDriven` and `release({fade})` as on the sprite. `AnimationSystem3D`, `samplePlayer` and `SkeletalAnimationTarget` use them.
- `TimelinePlayerComponent`: `playTimeline` (an animator state's timeline) sets `playingTimelinePath`, and `forwards`, `reverse` and a trigger's restart set `playingSpeed`, leaving `timelinePath` and `speed` as authored; `TimelineSystem` plays those.
- When an animator goes — taken off, its entity switched off, given another graph, or its system removed — what it drove is handed back to what was authored (`AnimationTarget.release`, which `SkeletalAnimationTarget` implements).
- `SpriteClipTrack` and `SkeletalClipTrack` drive the same runtime values, so an editor's Timeline preview no longer leaves its scrubbed clip in the scene either; after their last block they go back to what played before — what was authored, unless an animator had taken over.

## [2.0.0-dev.2] - 2026-10-17

The 3-D Level Designer's runtime seams, prefab files for every scene, and materials for 2-D and 3-D.

- **Prefab files** (`*.prefab.json`): a scene entry can place a prefab — its changes kept as overrides, entities removed or added, components added or removed, prefabs nested. `PrefabLibrary.of(context)` loads them (`load`, `loadAll`, `loadScene`) and makes one at run time (`instantiate`); `Spawner.prefab` spawns one; `EngineContext.prefabs` is the seam an editor points at its project (`overrideLoaders(prefabs:)`). `SceneLoader.placeFromHome` places an instance's inner entities, kept in the prefab's space. What an entity came from is marked at run time (`PrefabInstanceComponent`, `PrefabLink`; never saved). Scene format 10.
- **Material files** (`*.material.json`): `MaterialLibrary` loads them for the 3-D renderer, maps in sRGB or linear by slot; `Primitive3D.material` draws a shape with one; `ModelComponent.materials` replaces a model's own materials by name, index or `*` (`MaterialSlots`). Texture coordinates natural, in metres or from the world; a layered material blends four layers by vertex colour.
- **2-D materials**: `Material2D` draws an entity's sprite — or a shape, drawn once into an image while it looks the same, one for each scale a frame draws it at (`ShapeSheets`) — through a 2-D material file (`*.material2d.json`): wave, scroll, palette swap, gradient map, greyscale, tint, flash, shine, outline, glow, drop shadow and dissolve, each a switch. A Level Map layer has one too (`MapLayerData.material`): water that scrolls and waves, lava that glows. `Material2DLibrary.of(context)` reads the files through the new `material2DText` seam (`overrideLoaders(material2DText:)`), resolves variants and shows unsaved edits (`preview`).
- **One draw per material**: every sprite sharing a material and a sheet is drawn in one `drawVertices` call through the engine's shader (`shaders/material_2d.frag`, declared in the pubspec), in the order the layers say; what differs per sprite — its frame, tint, place and an entity's own values (`Material2D.overrides`, `flash.amount`) — goes in a small image made each frame. It works the same under Impeller, Skia and on the web, where a shader per sprite would be slow (Windows) or wrong (one shader object read once a frame).
- **Screen materials**: `ScreenMaterial` (on the camera, or any entity; the highest `order` wins) draws the whole view through a 2-D material of the `screen` kind — pixelate, CRT, colour grade, gradient map, greyscale, scanlines, vignette (`shaders/material_2d_screen.frag`). `RenderingEngine.screenPass` (a `ScreenPass`; the engine installs `ScreenMaterialPass`) draws the frame into an image first: the game's drawing goes under it, overlay hooks from `RenderingEngine.screenPassOrder` (100: an editor's) over it, and it works on every renderer — unlike a post-process pass, which needs Impeller. `RenderHookChain.callRange` runs part of a chain; `RenderingEngine.pixelRatio` sets the image's resolution.
- **2-D lighting**: `Lighting2D` (one per scene: ambient light) turns it on; `Light2D` (point or spot: colour, intensity, radius, height, falloff, cone) lights the frame. Sprites, shapes and tile layers are shaded by their 2-D materials' normal maps (`normalMap`, turned and mirrored with the sprite; the shape is the sprite's own, and a map smaller than its sheet repeats across it, as a texture that tiles; green up, or down where `normalMap.directX` says so) and glow where `emissive`. `Lighting2DPass.showNormals` draws the normals the frame is lit by instead, as a normal map draws them: an editor's view of them. It is a screen pass (`Lighting2DPass`, first in `RenderingEngine.screenPasses`): the frame and its normals (`RenderSystem.renderNormals`, through `shaders/material_2d_normals.frag`) are lit by up to 16 lights in `shaders/lighting_2d.frag`; a scene without it pays nothing.
- **2-D shadows**: a `Light2D` that `castsShadows` is stopped by sprites and shapes with a `ShadowCaster2D`, and by Level Map layers that cast them (`MapLayerData.castsShadows`, `shadowDepth`): their shapes drawn into a mask (`RenderSystem.renderOccluders`), how far each light reaches every way found from it (`shaders/shadow_map_2d.frag`), soft edges from `Lighting2D.shadowSoftness`; a caster's own face stays lit `depth` units in.
- **Material values on the Timeline**: `Material2D.overrides`, `ScreenMaterial.overrides` and `MaterialOverrides3D.values` are `MaterialOverridesFieldType`s whose channels are the numbers a material may override (a pair as `key#0`, `key#1`), so a property track keys a hit flash, a dissolve, a glow or a sliding texture.
- `RenderingEngine.screenPasses` (a list, run in order, each from what the one before drew) replaces a single screen pass. Where layers can be filtered (Impeller), the last passes that can be filters (`ScreenPass.filter`; `ScreenMaterialPass` can, `Lighting2DPass` cannot) filter a layer the frame is drawn into instead of drawing from an image of it (`ScreenPassPlan`, which the material editor's preview uses too): a lit scene under a screen material no longer draws from images of images, which filled the GPU's memory on Windows.
- `RenderingEngine.drawInterval`: the least time between two frames a `GameWidget` draws (null, the default, draws every frame). The game goes on running every frame; only drawing is spared, for a view hidden behind something — a full-screen menu, an editor's window.
- `RenderSystem(clock:)` gives moving effects their time (`engine.time.totalTime` by default); `RenderContext.time` hands it to render items.
- **Material variants**: `MaterialLibrary` draws a material that names a `parent` over its parents (`fileOf` is the resolved material, `sourceOf` the file as saved, `problemsOf` a missing parent or a loop); a parent saved again changes its variants.
- **Unsaved edits in the scene**: `MaterialLibrary.preview(path, file)` draws a material as an editor holds it — what uses it, its variants and the layered materials it is a layer of follow — until `endPreview`.
- **An entity's own material values**: `MaterialOverrides3D` (saved with the entity) lays values over the material files its shape or model is drawn with — a glow, a colour, how the maps repeat (`MaterialFile.animatableKeys`); `gpuOf(path, overrides:)`.
- **Transparency as the file says**: opaque, cutout (`alphaCutoff`) or blend; `opacity` counts only when it blends. A material file's maps can be moved (`offset`) and turned (`rotation`), and its occlusion map weakened (`occlusionStrength`).
- A material file saved again is drawn as it was until the new one is read, instead of the shape's own look in between; only what uses a file is made again when it changes.
- **Render providers**: `RenderProvider`, `RenderProviders.of(context)` and `RenderProviderOutput` let a package draw its own components as meshes and instance batches, built again only when its revision changes.
- **Editor aids in the renderer**: `SceneEditorAids` (what is hidden, the selection's outline, view modes, a slice plane, views to skip), `Camera.inSpace`, `Graphics3D(keepEdges:)`; up to 8 render surfaces.
- **Collision**: `SolidMesh` (triangles) and `SolidHeightField` (with holes) are parts a `SolidShapeSource` can give a `Collider3D` set to match its shape.
- **Collider outlines only when asked for**: `PhysicsSystem.drawsOutlines` (off by default, debug builds only) and `outlineFilter` (which entities). A game running in debug is no longer drawn with every collider outlined; the editor turns them on while a scene is edited.
- **A blend of one clip at two speeds keeps its stride**: motions of the same clip (a walk slowed below its pace and at it) now play it at their speeds' weighted mean, so its feet keep to the ground between them; before, their lengths were weighted, playing it too slowly (a walk's feet slid up to 6%, a crouched walk's 17%). Blends of different clips are timed as before.
- Requires just_game_engine_formats ^0.2.0, just_physics_engine ^1.5.0 and just_graphics_engine ^0.1.0-dev.2.

## [2.0.0-dev.1] - 2026-10-15

A dev release of 2.0.0, a breaking release. The engine is now an object a game creates, initializes and disposes, with its own registries, loaders and world. Levels are JSON scenes described by component definitions that the game and an editor share. Cameras, input, sprites, tile maps, animation and the transform hierarchy were rebuilt, and the game services moved to a package of their own. 3-D graphics (drawn by just_graphics_engine) and 3-D physics (on Jolt) are there to opt into, on transforms, cameras and render and culling seams built for both. A 2-D game draws, moves and saves as before, and carries none of the 3-D.

Depend on it with `just_game_engine: ^2.0.0-dev.1`: a `^2.0.0` constraint does not pick up a dev release.

**Upgrading from 1.6? Read [MIGRATION.md](MIGRATION.md)**, which has the full lists of removed, renamed and deprecated APIs. Scene files saved by any earlier version still load: they are migrated in memory, format 0 to 9, and nothing on disk changes until you save.

The engine has 1,874 passing tests.

### Breaking changes

- **Lifecycle**: `Engine()` is an ordinary constructor (`Engine.instance` and `resetInstance()` are gone); `initialize()` throws `EngineInitException` and undoes what it built; `dispose()` is async and final; subsystem getters throw `EngineNotReadyError` outside that window ([engine setup](MIGRATION.md#engine-setup-and-lifecycle)).
- **Game services** (achievements, auth, leaderboards, currency, inventory, ads) moved to `just_game_services` (not yet published) and are opt-in through `EngineConfig(services: ...)` ([game services](MIGRATION.md#game-services)).
- **Physics**: `PhysicsSystem(engine.physics)` replaces the 1.x solver and `PhysicsBridgeSystem`. `PhysicsBodyComponent` is split into `RigidBody2D` (how a body moves) and `Collider2D` (its shape), with the names, defaults (friction 0.5, no bounce, damping 0.05, and a mass worked out from the collider when it is 0) and events (`CollisionEnter2DEvent`, `SensorEnter2DEvent`, …) of the 3-D bodies; a collider alone is a static body. The joints are `DistanceJoint2D`, `FixedJoint2D`, `SliderJoint2D` and `WheelJoint2D`. A body has one `bodyType` and a named `layer` (0–15) with `collidesWith` instead of category and mask bits, and its collider follows the entity's scale ([physics bodies](MIGRATION.md#physics-bodies)). Saved scenes keep every old setting.
- **Transforms**: `rotation` is `angle` and `rotationX` / `rotationY` are `eulerX` / `eulerY`. Every `World` runs the hierarchy, and destroying a parent destroys its children ([transforms](MIGRATION.md#transforms), [hierarchy](MIGRATION.md#the-transform-hierarchy)).
- **Cameras** are virtual cameras and a brain; behaviours, `CameraFollowComponent`, springs, shake and `worldBounds` are removed ([cameras](MIGRATION.md#cameras)).
- **Input** comes from `just_inputs`: `engine.input` is an `InputService`, and `InputComponent` reads actions by name ([input](MIGRATION.md#input)).
- **Moved or replaced**: in-game UI components went to `just_ui_editor`, the Tiled components to `LevelMapComponent`, and the legacy animation system and scene graph to sprite animation, timelines and `SceneLoader` ([in-game UI](MIGRATION.md#in-game-ui), [level maps](MIGRATION.md#tile-maps-and-level-maps), [sprites](MIGRATION.md#sprites-and-animation), [scenes](MIGRATION.md#scenes-and-saving)).
- **No global instances**: localization and effect types live on `engine.context`, and asset loaders take `assets: engine.assets` ([localization](MIGRATION.md#localization), [assets](MIGRATION.md#assets)).
- **Imports**: widgets are in `package:just_game_engine/widgets.dart`, and re-exported packages use `show` lists ([imports](MIGRATION.md#imports)).
- **Draw order**: `RenderSystem` sorts by `LayerComponent` and draws particle emitters itself ([draw order](MIGRATION.md#draw-order)).
- **Storage**: the engine keeps its own storage file and prefixes cache keys; entries written with `setString` / `setJson` before 2.0 are not read ([storage](MIGRATION.md#storage-and-the-cache)).
- **Removed and renamed**: the networking stubs, the Steam and Epic providers, the `Reactive*Component`s and the particle `shape` / `gravity` deprecated in 1.6, and `AudioListenerComponent`'s fixed `forwardX` … `upZ` directions (the entity's rotation, `atCamera` and `faceCamera` say where the listener is and which way it faces); `AssetBundle` is `GameAssetBundle`, `typedef Easing` is `EasingFunction` and `SystemPriorities.tileMap` is `levelMap` ([removed](MIGRATION.md#removed-apis), [renamed](MIGRATION.md#renamed-apis)).
- **Audio is played and controlled by calls, not components**: `AudioPlayComponent`, `AudioPauseComponent`, `AudioResumeComponent` and `AudioStopComponent` are gone. `AudioSystem.playOneShot(...)` plays a sound once, and `play()`, `pause()`, `resume()` and `stop()` on an `AudioSourceComponent` or `AudioStreamComponent` control it (`AudioRequests`), so a sound no longer changes the world's structure twice. The system no longer clears `playOnAdd` when it starts a sound — it remembers what it started — so a scene an editor saves keeps its sounds starting ([audio](MIGRATION.md#removed-apis)).
- **A switched-off parent switches off its subtree**: queries, tag lookups, `findEntityByName` and the engine's systems go by the new `Entity.isActiveInHierarchy`; each entity's own `isActive` (the saved Enabled flag) is kept as it is ([behaviour](MIGRATION.md#behaviour-you-may-notice)).
- **Requires** Flutter 3.47.1 or newer, the first stable where Flutter GPU can be switched on in Windows and Linux release builds (for just_graphics_engine). Every app builds the renderer's shaders; a 2-D game never loads them.

### Added

- **3-D graphics** (`package:just_game_engine/graphics_3d.dart`): `EngineConfig(graphics3D: Graphics3D())` gives the engine `ModelComponent`, `LightComponent`, `EnvironmentComponent`, `AnimationPlayerComponent`, `SocketComponent` and the shapes `Cube3D` to `Polygon3D` (base `Primitive3D`), saved in scenes and drawn from the engine's camera by just_graphics_engine on Flutter GPU (`GraphicsSceneRenderer`, `GraphicsModels`, `GraphicsShapes`, `AnimationSystem3D`, `SkeletalAnimationTarget`, `SkeletalClipTrack`). Physics bodies and characters are drawn between their last two poses. A game without a `Graphics3D` is 2-D only: no GPU device, no shaders loaded, and a scene holding a 3-D component fails to load with an `UnknownComponentTypeException` whose `builtInHint` says how to turn 3-D graphics, or 3-D physics, on. Where Flutter GPU can't draw, the game runs anyway, the 3-D view shows a note, and `Graphics3D.unsupportedReason` and `onUnsupported` say why. `engine.graphics3D` is the one given; it starts before the game's own services.
- **3-D physics** (`package:just_game_engine/physics_3d.dart`): `EngineConfig(physics3D: Physics3D())` gives the engine `RigidBody3D`, `Collider3D` (box, sphere, capsule, cylinder, convex hull, mesh, height field, or matching a 3-D shape), `CharacterBody3D` and the joints `FixedJoint3D`, `PointJoint3D`, `HingeJoint3D`, `SliderJoint3D`, `DistanceJoint3D` and `SixDofJoint3D`, stepped by `PhysicsSystem3D` on Jolt Physics (just_physics_engine's `JoltPhysicsEngine`), with `CollisionEnter3DEvent` and the rest, `Physics3DQueries` and the camera's `CameraCollisionStage`. A game without a `Physics3D` is 2-D only and its release build carries none of it; the world is made only with the first 3-D body. The app's pubspec builds Jolt (`hooks: user_defines: just_jolt: build: true`); where 3-D cannot run, `initialize()` fails with a `Physics3DUnsupportedError` (`Physics3D.isSupported` asks first). `engine.physics3D` is the one given.
- `ModelAsset` and `ModelGeometry`: what the engine knows about a 3-D model (bounds, mesh names, CPU triangles for picking and mesh colliders). A renderer registers the loader for `AssetType.model`.
- `SolidShapeSource` and its convex `SolidPart`s (`SolidBox`, `SolidSphere`, `SolidCapsule`, `SolidCylinder`, `SolidHull`): a component whose look is a solid of known shape says so, and a physics package gives a collider that same shape (just_graphics_engine's 3-D shapes, and a `Collider3D` set to match the shape).
- **Saved formats in pure Dart**: `SceneFormat` and its migrations, `TimelineFormat`, `AnimatorGraph` and `UnsupportedFormatVersionException` now live in [`just_game_engine_formats`](https://pub.dev/packages/just_game_engine_formats), so the editor and the `just` command-line tool migrate files with the engine's own code. The engine re-exports them: no import changes. New there: `SceneStarters` (what a new level starts from), `SceneManifest` (`scenes.json`) and `SceneNames` (the naming rules).
- **The engine object**: `EngineConfig` (`defaultSystems`, `extensions`, `services`, `createRendering`, `createAudio`, and `createPhysics`, which makes `engine.physics`, the 2-D physics engine; null keeps the standard one, native Box2D or pure Dart on the web), `DefaultSystems.all` / `headless`, `Engine.stateListenable`, `Engine.cursor` (the mouse cursor `GameWidget` shows over the game; `SystemMouseCursors.none` hides it for mouse-look), and `EngineContext`: one engine's definitions, field types, migrations, loaders, signals and localization, which a package extends through a `ContextExtension`.
- **A per-frame phase.** `FrameSystem`: a `System` that also implements `frame(deltaTime, alpha)` runs once per rendered frame, after the frame's fixed updates and before it is drawn (`World.frame`, `GameLoop.onFrame`, `SystemManager.registerFrameTask`/`runFrameCycle`). Systems that don't implement it pay nothing.
- **Services, plugins and widget layers**: `EngineService` and `ServiceHost`; `EnginePlugin`, updated even while paused; `GameLayers`, which draw real Flutter widgets over the game; `GameWidget.overlay`.
- **Scenes**: a `ComponentDefinition` describes a component's fields, save format and editor hints once, for the game and an editor alike. `SceneLoader` loads scenes and the `scenes.json` manifest. Scene format 9, with step-by-step migrations (`MigrationHooks`, `MigrationResult`); files from a newer engine are refused with `UnsupportedFormatVersionException`.
- **Level maps**: `LevelMapComponent` (inline, a `.map.json`, or a Tiled `.tmx` / `.tmj`), all four Tiled orientations, sparse chunked layers drawn among the sprites, merged collision bodies (`MapCollisionSystem`), entities on map layers, run-time edits through `LevelMaps.of(...)`, Wang fills, `TiledInterop`, and a built-in `basicShapes` tileset.
- **Sprites and animation**: `SpriteComponent` and `SpriteAnimationComponent` play TexturePacker and Aseprite atlases; `AnimatorGraph` (`.animator.json`) state machines read velocity, health and other bindings with no code, crossfade a transition over its `duration` on targets that can blend, and weigh several clips in a state's `blend` tree by one or two parameters (`AnimatorBlendTree`, `AnimatorBlendMotion`, `AnimatorBlendType`; a sprite plays a blend tree's heaviest motion and always cuts); one `Easings` table.
- **Animation targets**: `AnimationTarget` and `context.animationTargets`. An entity with an `AnimatorComponent` and no sprite plays its graph on the first registered target that drives it (just_graphics_engine registers a model's skeleton).
- **Timelines**: `TimelineAsset` and `TimelinePlayerComponent` with property, sprite-clip, camera-shot, audio, activation, nested and event tracks, each bound to `self`, a name or a tag; `TimelinePlayback` for editors. `TimelineTrackOffer`: a kind of track can say what an editor's Add track menu calls it and how to make an empty one (`TimelineTrackKinds.register(offer:)`, `offerFor`, `offered`); the engine's own kinds, but the field-bound property track, are offered.
- **Cameras**: `VirtualCameraComponent` and `CameraBrain` with blends, stages (framing, dolly, group framing, noise, impulses, confiner) and manager cameras (state-driven, blend list, mixer).
- **3-D camera rigs**: `OrbitFollowComponent` (a third-person camera circling its target, turned by `yaw`/`pitch`), `FirstPersonComponent` and `LookAtComponent`, with their stages (`OrbitFollowStage`, `FirstPersonStage`, `LookAtStage`), definitions and `cameraForward`/`cameraAnglesOf`.
- `CameraBrain.updateMode`: `CameraUpdateMode.frame` runs the brain once per rendered frame, following targets blended between their last two fixed updates (`CameraBrain.sampleTargets`, `CameraStageContext.targetPosition3`, `targetRotation` and `alpha`), so a camera follows a body smoothly at any frame rate. `fixed` is the default.
- `CameraRegistries`: the camera stages and managers are one set per `EngineContext` (`CameraRegistries.of(context)`), so a kit's extension registers its stages once for every brain of an engine. A `CameraBrain` made on its own keeps a set of its own.
- **Input**: actions from an input asset across keyboard, mouse, gamepads, touch and on-screen controls; local multiplayer; rebinding saved per player. Input keeps running while the game is paused. `LookActions`, `LookInput` and `LookSettings` (just_inputs) are re-exported: a 3-D game's camera reads its look through them.
- **Pointer lock** for mouse look (Windows, from just_inputs; `PointerLock` is re-exported): `engine.input.pointerLock` holds the mouse in the window and feeds its raw movement to the look actions, and with `engine.input.lockPointerOnClick` a mouse click on `GameWidget` takes hold. Escape lets go, whatever widget has the keyboard — `GameWidget` keeps every key, so a game's own Escape handler above it never saw one.
- **3-D sound.** An `AudioSourceComponent` with `is3d` is heard from where its entity is: full volume within `minDistance`, silent beyond `maxDistance`, faded between by `rolloff` (`AudioRolloff`), with `dopplerLevel` and `farCutoff` (muffling with distance) — saved in scenes, all of them, with `channel` and `pan` (an older scene loads with the defaults). Changing them on a playing source applies at once. `AudioSystem.playOneShot(position:, spatial:)` does the same for a one-shot. `AudioSpatial`, `AudioRolloff` and `AudioSpatialMix` are re-exported.
- **The listener** (`AudioListenerComponent`, saved in scenes): at its entity and facing the way the entity's rotation turns the world's forward, or from the output camera — `atCamera`, `faceCamera` (a third-person game puts it on the player, facing like the camera). With no listener, the camera hears. `AudioSystem` takes the `camera` (the default systems pass the engine's).
- **Tags, targets and spawners**: `TagComponent` holds a set of tags behind a world index (`findTagged`); `EntityTarget`, `Spawner`, `SpawnPoints` and the project's `TagLibrary`.
- **Rendering**: `LayerComponent` draw order, `RenderHookChain`, `RenderPass`, `ParallaxRenderSystem`, opt-in shape batching and view culling (`ViewCullingSystem`), and `RenderStatsSink`. `FrameView` carries the view's `frustum`, `cameraPosition` and `cameraForward`, and the game loop's `interpolation` (`RenderingEngine.interpolation`, set by `GameWidget` every tick).
- `ViewCullingSystem` culls by frustum when the camera is in space (`isPlanar` false): an entity's box is the union of its components' 3-D extents, placed by its full transform; out of view it stays active within `activeDistance`. A 2-D camera culls by its rectangle.
- **Ready for 3-D**: `WorldAxes`, Euler and quaternion transforms (2-D code keeps a plain `angle`), the hierarchy inside `World.update`, a camera with depth, pitch, yaw and a perspective lens, and the `SceneRenderer`, `ViewVolume` and `SpatialIndex` seams. See [ARCHITECTURE.md](ARCHITECTURE.md).
- **Previous poses for 3-D render interpolation**: `TransformComponent.captureCount` (how many times the previous pose was captured, so a renderer can tell a fresh previous pose from a stale one), `previousRotationInto` (the captured rotation whether the transform was planar or not), `capturePreviousWithRotation` (for a mover whose entity gameplay turns before the step) and `interpolatedToWorldInto` (the matrix between the previous pose and the pose). `World.updateCount` counts updates.
- **Physics and gameplay**: distance, fixed, slider and wheel joints, joined to the body an `EntityTarget` names; `SimpleMovementComponent`; `PhysicsLayers`, sixteen named layers and a collision grid in `assets/project/physics.json`; `Collider2D` shapes (box with rounded corners, circle, capsule, polygon, segment, chain, and `matchShape`, which follows what the entity draws) with their own offset, rotation and scale; `RigidBody2D` `friction`, `gravityScale`, `lockRotation`, `continuousCollision`, `canSleep`, initial velocities, ground contact, velocities read back and forces from code (`addForce`, `addImpulse`, `setVelocity`, …); `CollisionStay2DEvent` (opt-in); `Physics2DQueries` (rays, circle casts, overlaps by layer); `ColliderGeometry`. **`CharacterBody2D`**, the 2-D twin of `CharacterBody3D`: a capsule or a box gameplay moves (`moveVelocity`, `jump`) that walks slopes up to a steepest angle, climbs steps, keeps to the floor going down, rides moving platforms, stands on one-way platforms and jumps up through them, and pushes dynamic bodies — the same on native Box2D and on the web (just_physics_engine's `CharacterMover2D`). A `RigidBody2D` of `mass` 0 weighs what its collider's area says (`PhysicsSystem.autoMassPerSquareUnit`: a 100 × 100 box weighs 1000 kg, as a 1 m cube does), and a `CharacterBody2D` 70 kg.
- The package declares all six platforms and builds for the web with dart2js and dart2wasm.
- **An entity keeps its components in its own order**: `Entity.components` lists them as they were added — a scene's entity as its file lists them — rather than in the order of the archetype it shares with every entity of the same types, which was whatever came first. `Entity.reorderComponents(types)` rearranges them (an editor's inspector does) and `Entity.componentTypes` reads the order. A scene saves it. Systems find components by type, so nothing runs differently.
- **Hot reload, for an editor**: `EngineContext.refreshDefinitions()` puts every component definition in place again as the code now makes it — the engine's own, then each installed `RefreshableExtension`'s — so an editor shows a field added to a component without a restart. `ComponentDefinitionRegistry.refresh` replaces by type and leaves a project's deliberate replacement alone (`register(override: true)`, or one an `ifAbsent` registration found in place). `World.sortSystems()` puts a changed `System.priority` in effect. The engine's definitions (`CoreDefinitions`, `CoreComponentSchemas`, `CameraDefinitions`, `LevelMapDefinitions`, `TimelineDefinitions`) are getters rather than `static final`s, which a hot reload never rebuilds; read one through `context.definitions` where its identity matters. A game never calls any of this.
- **Query versions**: `World.queryVersion(types)` moves only when what that query matches may have changed (an entity with those types made, destroyed, given or rid of a component, or switched on or off), so a system rebuilds what it keeps per entity only when its own queries change. It replaces a world-wide structure counter that moved on any change at all.
- **Audio control**: `AudioSystem.playOneShot(clipPath, ...)` (flat, or placed in 3-D with `position` and `spatial`), the `AudioRequests` `play()`, `pause()`, `resume()` and `stop()` on sources and streams, and `Engine.suspendAudio()` / `resumeAudio()` / `isAudioSuspended`, which `GameWidget` calls as the app goes to the background and comes back. A timeline's audio track plays through `TimelineAudio.viaAudioSystem`.
- ECS helpers: `Entity.isActiveInHierarchy`, `Entity.getComponentByType`, `World.profiling` and `SystemManager.profiling` (on by default except in release builds), `System.profileName` (the stats key; override it for readable names in web release builds), `TransformComponent.setPreviousPose` and `previousIsPlanar`, `ComponentDefinitionRegistry.revision`, `EntitySpatialGrid(maxCellSpan:)`, `ReactiveSystem.unwatchEntity` / `unwatchAll`, and `TimeManager.unscaledTotalTime`.
- `Signal` and `Computed` from `just_signals` are re-exported: the reactive wrappers return them.
- **Dialogue (Yarn)**: `<<set $x to v>>` and `<<declare $x = v>>`; option conditions `-> text <<if cond>>`; Yarn escapes (`\#`, `\{`, `\}`, `\<`, `\>`, `\\`, `\[`, `\]`, `\/`); `{$var}` in speaker names and command arguments, and quoted command arguments kept whole; expressions with `and`, `or`, `not`, `xor`, `eq`, `is`, `neq`, `gt`, `gte`, `lt`, `lte` and `+ - * / %`, in Yarn's precedence (`TokenType.commandDeclare`, `SetStatement.isDeclaration`).
- Physics: `PhysicsSystem.scaleTolerance` and `PhysicsSystem3D.scaleTolerance`, `ColliderGeometry.inertiaOf`, `PhysicsJointBindingSystem.dartSpring`, `Physics3D.reloadModel` (a model loaded again rebuilds its mesh and hull colliders; `Graphics3D` calls it), `ColliderShapes3D.forgetModel` and its cache limits.
- 3-D and rendering: `ShapeValues` with `Primitive3D.writeShapeValues` / `writeMaterialValues` (a custom shape may override them to skip building its key each frame), `GraphicsShapes(inUse:)`, `AnimationPlayerComponent.fadingFromSpeed` / `fadingFromLoop` / `fadingFromSpeeds`, `AssetManager.unregisterLoader`, `CameraStageRegistry.revision`, `SpriteAssetLoader.callerDisposesImages`, and an opt-in `CircleParticleRenderer(batched: true)` that draws every circle in one atlas draw.
- `LocalizationManager.hasTable` and `tagOf`; locale tags keep their script (`zh_Hans`). Timelines: `TimelineContext.endsAt` and `BlockTrack.blockAt(includeEnd:)`. `Sprite.tintedAlpha` and `SpriteAtlasPage.dispose`.

### Changed

The full list is in [MIGRATION.md](MIGRATION.md#behaviour-you-may-notice). The ones most likely to matter:

- Entity ids are never reused, `Component.onDetach` always runs, switching `isActive` takes effect at once, and `CommandBuffer` applies commands in the order they were queued.
- Damping slows only a dynamic body, as in 3-D: a kinematic one (a moving platform) keeps the velocity it is given. Box2D slowed it as well.
- Bundle assets are no longer copied into the persistent cache, and `CacheManager.clearAll()` clears only the engine's own keys.
- Sprite batches honour each sprite's `filterQuality`, mirroring and stretch; `RenderingEngine.stats` count the whole frame.
- Wind and noise particle forces give the same values on every platform and advance once per frame, not once per particle.
- Shader effects are skipped with one log line where they are unsupported (the web, Skia) instead of throwing every frame.
- `GameWidget` resumes only a pause the app lifecycle caused, and wires up an engine that finishes initializing after the widget is built. Its FPS badge keeps clear of a phone's status bar and notch.
- `AudioSystem` is a `FrameSystem`: playback starts and stops on the fixed step, but where the listener and 3-D sources are is read once per rendered frame, after the camera has moved. The engine's `audio` task is a frame task, run last, so every 3-D sound is placed once a frame with what moved; it is not an update task.
- `AudioSystem` stops a source's sound when the component or its entity goes (a picked-up coin's sparkle used to play on), and when it is removed; a sound that plays to its end sets the source's `handle` back to null. Nothing plays before the audio engine has started: sources and streams wait (on the web, for the first key or tap, so they don't start a browser's audio context early, silent), and a one-shot asked for before then is dropped.
- `just_audio_engine` ^1.1.0: 3-D sound worked out the same on every platform, one platform call a frame, the master volume applied once; package assets play, and hot restart, `setLoop`, `cancelFade` and iOS work (see its changelog).
- The engine's lifecycle lines (initialized, started, a system registered, disposed, …) print only in debug builds; warnings and errors still print in every build.
- `lib/` no longer imports `dart:io` (except, conditionally, to find its storage folder) or depends on `web`.
- Children of moving bodies are drawn between their last two poses with their parent: `RenderSystem` interpolates every transform whose previous pose was captured in the last step (`captureCount`), and the hierarchy gives a child its previous pose from its parent's. It also settles again after the frame phase, so children of what moved in `frame()` follow in the same frame.
- While the engine is paused, game time (`TimeManager.totalTime`, `deltaTime`) stands still, audio still updates (a volume changed in a pause menu is heard at once), and camera effects such as `ScreenFadeEffect` and `LetterboxEffect` run on real time; the `camera` update task is gone. The per-frame phase gets the frame time clamped to `maxDeltaTime`.
- `RenderSystem` is a `FrameSystem` and takes its interpolation from the frame phase; the engine, not `GameWidget`, sets `RenderingEngine.interpolation`.
- A switched-off entity's sound pauses and plays on when it is switched back on; a volume change on a playing source or stream is heard.
- Systems of equal priority run in the order they were added, adding a system twice does nothing, and systems and plugins can be added or removed while they run (a system may remove itself).
- `Entity.components` is an unmodifiable `List`; `Archetype.getColumn` and `entityIds` are `@internal`.
- Profiling timings (`systemTimesMs`, `lastUpdateMs`) are taken only while profiling is on, so release builds skip them.
- **Physics events are per pair of entities**: a chain or compound collider sends one enter and one exit, an end and a begin in the same update cancel, and a body rebuilt because its collider, scale or sensor flag changed keeps its contacts instead of entering again. Scale changes smaller than `scaleTolerance` do not rebuild a body. 2-D joint springs are hertz and damping ratio on every backend; slider and wheel axes are in the joint entity's space. A kinematic `RigidBody2D` moved through its transform carries what stands on it. Torque and angular impulses turn a 2-D body by its rotational inertia.
- A clip fading out keeps its own speed and looping; set `speed` / `loop` for the new clip after `play()`. `CameraState.lerp` extrapolates outside 0..1, so blends with overshooting curves overshoot. `PlayerScratch` and `samplePlayer` are no longer exported.
- A sprite's tint alpha multiplies its opacity, as a shape's does (it was ignored). An entity without a `LayerComponent` is ordered by its renderable's own `layer` and `zOrder`; the built-in shapes' renderables are on layer 0. `Renderable.ySort` sorts within its layer (after the rest of its layer and zOrder, by world y), keeps its `ShaderComponent` and batches.
- Post-process passes and motion blur include the background colour and parallax.
- A timeline block that reaches the end of a `once` (or ping-pong) timeline holds there, so an activation, sprite clip or camera shot stays as the timeline left it.
- Dialogue conditions follow Yarn: `!` binds tightest, and anything unreadable (bare words, `visited()`, trailing text) is false, with a debug message. A `<<set>>` that assigns nothing is a `YarnParseException`. Localization tables for the same locale and namespace merge, and a fallback such as `en_US` also falls back to `en`.
- On the web the engine's storage keys sit beside `JustStorage.standard()`'s rather than among them, so an app's own `clear()` leaves the engine's cache and settings alone.
- A scene with a value of the wrong type fails with a `FormatException` naming the entity, component and field (the world is left untouched); a loop of parents in a scene is cut, with a debug message.
- `AssetManager` keeps assets by path and type (an atlas and its JSON are two), and `unload(path)` unloads every type at the path; a load that `unload`, `unloadAll` or `dispose` overtakes is not kept; `acquire` counts at once, so a `release` while loading counts.

### Performance

Drawing 10,000 shapes went from about 19.5 ms to 12.9 ms a frame, and 2,000 physics bodies step and sync in 1.56 ms (`test/perf/transform_hot_path_test.dart`, Windows, debug JIT). Shapes cache their paints and paths, `RenderSystem` iterates archetype columns and batches sprites with `drawRawAtlas`, queries are invalidated per archetype, and audio positions are sent only when they change. A 2-D physics world with no bodies is not stepped (`PhysicsEngine.bodyCount`). With query versions, spawning and removing unrelated entities no longer makes systems rebuild: preparing 10,000 shapes for drawing while other entities come and go went from 5.3–6.5 ms to about 0.5 ms a frame. Audio one-shots no longer change the world's structure. Release builds skip the per-system timings. The 3-D scene renderer keeps what still stands across structural changes and checks shapes, lights and the environment without allocating; each socket parent is posed once per update. Particle colours no longer allocate per particle, timeline vector channels skip the save codec, the camera brain caches each camera's pipeline, sprite systems look each sprite up once, and the physics systems find each body's shape source once per change instead of every step.

### Fixed

- **Rendering**: batched sprites drew above every layer, and mirrored ones vanished; `ParticleEmitterComponent` emitters, and `RenderableComponent` subclasses without `componentType`, were never drawn; a replaced `ShaderComponent` kept its disposed shader; sprite batches, images and shaders leaked.
- **Physics**: changing bounciness, damping, friction, `isSensor` or `shape` at run time reached only the Dart side of a native Box2D body; static bodies shook after a scene load; the collider outline ignored the body's turn; a weld joint was not remade when its anchor changed; wheel joints without native support were a slider; `RaycastSystem` missed default-sized colliders, and `ColliderDebuggerSystem`'s filters also hid raycast outlines.
- **Cameras**: a standby blend list did not start over when it went live again; emitting the same `CameraImpulse` twice doubled it; `DollyPath.closed` and `CameraRigMemory.reset()` were wrong.
- **Maps, animation and timelines**: Aseprite ping-pong tags showed a frame twice; hidden Tiled image layers imported as visible, without their parallax and tint; `TileChunkData` took any number of cells; hidden cells could change without a redraw; `AnimatorComponent.getFloat`, `getInt` and `getBool` misread parameter types; `TrackBinding.fromJson` and `KeyCurve.numberAt` mishandled some values.
- **Audio**: 3-D sources were panned as well; a stream's fade-in did not start from silence; `.flac` and upper-case extensions went undetected; every sound effect played on the sfx channel, whatever its component's `channel` said.
- **Dialogue**: `autoAdvance` never ran; `YarnParser` silently cut nodes short on malformed `<<if>>` blocks (now a `YarnParseException`); `DialogueBoxWidget` leaked its old runner's listener.
- **Game loop**: two `GameWidget`s showing one engine ran the game about three times too fast (each frame is now counted once, by the vsync frame's timestamp); music and sounds kept playing when the app went to the background; with the dev terminal open, a key held as it opened stayed down; a service added to a running engine and disposed before its `start()` finished was never stopped.
- **ECS**: adding or removing a system or plugin while they ran threw; equal-priority systems lost their order past 32 systems; listing an entity's components while it changed showed another entity's; a parent cycle hung the hierarchy (it is now refused with an `ArgumentError`); `TransformComponent(scale:)` kept the caller's vector; one failing command dropped the rest of a `CommandBuffer` batch; `ReactiveSystem` leaked listeners; `EntitySpatialGrid` broke on NaN or huge bounds; `destroyAllEntities` left parent links bound.
- **Saving and loading**: `CacheManager`'s `maxBinaryEntries` never evicted anything; two `initialize()` calls opened the stores twice, and a `dispose()` during `initialize()` left the database open; `ComponentDefinitionRegistry` kept a stale by-type entry after an override or `unregister`, let an alias shadow a real type, and stopped refreshing the built-ins after they were registered twice; a gradient with one colour or mismatched stops threw on every paint; an enum overriding `toString` saved its display text; `SceneLoader.loadManifest` broke on a non-string entry; `AssetScope.dispose()` during an acquire leaked a count.
- **Effects**: cancelling from an effect's own callback dropped or repeated others, and `cancelAll()` there threw; a looping effect fast-forwarded lost its phase; a fade along an overshooting easing ended off target; an absolute `PathEffect` never reached its waypoints; `ScaleEffect` flipped mirrored entities; `PredictionEffectRuntime` duplicated effects on a second rollback.
- **2-D physics**: on native Box2D every chain segment fired its own enter and exit and left `isGrounded` stuck; a body rebuilt by a scale or collider change entered again with no exit (3-D too), and joints on it were remade every step; waking a body never reached Box2D, so a sleeping body ignored a gravity change; a wheel joint orbited the chassis; a static sensor reported static colliders; view culling did not freeze native bodies; angles wrapped at ±π and flicked when drawn; a capsule was too short under non-uniform scale; a ray along a box's edge hit its far side; `ColliderDebuggerSystem` drew only circles and boxes.
- **3-D**: textured shapes flashed white after standing unchanged for a few seconds; a one-shot clip fading out jumped back to its start; sockets were drawn a step ahead of the hand holding them, and each one posed its parent again; a socket parent's posed model leaked once it was destroyed; `Graphics3D.stop()` left the renderer and model loader behind; a 3-D body refused for a bad layer was never made after the layer was fixed; mesh and hull collider caches grew without limit and kept old triangles after a model reload.
- **Cameras and particles**: group framing let outlying members leave the shot; a camera a trigger switched on stayed on after the trigger went; `GameCameraControls` panned the wrong way on a rolled camera; a capped emitter saved up emission, short bursts emitted nothing on a long first frame, and `isComplete` ignored live sub-emitters; `SpriteLoadSystem` never disposed the images it owned.
- **Rendering**: a rolled 2-D camera culled things at the screen's corners (`getVisibleBounds` is now the box around the turned view); a tinted sprite or parallax layer below full opacity was faded twice and changed opacity when it left a sprite batch; sprites from different atlases on one layer swapped order when batched; a per-entity shader clipped turned sprites' corners; a trimmed atlas frame's anchor was mirrored, and a frame without `sourceSize` was invisible; unloading an atlas page's image asset left the cached atlas drawing a disposed image.
- **Level maps**: orthogonal layers with tiles bigger than the grid drew out of order across tilesets, mirrors and chunks; Tiled import dropped the rotation of tile collision objects and could not read tilesets saved before Tiled 0.15; `MapGeometry.boundsOf` was half a tile short on staggered and hexagonal maps.
- **Dialogue and localization**: `<<set $rich = $gold >= 100>>` read one variable named `gold >= 100`, and `"a" == "b"` was stored as a string; restarting a runner broke `stop()`, a command from an old session drove the new one, a call from a signal listener was lost, and a throwing command left the runner running; `selectChoice` with an invalid index used up the choices; the typewriter split emoji; `DialogueManager.startDialogue` with a missing node let the error escape; `DialogueLocalizer` never switched the locale it loaded; tables for one locale replaced each other; plurals mishandled fractional counts and infinity; script codes (`zh_Hans` / `zh_Hant`) overwrote each other.
- **Timelines**: an event handler destroying a later player crashed the update; ping-pong landed wrong on long steps, kept a stale direction after `stop` / `seek`, and played its start cue only once; a looping nested block fired an extra lap, and one crossed in a single step never applied its end; `forwards()` restarted from 0; a sprite clip spanning a loop's wrap froze after one lap; a new `timelinePath` then `play()` played the old timeline; a range moved behind the playhead fired events backwards; a colour field keyed without `"color": true` threw; zero-length timelines did nothing; a signal emitted from a listener was lost; instant (audio) blocks counted their drawn length.
- **Audio**: starting a sound cleared its `playOnAdd`, so a scene saved from an editor after the system had run once (the third-person template's level was) never started its loops and music again; sounds still loading survived `stopAll()`, removing the system and `dispose()`.
- **Other**: asset bytes ignored their offset; paths with spaces, `@`, `+` or non-ASCII characters could not be cached; the dev terminal leaked the backquote and could not type capitals; two component classes with the same name could not share a world; `CheckpointSystem` drew its radii in the wrong space and crashed without a transform; `RayRenderable(lifetime: 0)` expired at once; `EntitySignal` started active and lost components on `sync()`; `ShakeEffect` drifted; dartdoc crashed on `engine.dart`.

### Deprecated

Removed in 3.0: `Engine.getSystem`, the legacy `RenderingEngine` renderable path, `Engine.parallax` and `ParallaxSystem`, `onRenderBackground` / `onRenderOverlay`, `TagComponent.tag`, `HierarchySystem`, `Entity.generation`, and the unused `I*` lifecycle interfaces ([full list](MIGRATION.md#deprecated-apis)).

### Known limitations

Joint anchors are not passed to the physics engine, the pure-Dart backend still pushes jointed bodies apart with `collideConnected` off, native queries skip bodies with collision mask 0, a stream's channel volume does not apply, and a playing sound's pitch, pan, speed and loop cannot change; they wait on `just_physics_engine` and `just_audio_engine` ([details](MIGRATION.md#known-limitations-in-200)).

## [1.6.1] - 2026-08-02

### Added

- Unified shape styling: `ShapePaintStyle` and `ShapeGradient` (linear, radial, sweep) now back `fillStyle`/`strokeStyle` on every shape component (`CircleComponent`, `RectangleComponent`, `PolygonComponent`, `LineComponent`, `CapsuleComponent`), replacing the old flat `color` property.
- `Entity.removeComponentByType(Type type)` and `Entity.hasComponentByType(Type type)` for runtime-type component access when the static type isn't known at the call site.

### Changed

- `ColliderDebuggerSystem` relocated from `core/debugger/` to `core/` and exported via `core.dart` and `systems.dart`.
- `just_physics_engine` dependency upgraded to `^1.2.2`.

## [1.6.0] - 2026-05-30

### Added

- In-game developer terminal for commands and debugging, including GameWidget integration.
- Achievement subsystem with tracking, events, and provider abstraction.
- Authentication and leaderboard subsystems with platform provider support.
- Currency and inventory subsystems with event-driven updates.
- Ads subsystem with banner, interstitial, and rewarded support.
- Subtitle subsystem with cue controller and overlay widget.
- Checkpoint collision/respawn flow and checkpoint component support.
- Physics improvements: sensor support, collision event enhancements, and `ColliderDebuggerSystem`.

### Changed

- Transform pipeline refactored for 3D-compatible data flow.
- Checkpoint respawn positions migrated to `Vector3`.
- Physics integration migrated to `just_physics_engine` and upgraded.
- Math utilities migrated to `just_dart`; obsolete math files removed.
- Achievement persistence moved from storage-backed flow to database-backed flow.
- GameWidget debugger integration simplified and legacy debugger path removed.
- Dependency metadata updated; `pubspec_overrides.yaml` added to `.gitignore`.

---

## [1.5.3] - 2026-04-19

### Added

- **Debugger Tooling** — Added the new `just_debugger` integration to improve engine inspection, diagnostics, and runtime debugging workflows.

### Changed

- **Memory Management** — Moved shared memory-related code out of `just_game_engine` into the dedicated `just_memory` package for clearer package boundaries and better reuse across the ecosystem.

---

## [1.5.2] - 2026-04-08

### Added

- **Shape Components** — Five self-rendering ECS components that extend `RenderableComponent` and draw themselves each frame with no additional render system required.
  - `CircleComponent` — Circle centered on the entity's `TransformComponent` position. Properties: `radius`, `color`, `filled`, `strokeWidth`.
  - `RectangleComponent` — Axis-aligned rectangle with optional rounded corners. Properties: `width`, `height`, `color`, `filled`, `strokeWidth`, `cornerRadius`. Convenience `size` getter returns a `Size` object.
  - `PolygonComponent` — Convex or concave polygon defined by a list of local-space `vertices`. Properties: `vertices`, `color`, `filled`, `strokeWidth`.
  - `LineComponent` — Straight line segment in local space. Properties: `start`, `end`, `color`, `strokeWidth`, `roundCaps`. Convenience `length` getter for segment distance.
  - `CapsuleComponent` — Rectangle with two semicircular end caps (horizontal or vertical depending on aspect ratio). Properties: `width`, `height`, `color`, `filled`, `strokeWidth`. Computed `capRadius` getter (half of the shorter side).

---

## [1.5.1] - 2026-04-06

### Fixed

- Update Archetype signature to use string keys and improve entity validation in addEntity method

---

## [1.5.0] - 2026-04-04

### Added

- **Post-Processing** — `PostProcessPass` (full-screen `FragmentShader`, ordered chaining), `ShaderComponent` (per-entity or post-process mode), `PostProcessSystem` (priority 35).
- **Sprite Atlas** — `SpriteAtlas`, `AtlasParser` (auto-detects TexturePacker JSON Array/Hash/multi-page and Aseprite), `AtlasAnimationClip`, `AtlasSpriteAnimation`.
- **Deterministic Effects** — 11 tick-based effects (`MoveEffect`, `ScaleEffect`, `RotateEffect`, `FadeEffect`, `ColorTintEffect`, `SequenceEffect`, `ParallelEffect`, `DelayEffect`, `RepeatEffect`, `ShakeEffect`, `PathEffect`), `EffectSystemECS` (priority 65), JSON + binary serialization, `EffectSnapshot` for rollback.
- **Localization** — `LocalizationManager` with namespace support, fallback chain (`fr_CA → fr → en`), `Signal<Locale>`, ICU-lite `{plural}`/`{select}` via `StringInterpolator`, and Flutter widgets (`LocalizationScope`, `LocalizedText`, `LocaleSelector`).
- **Narrative / Dialogue** — Full Yarn Spinner 2.x parser and runtime (`DialogueManager`, `YarnParser`, `DialogueRunner`), `DialogueLocalizer`, ECS components (`DialogueComponent`, `TriggerComponent`, `DialogueSystem`), and UI widgets (`DialogueBoxWidget`, `DialogueChoicesWidget`).
- **New ECS components**: `ShaderComponent`, `EffectComponent`, `ParallaxComponent`, `ParticleEmitterComponent`, `CameraFollowComponent`.
- **New ECS systems**: `PostProcessSystem`, `EffectSystemECS`, `ParticleSystemECS`, `CameraFollowSystem`.

### Changed

- **Audio** — Replaced `flutter_soloud` with `just_audio_engine` (`^1.0.0`); graceful degradation in headless/test environments; no user-facing API changes.
- **SystemManager** — Promoted to authoritative frame scheduler (`registerUpdateTask`, `runUpdateCycle`, `schedulerStats`); `Engine.systemManager` getter exposed publicly.
- **Performance** — Hot-path allocation audit: persistent `Stopwatch` fields, pre-allocated collision pair buffer, sub-frame render interpolation, `LinkedHashSet` render layers, archetype integer signatures, Zobrist query-cache keys, accumulator cap `5× → 3×`, `SpatialGrid` hash entropy fix.
- **Observability** — Per-subsystem timing stats in `GameWidget` debug HUD; Quadtree caching in `RenderingEngine`; incremental `SpatialGrid` body tracking.
- **Cache** — `CacheManager` falls back to in-memory stores on plugin failure (`isUsingMemoryFallback`).
- **CI** — GitHub Actions (`flutter analyze --fatal-infos` + `flutter test`); `@experimental` on all networking stubs; `analysis_options.yaml` hardened; `meta: ^1.9.0` dependency added.

---

## [1.4.2] - 2026-04-02

- Engine performance improved
- Engine stats updated

## [1.4.1] - 2026-03-25

### Changed - Documentation & Examples

- **README**: Overhauled and streamlined — removed outdated sections and links to provide a cleaner, more up-to-date overview.
- **Example**: Consolidated the example suite into a single `example.dart` file covering the core engine setup. Removed the separate `core_system_example.dart`, `ecs_example.dart`, and `input_test_example.dart` files to reduce onboarding friction.

---

## [1.4.0] - 2026-03-21

### Changed - Architecture & Performance

- Major change in architecture and imporved performance

### Added - Parallax Background System

New first-class subsystem for multi-layer scrolling backgrounds, accessible via `Engine.parallax`.

- **ParallaxLayer** — Individual layer with depth-based scrolling.
  - `scrollFactorX` / `scrollFactorY` control camera-relative scroll speed (0.0 = fixed, 1.0 = camera speed).
  - `velocityX` / `velocityY` for continuous auto-scroll independent of camera movement.
  - `scale`, `repeat`, `offset`, `opacity`, and `tint` for full visual control.
  - `ParallaxLayer.uniform()` convenience constructor for equal X/Y scroll factors.
- **ParallaxBackground** — Ordered container of `ParallaxLayer` instances (index 0 = furthest back).
  - `addLayer()`, `insertLayer()`, `removeLayer()` for runtime layer management.
  - `update(deltaTime)` advances auto-scroll offsets; `render(canvas, size)` paints all layers back-to-front.
  - Per-layer camera-driven + auto-scroll + static offset compositing.
  - Tiling logic handles images smaller than the viewport with seamless horizontal/vertical wrapping.
- **ParallaxSystem** — Engine subsystem managing all registered backgrounds.
  - `addBackground()` / `removeBackground()` / `clear()` lifecycle methods.
  - `update(deltaTime, cameraPosition)` feeds camera position into every background each frame.
  - `render(canvas, size)` called via `RenderingEngine.onRenderBackground` in screen space (before camera transform).

### Added - Virtual Joystick Widget

Reusable Flutter widget for touch-based directional input on mobile platforms.

- **VirtualJoystick** — `StatefulWidget` that handles pointer events and emits normalised direction vectors.
  - `JoystickVariant.fixed` — always-visible joystick anchored at a set position.
  - `JoystickVariant.floating` — appears at the touch-down point and follows the finger.
  - `JoystickAxis` constraint: `both`, `horizontal`, or `vertical` axis locking.
  - Configurable `radius`, `showWhenInactive`, `inactiveOpacity`, and `anchorAlignment`.
  - `onDirectionChanged` callback delivers a normalised `Offset` each frame for ECS integration.
  - Rendered via `CustomPaint` with base ring and thumb knob visuals.
- **JoystickInputComponent** — ECS component storing joystick state on an entity.
  - `direction`, `basePosition`, `thumbPosition` for runtime access.
  - `layout` (fixed / floating) and `axis` constraint properties.
  - `hasInput`, `reset()`, `setDirectionFromDelta()` helpers.
  - Automatically processed by `InputSystem._updateJoystickComponents()` alongside keyboard input.

---

## [1.3.0] - 2026-03-15

### Added - Tiled Map ECS Integration

`just_tiled` is now a first-class runtime dependency of `just_game_engine`. The engine ships four new types that bridge parsed Tiled map data directly into the ECS world, covering rendering, collision, and object-to-entity spawning.

- **TileMapLayerComponent** — ECS component that attaches a `TileLayer` and its pre-compiled `TileMapRenderer` to a single entity. One entity per tile layer keeps the world free of per-tile entity bloat.
- **TiledObjectComponent** — ECS component for Tiled map objects. Exposes `properties`, `type`, and `name` directly on the entity for easy custom-logic dispatch.
- **TiledMapFactory** — Static factory that translates an entire `TiledMap` into ECS entities in one call.
  - Tile layers → one entity with `TileMapLayerComponent` + `TransformComponent` (respects layer offset).
  - Object groups → one entity per visible `TiledObject` with `TransformComponent` + `TiledObjectComponent`.
  - `GroupLayer` children are traversed recursively.
  - `ComponentMapper` callback maps any Tiled class name + custom properties to additional engine components (e.g. `HealthComponent`, `EnemyAIComponent`).
- **TileMapRenderSystem** — ECS `System` that GPU-batches all `TileMapLayerComponent` entities. Uses `Camera.getVisibleBounds()` for viewport frustum culling so only in-view tiles are processed. Runs at priority `100` so tile layers are painted before game entities.
- **TiledCollisionSystem** — ECS `System` that converts TMX object-group collision shapes into static `PhysicsBody` instances and registers them with `PhysicsEngine`.
  - Supports **rectangle**, **polygon**, and **ellipse** shapes (mapped to `RectangleShape`, `PolygonShape`, `CircleShape`).
  - Per-object `restitution` and `friction` read from Tiled custom properties.
  - Optional `SpatialHashGrid<PhysicsBody>` for O(1) proximity queries.
  - `loadCollisions(TiledMap)` / `loadObjectGroupCollisions(ObjectGroup)` / `clearCollisions()` lifecycle methods.
---

## [1.2.1] - 2026-03-15

### Changed
- **GameWidget**: `_GamePainter.paint()` now also calls `engine.world.render(canvas, size)`, so ECS entities registered with `RenderSystem` are drawn automatically alongside the classic rendering pipeline.

### Added - Audio ECS Integration

Audio playback is now fully ECS-driven alongside the existing `AudioEngine` API.

- **AudioSourceComponent** — Persistent audio source on an entity. Properties: `clipPath`, `volume`, `pan`, `loop`, `playOnAdd`, `channel` (`AudioChannel`), `is3d`. When `is3d` is `true`, stereo pan is ignored and 3D position is derived from `TransformComponent`.
- **AudioPlayComponent** — Fire-and-forget one-shot playback trigger. `AudioSystem` plays the sound and removes the component automatically.
- **AudioListenerComponent** — Marks an entity (typically the camera or player) as the SoLoud 3D listener. `AudioSystem` forwards the entity's `TransformComponent` position to the native listener each frame.
- **AudioSystem** — ECS `System` that drives all audio ECS components. Runs at priority `-10` (after transforms) to ensure 3D positions are up to date before the listener and source positions are sent to SoLoud.

### Fixed
- **Example**: Simplified `example/example.dart` to a minimal renderer setup for easier onboarding.

---

## [1.2.0] - 2026-03-12

### Added - Ray Casting & Ray Tracing
- **Ray** — 2-D ray descriptor with origin, normalised direction, and maximum travel distance.
  - `Ray.fromPoints()` convenience constructor for aiming between two world positions.
  - `at(t)` helper returns the world-space point at a given distance along the ray.
- **RaycastColliderComponent** — ECS component that marks an entity as hittable by rays.
  - Configurable `radius`, semantic `tag` for filtering, `isBlocker` flag, and `isReflective` / `reflectivity` properties for multi-bounce tracing.
- **RaycastHit** — intersection result containing the hit entity, world-space point, distance, and outward surface normal.
- **RaycastSystem** — query-only ECS system for ray-vs-collider tests.
  - `castRay()` returns the closest hit; `castRayAll()` returns all hits sorted nearest-first.
  - `hasLineOfSight()` performs a line-of-sight / LOS check between two points.
- **RayTracer** — multi-bounce ray tracing against reflective surfaces.
  - Configurable `maxBounces` and `minReflectivity` thresholds.
  - `trace()` returns a `RayTrace` containing every `RayTraceSegment` (path segment + optional hit).

### Added - Ray Renderable
- **RayRenderable** — a `Renderable` that draws a glowing beam / laser / bullet trail in world space.
  - Two-layer visual: a sharp core line and a wider blurred glow halo for a neon/laser effect.
  - Automatic fade-out over a configurable `lifetime`; `isExpired` flag for easy cleanup.
  - Customisable `color`, `width`, `glowWidthMultiplier`, and `glowBlurSigma`.

---

## [1.1.2] - 2026-03-08

### Changed
- **Audio Engine**: Replaced `audioplayers` with `flutter_soloud` (^3.5.0) as the audio backend.
  - SoLoud is a low-latency, C++-based audio engine purpose-built for games.
  - Removed the fixed-size `AudioPlayer` pool; SoLoud handles unlimited concurrent voices natively.
  - `AudioClip` now holds an `AudioSource` + `SoundHandle` instead of an `AudioPlayer`.
  - `AudioEngine.initialize()` is now `async` and calls `SoLoud.instance.init()`; the engine properly `await`s it during startup so audio is guaranteed ready before any play calls.
  - Added `isInitialized` guard in `initialize()` to be safe against duplicate init (e.g. hot restart).
  - `playSfx()` and `playMusic()` return early with a debug message if called before initialization.
  - Music fade-in/fade-out now delegates to `SoLoud.instance.fadeVolume()` instead of a manual step loop.
  - `dispose()` calls `SoLoud.instance.deinit()` to fully shut down the engine.

## [1.1.1] - 2026-03-07

- Homepage URL updated in `pubspec.yaml`.
- Added reactive ECS components and signals for improved state management.

## [1.1.0] - 2026-03-01

### Added - Advanced Physics Engine

- **Rigid Body Dynamics**
  - Upgraded physics integration to Semi-Implicit Euler.
  - Added new dynamic properties to `PhysicsBody`: `angularVelocity`, `angle`, `torque`, `inertia`, and `friction`.
  - Added support for static bodies by setting `mass: 0.0`.
- **Advanced Collision Shapes**
  - Implemented `CollisionShape` hierarchy replacing simple `radius`.
  - Added `CircleShape`, `RectangleShape`, and `PolygonShape`.
  - Implemented Separating Axis Theorem (SAT) for true polygon-polygon and circle-polygon collision detection.
- **Impulse-Based Resolution**
  - Added rigorous impulse delivery resolving velocity along collision normals using inverse mass scaling.
  - Included Coulomb friction handling for sliding objects.
- **Broad-Phase Optimization**
  - Implemented $O(n)$ `SpatialGrid` broad-phase for massive performance gains in dense scenes.
  - Added Object Sleeping: resting bodies are excluded from integration until awoken, saving CPU cycles.
- **Physics Caching**
  - Integrated `CacheManager` utilizing `just_storage` and `just_database`.
  - Added `cachePolygonShape` and `getCachedPolygonShape` routines to persist heavy math computations across sessions.

---

## [1.0.1] - 2026-02-24
### Fixed

- **Audio Engine**
  - Fixed `AudioClip.play()` crash caused by `AudioCache` double-prefixing the asset path (`assets/assets/...`) when the caller passed a path already starting with `assets/`. The path is now stripped of the `assets/` prefix before being passed to `AssetSource`.

### Changed

- **License**
  - Changed project license from Apache 2.0 to BSD-3-Clause.

---

## [1.0.0] - 2026-02-16

### Added - Core Systems

- **Engine Core**
  - Main `Engine` singleton class for orchestrating all subsystems
  - `GameLoop` with fixed timestep (60 UPS) and variable rendering
  - `TimeManager` for delta time tracking and FPS calculation
  - `SystemManager` for coordinating subsystems
  - Full lifecycle management (initialize, start, pause, resume, stop, dispose)
  - Engine state machine with 6 states (uninitialized, initializing, initialized, running, paused, error)

- **Rendering Engine**
  - Canvas-based 2D rendering system
  - `Camera` class with pan, zoom, rotation, and lookAt functionality
  - Layer-based rendering with Z-order sorting
  - Built-in renderables: `CircleRenderable`, `RectangleRenderable`, `LineRenderable`, `TextRenderable`, `CustomRenderable`
  - `GameWidget` for Flutter integration with CustomPainter
  - Debug mode with bounding boxes and coordinate grids
  - Background color support
  - FPS display overlay

### Added - Advanced Features

- **Sprite System**
  - `Sprite` class for image rendering with source rectangles
  - `SpriteSheet` for managing sprite atlases
  - `NineSliceSprite` for scalable UI elements
  - Horizontal and vertical flipping support
  - Static `fromAsset` method for easy loading

- **Animation System**
  - Base `Animation` class with play, pause, stop, reset controls
  - `SpriteAnimation` for frame-based sprite animations:
    - Automatic frame cycling based on normalized time
    - `fromSpriteSheet()` factory method for easy creation
    - Support for variable frame counts (any number of frames)
    - Configurable frame dimensions (width/height)
    - Manual frame list support via `List<Rect>` frames parameter
  - Generic `TweenAnimation<T>` with custom lerp functions
  - Property tweens: `PositionTween`, `RotationTween`, `ScaleTween`, `OpacityTween`, `ColorTween`
  - `AnimationSequence` for chaining animations
  - `AnimationGroup` for parallel animations
  - `Easings` class with 15+ easing functions:
    - Linear
    - Quadratic (in, out, in-out)
    - Cubic (in, out, in-out)
    - Quartic (in, out, in-out)
    - Sine (in, out, in-out)
    - Exponential (in, out, in-out)
    - Elastic (in, out, in-out)
    - Bounce (in, out, in-out)
  - Loop and ping-pong support
  - Speed control (0.1x - 5.0x) with dynamic adjustment
  - Normalized time (0.0 - 1.0) for progress tracking
  - Completion callbacks

- **Particle Effects**
  - `ParticleEmitter` with configurable emission rate and lifetime
  - Individual `Particle` class with full lifecycle
  - Size gradient support (start → end)
  - Color gradient support with smooth transitions
  - Gravity and velocity simulation
  - Multiple particle shapes: circle, square, star
  - Built-in effect presets:
    - Explosion (burst of orange/yellow particles)
    - Fire (rising orange flames with flicker)
    - Smoke (upward gray particles with fade)
    - Sparkle (twinkling yellow/white particles)
    - Rain (falling blue droplets)
    - Snow (gentle falling white flakes)
  - Custom particle system creation

- **Physics Engine**
  - `PhysicsBody` rigid body class
  - Circular collision detection
  - Elastic collision resolution with restitution
  - Mass, velocity, drag, and radius properties
  - Gravity simulation (configurable)
  - Debug rendering with:
    - Body visualization (green = active, red = inactive)
    - Velocity vector arrows
    - Collision boundary circles
  - Broad-phase and narrow-phase collision optimization

- **Scene Graph**
  - Hierarchical `SceneNode` structure
  - Parent-child transform relationships
  - Local and world-space coordinate systems
  - Transform propagation (position, rotation, scale)
  - `SceneEditor` for scene management
  - `Scene` container class
  - Node finding by name (recursive search)
  - Active/inactive state per node
  - Depth calculation
  - Custom update callbacks per node
  - Renderable attachment to nodes

- **Entity-Component System (ECS)**
  - `World` class for managing all entities and systems
  - `Entity` class representing game objects with components
  - `Component` base class for pure data containers
  - `System` base class for processing logic
  - Entity lifecycle management (create, destroy, query)
  - Component filtering and queries
  - System priority and ordering
  - Entity statistics and debugging
  - 13 built-in components:
    - `TransformComponent` - Position, rotation, scale with transform methods
    - `VelocityComponent` - Velocity vector with max speed and angle utilities
    - `RenderableComponent` - Links to renderable objects with sync options
    - `PhysicsBodyComponent` - Radius, mass, restitution, drag, collision layers
    - `TagComponent` - Simple string tagging for entity identification
    - `LifetimeComponent` - Time-based entity expiration
    - `HealthComponent` - HP system with damage, heal, and invulnerability
    - `ParentComponent` - Parent reference with local offset and rotation
    - `ChildrenComponent` - Child entity list management
    - `InputComponent` - Movement direction and button state
    - `AnimationStateComponent` - Current animation state tracking
    - `SpriteComponent` - Sprite path, frame, flip flags, and tint color
  - 9 built-in systems:
    - `MovementSystem` - Applies velocity to transform with max speed clamping
    - `RenderSystem` - Renders entities with transform sync
    - `LifetimeSystem` - Updates lifetime and destroys expired entities
    - `PhysicsSystem` - Full physics with gravity, drag, collision detection/resolution, layer-based filtering
    - `HierarchySystem` - Propagates parent transforms to children
    - `HealthSystem` - Health regeneration and death handling
    - `AnimationSystemECS` - Animation time updates
    - `BoundarySystem` - World boundary enforcement with 4 behaviors (clamp, bounce, wrap, destroy)
  - Data-oriented architecture for performance
  - Composition over inheritance design
  - Query system for finding entities by components
  - Example implementation in `ecs_example.dart`

### Added - Supporting Systems

- **Input Management**
  - `InputManager` main coordinator with subsystem access
  - `KeyboardInput` with key press/hold/release detection
  - Key state tracking with previous frame comparison
  - Horizontal and vertical axis support for WASD/Arrow keys
  - `MouseInput` with position, button, and scroll tracking
  - Mouse delta and scroll delta calculation
  - Support for left, right, and middle mouse buttons
  - Screen-to-world coordinate conversion support
  - `TouchInput` with multi-touch support
  - Touch point tracking with pressure and size
  - Touch start/end events per frame
  - `ControllerInput` with gamepad support
  - Analog stick support (left/right sticks)
  - Trigger and button detection
  - Configurable dead zone for analog inputs
  - Event callback system for custom input handling
  - Automatic integration with `GameWidget` via Focus and Listener
  - Input state updates each frame in game loop

- **Audio Engine**
  - `AudioEngine` main coordinator with multi-channel mixing
  - `AudioClip` wrapper for individual audio playback control
  - `SoundEffectManager` for managing sound effects
  - `MusicManager` for background music with fade effects
  - `AudioMixer` for volume and mute control
  - 5 audio channels: Master, Music, SFX, Voice, Ambient
  - Per-channel volume control with independent mute/unmute
  - Unlimited concurrent SFX via SoLoud's native voice management
  - Automatic cleanup of finished audio clips
  - Music fade in/out support (configurable duration)
  - Looping support for music and ambient sounds
  - Built on `audioplayers` package (^6.1.0) *(replaced by flutter_soloud in v1.1.2)*
  - Supports MP3, WAV, OGG, FLAC audio formats
  - State tracking (stopped, playing, paused)
  - Integration methods: `playSfx()`, `playMusic()`, `stopMusic()`, `setMasterVolume()`

- **Asset Management**
  - `AssetManager` for loading and caching game resources
  - `Asset` base class with load/unload lifecycle
  - `ImageAsset` for loading PNG/JPG images with `ui.Image`
  - `AudioAsset` for loading audio files as binary data
  - `TextAsset` for loading plain text files
  - `JsonAsset` for loading and parsing JSON configuration
  - `BinaryAsset` for loading raw binary data
  - `AssetBundle` for grouping related assets
  - Automatic caching system to prevent duplicate loads
  - Memory usage tracking per asset (in bytes)
  - Cache statistics: total assets, images, audio, text, JSON, binary counts
  - Total memory usage calculation
  - Async loading with futures
  - Integration with Flutter's rootBundle
  - Support for atlas/sprite sheet metadata
  - Unload functionality to free memory
  - Type-safe asset retrieval methods

- **Networking** (Placeholder)
  - Structure for multiplayer support
  - Client-server communication

### Examples

- `core_system_example.dart` - Complete engine setup example
- `ecs_example.dart` - Entity-Component System with physics and collisions
- `input_test_example.dart` - Comprehensive input system demo with keyboard, mouse, and touch

### Technical Details

- Minimum Flutter SDK: 3.11.0
- Minimum Dart SDK: 3.0.0
- External dependencies:
  - `audioplayers: ^6.1.0` (for Audio Engine) *(replaced by flutter_soloud in v1.1.2)*
- Singleton pattern for Engine
- Observer pattern for lifecycle events
- Component-based architecture
- Fixed timestep game loop (60 UPS)
- Variable rendering for smooth visuals
- Efficient collision detection with spatial awareness

### Performance

- Maintains 60 FPS with 20+ objects
- Handles 100+ particles simultaneously
- Real-time collision detection for multiple bodies
- Optimized rendering pipeline
- Low memory footprint

---

## Version History

- **1.5.3** - Moved memory code to `just_memory` and added the new debugger tool
- **1.5.2** - Shape Components: `CircleComponent`, `RectangleComponent`, `PolygonComponent`, `LineComponent`, `CapsuleComponent` (all self-rendering, extend `RenderableComponent`)
- **1.5.1** - Bug fixes: Update Archetype signature to use string keys and improve entity validation in addEntity method
- **1.5.0** - Post-Processing shaders, Sprite Atlas, Deterministic Effects, Localization, Narrative/Dialogue, audio backend swap (`just_audio_engine`), SystemManager frame scheduler, hot-path allocation audit, runtime observability, CI/CD
- **1.4.2** - Performance improvements
- **1.4.1** - Documentation overhaul and example consolidation
- **1.4.0** - Parallax Background System, Virtual Joystick Widget, and showcase app improvements
- **1.3.0** - Tiled Map ECS integration (TiledMapFactory, TileMapRenderSystem, TiledCollisionSystem) and Audio ECS integration (AudioSourceComponent, AudioSystem)
- **1.2.1** - GameWidget ECS rendering integration and example cleanup
- **1.2.0** - Ray Casting, Ray Tracing, and Ray Renderable systems
- **1.1.0** - Complete Physics Engine overhaul (Rigid Body Dynamics, SAT Shapes, Spatial Grid, and Impulse Resolution)
- **1.0.1** - Bug fix for audio asset path and license update to BSD-3-Clause
- **1.0.0** - Full production release with all core features
