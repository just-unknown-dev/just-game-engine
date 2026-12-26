/// The engine's standard systems, added in one call.
library;

import 'dart:ui' show Offset;

import 'package:just_dart/just_dart.dart' show Vector3;

import 'engine.dart';
import '../interfaces/game_camera.dart';
import '../ecs/ecs.dart';
import '../foundation/dimensions.dart' show SceneMode;
import 'register_sprite_systems.dart';
import '../ai/ai.dart';
import '../missions/mission_system.dart';
import '../world_map/map_guide.dart' show WorldMapSystem;
import '../audio/audio_system.dart';
import '../camera/camera_brain_system.dart';
import '../camera/register_camera_systems.dart';
import '../gameplay/movement_system.dart';
import '../input/input_system.dart';
import '../level_map/level_map_system.dart';
import '../level_map/map_collision_system.dart';
import '../skeleton2d/skeleton_2d_system.dart';
import '../physics/physics_2d/physics_2d_system.dart';
import '../parallax/parallax_render_system.dart';
import '../graphics/graphics_2d/render_system.dart';
import '../graphics/graphics_3d/graphics_3d_models.dart' show ContextGraphics3DModels;
import '../streaming/floating_origin_system.dart';
import '../streaming/world_streaming_system.dart';

/// One of the engine's standard sets of systems; see [registerDefaultSystems].
enum DefaultSystem {
  /// `InputSystem`: the engine's input actions onto input components.
  input,

  /// `Physics2DSystem`: steps the engine's physics and syncs bodies, the
  /// joints between them and the characters.
  physics,

  /// `MovementSystem`: velocities onto transforms.
  movement,

  /// `AudioSystem`: sound sources and the listener.
  audio,

  /// `RenderSystem`: draws the world through the camera; and
  /// `ParallaxRenderSystem`: `ParallaxComponent` backgrounds behind it.
  rendering,

  /// `SpriteLoadSystem` and `SpriteAnimationSystem`: still sprites and
  /// sprite clips ([registerSpriteSystems]).
  sprites,

  /// `AnimatorSystem`: animator state machines ([registerAnimatorSystems]).
  animation,

  /// `TimelineTriggerSystem` and `TimelineSystem`: timelines — also over
  /// 3-D models — and the triggers that start them
  /// ([registerTimelineSystems]).
  timelines,

  /// `LevelMapSystem`: draws level maps.
  levelMaps,

  /// `Skeleton2DSystem`: poses and draws 2-D skeletons.
  skeletons2D,

  /// `MapCollisionSystem`: the bodies a level map's tiles stand for.
  mapCollision,

  /// The camera systems ([registerCameraSystems]): target groups, triggers
  /// and the brain.
  cameras,

  /// `WorldStreamingSystem`: a streamed level's cells loaded and unloaded
  /// around the player (or the camera), their models read first.
  streaming,

  /// `FloatingOriginSystem`: the world shifted back near (0, 0, 0) once the
  /// player (or the camera) is far from it; the engine's camera with it.
  floatingOrigin,

  /// `SensesSystem` and `BehaviorTreeSystem`: what characters see and hear,
  /// and the behaviour trees they decide with, oftener near the camera.
  ai,

  /// `MissionSystem`: the missions that are on.
  missions,

  /// `WorldMapSystem`: the way there that maps show (`world.guide`).
  worldMap,
}

/// Sets of [DefaultSystem]s.
abstract final class DefaultSystems {
  /// Everything a game's world usually runs.
  static const Set<DefaultSystem> all = {
    DefaultSystem.input,
    DefaultSystem.physics,
    DefaultSystem.movement,
    DefaultSystem.audio,
    DefaultSystem.rendering,
    DefaultSystem.sprites,
    DefaultSystem.animation,
    DefaultSystem.timelines,
    DefaultSystem.levelMaps,
    DefaultSystem.skeletons2D,
    DefaultSystem.mapCollision,
    DefaultSystem.cameras,
    DefaultSystem.streaming,
    DefaultSystem.floatingOrigin,
    DefaultSystem.ai,
    DefaultSystem.missions,
    DefaultSystem.worldMap,
  };

  /// [all] but what draws and plays: a server, a simulation, a test.
  static const Set<DefaultSystem> headless = {
    DefaultSystem.input,
    DefaultSystem.physics,
    DefaultSystem.movement,
    DefaultSystem.sprites,
    DefaultSystem.animation,
    DefaultSystem.timelines,
    DefaultSystem.levelMaps,
    DefaultSystem.skeletons2D,
    DefaultSystem.mapCollision,
    DefaultSystem.cameras,
    DefaultSystem.streaming,
    DefaultSystem.floatingOrigin,
    DefaultSystem.ai,
    DefaultSystem.missions,
    DefaultSystem.worldMap,
  };
}

