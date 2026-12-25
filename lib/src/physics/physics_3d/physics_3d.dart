import 'package:just_physics_engine/physics_3d.dart';

import '../../ecs/ground_probe_3d.dart';
import '../../ecs/moving_bodies_3d.dart';
import '../../ecs/world.dart' show Entity;
import '../../ecs/ragdolls_3d.dart';
import '../../ecs/root_motion_movers.dart';
import '../../services/services.dart';
import '../../ecs/engine_context.dart';
import '../../camera/camera_brain.dart';
import 'camera_collision_3d_component.dart';
import 'collider_3d_shapes.dart';
import 'character_root_motion.dart';
import 'physics_3d_components.dart';
import 'physics_3d_definitions.dart';
import 'physics_3d_ground_probe.dart';
import 'physics_3d_queries.dart';
import 'physics_3d_ragdolls.dart';
import 'physics_3d_system.dart';
import '../physics_context.dart';

/// 3-D physics for an engine. Give one to the engine and its 3-D physics
/// components — [RigidBody3DComponent], [Collider3DComponent], [CharacterBody3DComponent] and the
/// joints — are saved, loaded, offered in the editor's 3-D scenes and
/// simulated:
///
/// ```dart
/// Engine(config: EngineConfig(services: [Physics3D()]));
/// ```
///
/// with Jolt built into the app, in its pubspec:
///
/// ```yaml
/// hooks:
///   user_defines:
///     just_jolt:
///       build: true
/// ```
///
/// A game without one is 2-D only, and its release build carries none of
/// the 3-D code: all of it is reached through this object.
///
/// As the engine is made it registers the components and the camera's
/// collision stage ([CameraCollision3DStage]); as the engine initializes it
/// starts the physics engine — [PhysicsEngineFactory.create3D] (Jolt)
/// unless [engine] was given — and adds [system]. The world itself is made
/// only when the first 3-D body or character appears, so a game whose 3-D
/// scenes come later holds no world, worker threads or tables until then.
///
/// On the web Jolt is a WebAssembly file in the app's assets, which the
/// engine loads as it initializes, only for a game with a [Physics3D].
///
/// Where 3-D physics cannot run — a 32-bit Android ABI, an app whose pubspec
/// did not ask for Jolt, a browser without WebAssembly SIMD — initializing
/// the engine fails with an `EngineInitException` whose stage is
/// `service:Physics3D` and whose `cause` is a [Physics3DUnsupportedError]
/// naming the reason. [isSupported] asks first.
///
/// The collision layers are the project's (`assets/project/physics.json`,
/// read into `EngineContext.physicsLayers`); mesh and hull colliders take
/// their triangles from the engine's loaded models.
final class Physics3D implements RefreshableExtension, EngineService {
  /// 3-D physics on [engine], or on the platform's physics engine when that
  /// is null, with [workerThreads] threads in its job system (below 0:
  /// cores minus one). [gravity] is (0, 9.81, 0) — down — unless given.
  /// [addSystem] false leaves adding [system] to a world to the game.
  Physics3D({
    Physics3DEngine? engine,
    Vector3? gravity,
    this.workerThreads = -1,
    this.maxBodies = 10240,
    this.reportContactStay = false,
    this.reportActivation = false,
    this.addSystem = true,
  }) : _given = engine,
       gravity =
           gravity ?? Vector3(0, Physics3DWorldSettings.standardGravity, 0);

  /// Registers the 3-D physics components into [context], with the field
  /// types they are saved through, so scenes holding them load and save —
  /// for tools that read and write 3-D scenes without simulating them.
  /// Giving the engine a [Physics3D] does this already.
  static void registerDefinitions(EngineContext context) {
    context.fieldTypes.registerAll(
      Physics3DDefinitions.fieldTypes,
      ifAbsent: true,
    );
    context.definitions.registerAll(Physics3DDefinitions.all, ifAbsent: true);
  }

  /// Whether 3-D physics can run here, so a game can show something else
  /// instead of failing to start.
  static bool get isSupported => PhysicsEngineFactory.supports3D;

  /// Why 3-D physics cannot run here, or null when it can.
  static String? get unsupportedReason =>
      PhysicsEngineFactory.unavailable3DReason;

  final Physics3DEngine? _given;

  /// Gravity the world starts with.
  final Vector3 gravity;

  /// Threads in the physics engine's job system, when it is the platform's.
  final int workerThreads;

  /// The most bodies the world holds.
  final int maxBodies;

  /// Whether touching pairs fire `CollisionStay3DEvent` every step.
  final bool reportContactStay;

  /// Whether bodies report falling asleep and waking.
  final bool reportActivation;

  /// Whether starting adds [system] to the engine's world.
  final bool addSystem;

  GameEngine? _game;
  Physics3DEngine? _engine;
  Physics3DSystem? _system;
  Physics3DQueries? _queries;

  /// Whether the engine started it.
  bool get isStarted => _system != null;

  /// The physics engine it simulates on; throws before it starts.
  Physics3DEngine get engine => _engine ?? (throw StateError(_notStarted));

  /// The system stepping the world; throws before it starts.
  Physics3DSystem get system => _system ?? (throw StateError(_notStarted));

  /// Rays, sweeps and overlaps, answered in entities; throws before it
  /// starts. They find nothing while there is no world yet.
  Physics3DQueries get queries => _queries ?? (throw StateError(_notStarted));

  /// Whether the world exists yet (it is made with the first 3-D body).
  bool get hasWorld => _system?.hasWorld ?? false;

  /// The world, made now if it was still waiting for its first body; throws
  /// before it starts.
  Physics3DWorld get world => system.physics;

  /// The model at [model] was loaded again (its file changed): its mesh and
  /// hull colliders take its new triangles ([Physics3DSystem.reloadModel]).
  /// Call once the engine's `ModelAsset` at that path answers with them — a
  /// renderer does, when it reloads a model. Does nothing before it starts.
  void reloadModel(String model) => _system?.reloadModel(model);

  static const String _notStarted =
      'Physics3D has not started: give it to the engine '
      '(EngineConfig(services: [Physics3D()])) and initialize the engine.';

  // ── ContextExtension ──────────────────────────────────────────────────

  @override
  String get id => 'physics_3d';

  @override
  void install(EngineContext context) {
    registerDefinitions(context);
    // Every brain of the engine keeps its cameras out of walls.
    context.cameraRegistries.stages.register(
      const CameraCollision3DStage(),
      override: true,
    );
    // A character moved by its clips is moved through its body.
    context.rootMotionMovers.register(
      CharacterRootMotion.id,
      const CharacterRootMotion(),
    );
    // Feet placed on the ground find it through the world.
    context.groundProbe3D = Physics3DGroundProbe(this);
    // A character that goes limp is a ragdoll in the world.
    context.ragdolls3D = Physics3DRagdolls(this);
    // Decals on a body that moves ride along with it.
    context.movingBodies3D = const _MovingBodies();
  }

  @override
  void refresh(EngineContext context) {
    context.fieldTypes.registerAll(
      Physics3DDefinitions.fieldTypes,
      ifAbsent: true,
    );
    context.definitions.refresh(Physics3DDefinitions.all);
    context.cameraRegistries.stages.register(
      const CameraCollision3DStage(),
      override: true,
    );
    context.rootMotionMovers.register(
      CharacterRootMotion.id,
      const CharacterRootMotion(),
    );
    context.groundProbe3D = Physics3DGroundProbe(this);
    context.ragdolls3D = Physics3DRagdolls(this);
    context.movingBodies3D = const _MovingBodies();
  }

  // ── EngineService ─────────────────────────────────────────────────────

  @override
  Future<void> start(ServiceContext context) async {
    final given = _given;
    if (given == null || given is JoltPhysicsEngine) {
      // On the web Jolt is a file to load first. If it did not load, the
      // engine's unavailableReason says why.
      await PhysicsEngineFactory.load3D(workerThreads: workerThreads);
    }
    final physics =
        given ?? PhysicsEngineFactory.create3D(workerThreads: workerThreads);
    final reason = physics.unavailableReason;
    if (reason != null) throw Physics3DUnsupportedError(reason);
    final game = context.engine;
    final engineContext = context.context;
    final system = Physics3DSystem.lazy(() {
      final layers = engineContext.physicsLayers;
      return physics.createWorld(
        Physics3DWorldSettings(
          gravity: gravity,
          layerMasks: [for (var i = 0; i < 16; i++) layers.maskOf(i)],
          maxBodies: maxBodies,
          reportContactStay: reportContactStay,
          reportActivation: reportActivation,
        ),
      );
    }, geometry: AssetCollider3DGeometry(game.assets));
    _game = game;
    _engine = physics;
    _system = system;
    _queries = Physics3DQueries(system);
    game.assets.reloadListeners.add(_reloaded);
    if (addSystem) game.world.addSystem(system);
  }

  /// A file was loaded again: colliders made from it, if it is a model,
  /// take its new triangles.
  void _reloaded(String path) => reloadModel(path);

  @override
  Future<void> stop() async {
    final game = _game;
    final system = _system;
    game?.assets.reloadListeners.remove(_reloaded);
    if (game != null && system != null && addSystem) {
      // Takes out everything it made while the world still exists.
      game.world.removeSystem(system);
    }
    if (system != null && system.hasWorld) system.physics.dispose();
    _game = null;
    _engine = null;
    _system = null;
    _queries = null;
  }
}

/// The engine's 3-D physics.
extension EnginePhysics3D on GameEngine {
  /// The [Physics3D] given in `EngineConfig.services`, or null for a 2-D
  /// game. Its world, system and queries are there once the engine has
  /// initialized.
  Physics3D? get physics3D => maybeService<Physics3D>();
}

/// A dynamic or kinematic body moves; a static one, or none, doesn't.
final class _MovingBodies implements MovingBodies3D {
  const _MovingBodies();

  @override
  bool moves(Entity entity) {
    final body = entity.getComponent<RigidBody3DComponent>();
    return body != null && body.bodyType != Body3DType.static;
  }
}