/// Adds the engine's standard systems in [include] to [world] — the engine's
/// world, normally, or another world run with [engine]'s subsystems.
///
/// Each is added at most once: one already in [world] (a game's own
/// configured instance) is kept, so this can be called again safely. The
/// order they run in comes from their priorities, not from this call.
///
/// Systems that draw in world space get [camera] — the engine's main camera
/// when null. The input system copies the actions of [inputMaps].
///
/// `EngineConfig(defaultSystems: ...)` calls this as the engine initializes.
void registerDefaultSystems(
  World world,
  Engine engine, {
  Set<DefaultSystem> include = DefaultSystems.all,
  GameCamera? camera,
  List<String> inputMaps = const ['player'],
}) {
  final view = camera ?? engine.camera.mainCamera;
  void add<T extends System>(DefaultSystem which, T Function() make) {
    if (include.contains(which) && !world.hasSystem<T>()) {
      world.addSystem(make());
    }
  }

  add(DefaultSystem.input, () => InputSystem(engine.input, maps: inputMaps));
  add(DefaultSystem.physics, () => Physics2DSystem(engine.physics));
  add(DefaultSystem.movement, MovementSystem.new);
  if (include.contains(DefaultSystem.floatingOrigin) && !world.hasSystem<FloatingOriginSystem>()) {
    world.addSystem(
      FloatingOriginSystem(
        // a 3-D game's camera: 2-D positions are pixels, never far enough
        // for floats to fail, and 2-D systems (level bounds, parallax) keep
        // positions of their own. A game with 3-D graphics started can
        // still load a 2-D scene: its file's mode says so.
        camera: () {
          final world = engine.world;
          if (world.context.graphics3DModels == null || world.sceneMode == SceneMode.twoD) {
            return null;
          }
          final c = engine.rendering.camera;
          return Vector3(c.position.dx, c.position.dy, c.z);
        },
      ),
    );
    // the engine's camera moves with the world
    world.floatingOrigin.addListener(_CameraFollowsOrigin(engine));
  }
  add(
    DefaultSystem.streaming,
    () => WorldStreamingSystem(
      camera: () {
        final c = engine.rendering.camera;
        return Vector3(c.position.dx, c.position.dy, c.z);
      },
      prefetch: (models) async {
        final loader = world.context.graphics3DModels;
        if (loader == null) return;
        await Future.wait([for (final m in models) loader.load(m).then<void>((_) {}, onError: (_) {})]);
      },
    ),
  );
  add(DefaultSystem.ai, SensesSystem.new);
  add(DefaultSystem.missions, MissionSystem.new);
  add(DefaultSystem.worldMap, WorldMapSystem.new);
  add(
    DefaultSystem.ai,
    () => BehaviorTreeSystem(
      focus: () {
        final c = engine.rendering.camera;
        return Vector3(c.position.dx, c.position.dy, c.z);
      },
    ),
  );
  add(
    DefaultSystem.audio,
    () => AudioSystem(engine: engine.audio, camera: engine.camera.mainCamera),
  );
  add(
    DefaultSystem.rendering,
    () => RenderSystem(
      camera: view,
      statsSink: engine.rendering,
      clock: () => engine.time.totalTime,
    ),
  );
  add(
    DefaultSystem.rendering,
    () => ParallaxRenderSystem(
      backgroundHooks: engine.rendering.backgroundHooks,
      camera: view,
    ),
  );
  if (include.contains(DefaultSystem.sprites)) {
    registerSpriteSystems(world, animators: false, timelines: false);
  }
  if (include.contains(DefaultSystem.animation)) registerAnimatorSystems(world);
  if (include.contains(DefaultSystem.timelines)) registerTimelineSystems(world);
  add(DefaultSystem.levelMaps, LevelMapSystem.new);
  add(DefaultSystem.skeletons2D, Skeleton2DSystem.new);
  add(DefaultSystem.mapCollision, MapCollisionSystem.new);
  if (include.contains(DefaultSystem.cameras) &&
      !world.hasSystem<CameraBrainSystem>()) {
    registerCameraSystems(world, engine.camera);
  }
}

/// Moves the engine's camera with its world's origin.
final class _CameraFollowsOrigin implements OriginShiftListener {
  _CameraFollowsOrigin(this.engine);

  final Engine engine;

  @override
  void onOriginShift(Vector3 by) {
    final c = engine.rendering.camera;
    c
      ..position = c.position - Offset(by.x, by.y)
      ..z -= by.z;
  }
}
