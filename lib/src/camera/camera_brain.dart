/// Picks the live virtual camera and blends the output toward it.
library;

import 'package:flutter/painting.dart' show Offset, Size;
import 'package:just_dart/just_dart.dart';

import '../ecs/ecs.dart';
import 'camera_impulse.dart';
import 'camera_manager.dart';
import 'camera_stage.dart';
import 'camera_state.dart';
import 'output_camera.dart';
import 'camera_target_resolver.dart';
import 'built_in_camera_managers.dart';
import 'stages/dolly_stage.dart';
import 'stages/extension_stages.dart';
import 'stages/framing_stage.dart';
import 'stages/group_framing_stage.dart';
import 'stages/rig_3d_stages.dart';
import 'camera_noise_components.dart';
import 'virtual_camera_component.dart';

/// When the brain thinks.
enum CameraUpdateMode {
  /// On each fixed update, with the simulation (the default; what 2-D
  /// cameras have always done).
  fixed,

  /// Once per rendered frame, after the fixed updates, following targets
  /// blended between their last two updates — smooth at any frame rate.
  /// Needs the engine's per-frame phase (`PerFrame`).
  frame,
}

/// The camera stages and managers an engine's brains run: one set per
/// [EngineContext] (`context.cameraRegistries`), so a kit's
/// [ContextExtension] can register its own once for every brain.
class CameraRegistries {
  /// Registries holding the engine's own stages (group framing, framing,
  /// dolly, orbit follow, first person, look at, noise, impulse listener,
  /// confiner) and managers (state-driven, blend list, mixer).
  CameraRegistries() {
    stages.registerAll(const [
      GroupFramingStage(),
      FramingStage(),
      DollyStage(),
      OrbitFollowStage(),
      FirstPersonStage(),
      LookAtStage(),
      NoiseStage(),
      ImpulseListenerStage(),
      ConfinerStage(),
    ]);
    managers.registerAll(const [
      StateDrivenManager(),
      BlendListManager(),
      MixerManager(),
    ]);
  }

  /// Which stage runs for which component type.
  final CameraStageRegistry stages = CameraStageRegistry();

  /// Which manager runs for which component type.
  final CameraManagerRegistry managers = CameraManagerRegistry();
}

/// The [CameraRegistries] an engine's context keeps.
extension ContextCameraRegistries on EngineContext {
  /// The camera stages and managers every brain of this engine runs, made
  /// on first use: a kit's [ContextExtension] registers its own here.
  CameraRegistries get cameraRegistries =>
      slot(_CameraRegistriesSlot, CameraRegistries.new);
}

// Its type is the key [ContextCameraRegistries] keeps them under.
abstract final class _CameraRegistriesSlot {}

/// A target's pose at the last two fixed updates, for following it between
/// them.
class _TargetPose {
  final Vector3 previous = Vector3.zero();
  final Vector3 current = Vector3.zero();
  final Quaternion previousRotation = Quaternion.identity();
  final Quaternion currentRotation = Quaternion.identity();
  bool sampled = false;
  int seen = 0;
}

/// A blend in progress.
class ActiveCameraBlend {
  ActiveCameraBlend._({
    required this.blend,
    required this.fromId,
    required CameraState fromSnapshot,
  }) : _fromSnapshot = fromSnapshot;

  /// How long the blend takes and how it eases.
  final CameraBlend blend;

  /// The camera being blended from, while it still exists. Null when the
  /// blend started from a blend — then it leaves from a frozen shot.
  final EntityId? fromId;

  // The last shot seen from the camera being left: the blend keeps leaving
  // from here if that camera goes away mid-blend.
  CameraState _fromSnapshot;

  /// Seconds into the blend.
  double elapsed = 0;

  /// 0 → 1, before easing.
  double get progress =>
      blend.isCut ? 1 : (elapsed / blend.duration).clamp(0.0, 1.0);

  /// Whether the blend has run its full duration; the brain drops it on
  /// the frame this turns true.
  bool get isComplete => progress >= 1;
}

/// Decides what the camera shows.
///
/// Every frame it finds the virtual cameras in the world, runs each live
/// one's stage pipeline to get its [CameraState], picks the enabled one with
/// the highest priority, and blends the [output] camera toward it. With no
/// virtual camera in the world it does nothing at all, so a game that moves
/// the output camera by hand is left alone.
class CameraBrain {
  /// A brain driving [output] with [registries]' stages and managers — an
  /// engine passes its context's (`context.cameraRegistries`); without, the
  /// brain makes a set of its own with the engine's built-ins.
  CameraBrain(this.output, {CameraRegistries? registries})
    : registries = registries ?? CameraRegistries();

  /// The camera everything renders through.
  final OutputCamera output;

  /// The stages and managers this brain runs.
  final CameraRegistries registries;

  /// The stage that runs for each component type. Register a kit's own here
  /// (or, for every brain of an engine, in `context.cameraRegistries`).
  CameraStageRegistry get stages => registries.stages;

  /// The manager that runs for each component type: cameras whose shot
  /// comes from their child cameras.
  CameraManagerRegistry get managers => registries.managers;

  /// Whether the brain runs on fixed updates or once per rendered frame;
  /// see [CameraUpdateMode].
  CameraUpdateMode updateMode = CameraUpdateMode.fixed;

  /// Looks up follow targets and named entities for this frame; stages and
  /// managers resolve through it.
  final CameraTargetResolver targets = CameraTargetResolver();

  /// The impulses in the air; cameras with a listener feel them.
  final CameraImpulseBus impulses = CameraImpulseBus();

  /// False makes the brain think without acting: it still evaluates and
  /// [liveState] stays current, but [output] is left alone. An editor sets
  /// this while authoring, so its own pan and zoom own the view and it can
  /// still draw what the game camera *would* show.
  bool driveOutput = true;

  /// The blend between two cameras no [blendTable] rule names.
  CameraBlend defaultBlend = const CameraBlend();

  /// Blends for particular pairs of cameras, by entity name; empty by
  /// default, so every change of camera uses [defaultBlend].
  CameraBlendTable blendTable = CameraBlendTable();

  /// Forces this camera live whatever its priority, for looking through one
  /// shot while working on it. Ignored once the entity is gone.
  EntityId? soloEntity;

  /// Used for framing when [output] has not been laid out yet (a test, a
  /// headless run).
  Size? viewportOverride;

  /// Called when a different camera goes live. `from` is null for the first;
  /// it is the camera that was live even when that camera has just been
  /// switched off or destroyed — which is why the cut happened.
  void Function(Entity? from, Entity to)? onCameraActivated;

  /// The world moved back by [by] (its floating origin shifted):
  /// everything it keeps in world positions with it — targets' places,
  /// each camera's last shot, the live one, a blend's start, the rigs'
  /// damped points ([CameraRigMemory]) — so nothing swoops after it.
  void shiftOrigin(Vector3 by) {
    final d = Offset(by.x, by.y);
    CameraState moved(CameraState s) => s.copyWith(position: s.position - d, z: s.z - by.z);
    for (final p in _poses.values) {
      p.previous.sub(by);
      p.current.sub(by);
    }
    _states.updateAll((_, s) => moved(s));
    final live = _liveState;
    if (live != null) _liveState = moved(live);
    final blend = _blend;
    if (blend != null) blend._fromSnapshot = moved(blend._fromSnapshot);
    for (final m in _memory.values) {
      m.position -= d;
      final previous = m.previousTargetPosition;
      if (previous != null) m.previousTargetPosition = previous - d;
      // world points the stages keep: an orbit's pivot and last target, an
      // eye; a manager's blend between its children
      for (final v in m.extra.values) {
        if (v is Vector3) {
          v.sub(by);
        } else if (v is CameraChildBlender) {
          v.shiftOrigin(by);
        }
      }
    }
    _targetAt.sub(by);
  }

  final Map<EntityId, CameraRigMemory> _memory = {};
  final Map<EntityId, _TargetPose> _poses = {};
  int _sample = 0;
  final Map<EntityId, CameraState> _states = {};
  final Map<EntityId, int> _activation = {};
  int _activationCounter = 0;

  // Which frame each managed child last ran in, so two managers sharing a
  // child — or one asking twice — run its pipeline once.
  final Map<EntityId, int> _ranAt = {};
  int _frame = 0;

  Entity? _live;
  CameraState? _liveState;
  ActiveCameraBlend? _blend;
  double _alpha = 1;
  final Vector3 _targetAt = Vector3.zero();
  final Quaternion _targetTurn = Quaternion.identity();

  // Each camera's pipeline and target scratch, kept between evaluations.
  final Map<EntityId, _CameraCache> _caches = {};

  // An evaluation's workings, kept to be reused: the enabled cameras, the
  // ones managers own, the rest; and which cameras stand now and stood at
  // the last evaluation, to forget what went away.
  final List<Entity> _all = [];
  final Set<EntityId> _managed = {};
  final Set<EntityId> _owned = {};
  final List<Entity> _unmanaged = [];
  Set<EntityId> _alive = {};
  Set<EntityId> _wasAlive = {};
  bool _strays = false;

  // Whether [id] was not among this evaluation's cameras.
  bool _gone(EntityId id, Object? _) => !_alive.contains(id);

  /// The virtual camera that is live, or null when the world has none.
  Entity? get liveCamera => _live;

  /// What the brain wants on screen this frame, blend included.
  CameraState? get liveState => _liveState;

  /// The blend into [liveCamera] in progress, or null when none is.
  ActiveCameraBlend? get activeBlend => _blend;

  /// Whether the last [evaluate] found an enabled virtual camera to show;
  /// false again after [reset].
  bool get hasCameras => _live != null;

  /// The last state [camera]'s own pipeline produced, blend excluded — what
  /// an editor draws a standby camera's frame from.
  CameraState? stateOf(Entity camera) => _states[camera.id];

  /// Puts [camera] ahead of every other camera of the same priority.
  void activate(Entity camera) => _activation[camera.id] = ++_activationCounter;

  /// Something happened that cameras should feel.
  void emitImpulse(CameraImpulse impulse) => impulses.emit(impulse);

  /// Emits the impulse [source] is authored with, from where it is. False
  /// when it has no `CameraImpulseSourceComponent` or no position.
  bool emitImpulseFrom(Entity source) {
    final authored = source.getComponent<CameraImpulseSourceComponent>();
    final at = CameraTargetResolver.positionOf(source);
    if (authored == null || at == null) return false;
    impulses.emit(
      CameraImpulse(
        position: at,
        amplitude: authored.amplitude,
        duration: authored.duration,
        radius: authored.radius,
        channel: authored.channel,
      ),
    );
    return true;
  }

  // The world last evaluated, and how many times it had been emptied then
  // ([World.clearCount]).
  World? _world;
  int _clears = 0;

  /// [reset]s when [world] was emptied ([World.destroyAllEntities]) since
  /// the last look — a level restarted or replaced: what was live is gone,
  /// and the new level's first shot is a cut, not a blend from it.
  void _noticeClear(World world) {
    final clears = world.clearCount;
    if (identical(world, _world) && clears != _clears) reset();
    _world = world;
    _clears = clears;
  }

  /// Records where every followed target is, once per fixed update, so a
  /// brain running per frame ([CameraUpdateMode.frame]) can follow it
  /// between updates. The brain's system calls this.
  void sampleTargets(World world) {
    _noticeClear(world);
    targets.beginFrame(world);
    _sample++;
    for (final camera in world.query([
      TransformComponent,
      VirtualCameraComponent,
    ])) {
      final vcam = camera.getComponent<VirtualCameraComponent>()!;
      if (!camera.isActive || !vcam.enabled || !vcam.hasTarget) continue;
      final target = targets.resolveTarget(vcam.follow, owner: camera);
      final transform = target?.getComponent<TransformComponent>();
      if (target == null || transform == null) continue;
      final pose = _poses.putIfAbsent(target.id, _TargetPose.new);
      if (pose.seen == _sample) continue;
      // A target missed for a sample (it went away and came back) starts
      // again from where it is.
      final continuous = pose.sampled && pose.seen == _sample - 1;
      pose.seen = _sample;
      if (continuous) {
        pose.previous.setFrom(pose.current);
        pose.previousRotation.setFrom(pose.currentRotation);
      }
      pose.current.setFrom(transform.position);
      transform.rotationInto(pose.currentRotation);
      if (!continuous) {
        pose.previous.setFrom(pose.current);
        pose.previousRotation.setFrom(pose.currentRotation);
      }
      pose.sampled = true;
    }
    _poses.removeWhere((_, pose) => pose.seen < _sample - 1);
  }

  /// Forgets everything. Done by itself when the world it evaluates is
  /// emptied ([World.destroyAllEntities]); call it when the world's
  /// entities are replaced some other way.
  void reset() {
    impulses.clear();
    _poses.clear();
    _caches.clear();
    _alive.clear();
    _wasAlive.clear();
    _memory.clear();
    _states.clear();
    _activation.clear();
    _ranAt.clear();
    _live = null;
    _liveState = null;
    _blend = null;
  }

  /// One frame of camera thinking.
  ///
  /// [snap] skips damping and blends: every camera jumps to where it wants to
  /// be. That is what an editor asks for while the game is frozen, and what a
  /// game asks for after teleporting the player.
  ///
  /// [alpha] is how far between the last two fixed updates this evaluation
  /// is (see [CameraUpdateMode.frame]); targets sampled with [sampleTargets]
  /// are followed blended by it.
  void evaluate(World world, double dt, {bool snap = false, double alpha = 1}) {
    _noticeClear(world);
    _alpha = alpha;
    targets.beginFrame(world);
    impulses.update(dt);

    _frame++;
    // A manager's children are its own business: the brain sees only the
    // manager, at the manager's priority — and never a child of one, even
    // while the manager is switched off. Only an enabled manager's children
    // run, so only theirs are remembered.
    final all = _all..clear();
    final managed = _managed..clear();
    final owned = _owned..clear();
    for (final entity in world.query(const [
      TransformComponent,
      VirtualCameraComponent,
    ])) {
      if (!entity.isActive) continue;
      final enabled = entity.getComponent<VirtualCameraComponent>()!.enabled;
      if (enabled) all.add(entity);
      if (managers.managerOf(entity) == null) continue;
      final ids = entity.getComponent<ChildrenComponent>()?.childIds;
      if (ids != null) owned.addAll(ids);
      if (!enabled) continue;
      for (final child in _childrenOf(world, entity)) {
        managed.add(child.id);
      }
    }
    var cameras = all;
    if (owned.isNotEmpty) {
      cameras = _unmanaged..clear();
      for (final entity in all) {
        if (!owned.contains(entity.id)) cameras.add(entity);
      }
    }
    _forgetAllBut(cameras, managed);
    if (cameras.isEmpty) {
      _live = null;
      _liveState = null;
      _blend = null;
      return;
    }
    for (final camera in cameras) {
      if (!_activation.containsKey(camera.id)) {
        _activation[camera.id] = ++_activationCounter;
      }
    }

    final next = _pick(cameras);
    // The camera that was live, even if it has just been switched off or
    // destroyed: a blend rule naming it, and onCameraActivated, still see
    // where the cut came from.
    final previous = _live;
    if (!identical(next, previous)) {
      _goLive(next, previous, cameras, snap: snap);
    }

    // Live, outgoing and always-on cameras run every frame; the rest run
    // once, so there is a frame to draw for them.
    final outgoing = _blend?.fromId;
    for (final camera in cameras) {
      final vcam = camera.getComponent<VirtualCameraComponent>()!;
      final memory = _memory.putIfAbsent(camera.id, CameraRigMemory.new);
      final runs =
          snap ||
          identical(camera, _live) ||
          camera.id == outgoing ||
          vcam.standbyUpdate == CameraStandbyUpdate.always ||
          !memory.isInitialized;
      if (!runs) continue;
      _states[camera.id] = _run(world, camera, vcam, memory, dt, snap);
    }

    var state = _states[next.id]!;
    final blend = _blend;
    if (blend != null) {
      blend.elapsed += dt;
      if (snap || blend.isComplete) {
        _blend = null;
      } else {
        final from =
            (blend.fromId == null ? null : _states[blend.fromId]) ??
            blend._fromSnapshot;
        blend._fromSnapshot = from;
        state = CameraState.lerp(
          from,
          state,
          blend.blend.curve.transform(blend.progress),
        );
      }
    }
    _liveState = state;
    if (driveOutput) {
      output
        ..apply(state)
        ..pixelArtUnit =
            next.getComponent<VirtualCameraComponent>()?.pixelArtUnit ?? 0;
    }
  }

  Entity _pick(List<Entity> cameras) {
    final solo = soloEntity;
    if (solo != null) {
      for (final camera in cameras) {
        if (camera.id == solo) return camera;
      }
    }
    var best = cameras.first;
    for (final camera in cameras.skip(1)) {
      final a = camera.getComponent<VirtualCameraComponent>()!.priority;
      final b = best.getComponent<VirtualCameraComponent>()!.priority;
      if (a > b ||
          (a == b && _activation[camera.id]! > _activation[best.id]!)) {
        best = camera;
      }
    }
    return best;
  }

  void _goLive(
    Entity next,
    Entity? previous,
    List<Entity> cameras, {
    required bool snap,
  }) {
    final from = _liveState;
    // A camera that was not running has stale damping: its first live frame
    // starts from its target, not from wherever it was last.
    final vcam = next.getComponent<VirtualCameraComponent>()!;
    if (vcam.standbyUpdate == CameraStandbyUpdate.never) {
      _memory[next.id]?.reset();
    }
    final blend = blendTable.resolve(previous?.name, next.name) ?? defaultBlend;
    if (snap || from == null || blend.isCut) {
      _blend = null;
    } else {
      // Leaving mid-blend there is no single camera to keep following, and
      // a camera switched off or destroyed has nothing more to show: either
      // way, leave from exactly what is on screen.
      final followFrom =
          _blend == null &&
          previous != null &&
          cameras.any((camera) => identical(camera, previous));
      _blend = ActiveCameraBlend._(
        blend: blend,
        fromId: followFrom ? previous.id : null,
        fromSnapshot: from,
      );
    }
    _live = next;
    onCameraActivated?.call(previous, next);
  }

  CameraState _run(
    World world,
    Entity camera,
    VirtualCameraComponent vcam,
    CameraRigMemory memory,
    double dt,
    bool snap,
  ) {
    final transform = camera.getComponent<TransformComponent>()!;
    final cache = _caches[camera.id] ??= _CameraCache();
    final target = vcam.hasTarget
        ? targets.resolveTarget(vcam.follow, owner: camera)
        : null;
    final targetTransform = target?.getComponent<TransformComponent>();
    Vector3? at;
    Quaternion? turn;
    Offset? blended;
    if (targetTransform != null) {
      final pose = _alpha < 1 ? _poses[target!.id] : null;
      if (pose != null && pose.sampled) {
        _targetAt.setValues(
          pose.previous.x + (pose.current.x - pose.previous.x) * _alpha,
          pose.previous.y + (pose.current.y - pose.previous.y) * _alpha,
          pose.previous.z + (pose.current.z - pose.previous.z) * _alpha,
        );
        _targetTurn.setSlerp(
          pose.previousRotation,
          pose.currentRotation,
          _alpha,
        );
        blended = Offset(_targetAt.x, _targetAt.y);
      } else {
        _targetAt.setFrom(targetTransform.position);
        targetTransform.rotationInto(_targetTurn);
      }
      // The camera's own copies, which every stage of its pipeline reads:
      // no stage may change them.
      at = cache.targetAt..setFrom(_targetAt);
      turn = cache.targetTurn..setFrom(_targetTurn);
    }
    final context = CameraStageContext(
      brain: this,
      world: world,
      entity: camera,
      vcam: vcam,
      memory: memory,
      viewportSize: viewportOverride ?? output.viewportSize,
      // A camera's first frame — or its first since its memory was reset,
      // going live from standby — has nothing to damp from.
      snap: snap || !memory.isInitialized,
      target: target,
      targetPosition: target == null
          ? null
          : blended ?? CameraTargetResolver.positionOf(target),
      targetVelocity: target == null
          ? Offset.zero
          : CameraTargetResolver.velocityOf(target) ?? Offset.zero,
      targetPosition3: at,
      targetRotation: turn,
      alpha: _alpha,
    );
    var state = CameraState(
      position: transform.position.toOffset(),
      zoom: vcam.zoom,
      rotation: transform.angle + vcam.dutch,
      z: transform.position.z,
      pitch: transform.eulerX,
      yaw: transform.eulerY,
      lens: vcam.lens,
    );
    // A manager's shot is whatever its children make it; its own stages —
    // a confiner, say — then apply whichever child is showing.
    if (managers.managerOf(camera) case (final manager, final component)) {
      state =
          manager.evaluateAny(
            CameraManagerContext(
              brain: this,
              world: world,
              entity: camera,
              memory: memory,
              children: _childrenOf(world, camera),
              dt: dt,
              snap: snap,
              stateOfChild: (child) => _stateOfChild(world, child, dt, snap),
            ),
            component,
          ) ??
          state;
    }
    final steps = cache.pipelineOf(camera, stages);
    for (var i = 0; i < steps.length; i++) {
      final (stage, component) = steps[i];
      state = stage.applyAny(context, component, state, dt);
    }
    memory.isInitialized = true;
    return state;
  }

  /// The enabled child cameras of [manager], in hierarchy order.
  List<Entity> _childrenOf(World world, Entity manager) {
    final ids = manager.getComponent<ChildrenComponent>()?.childIds;
    if (ids == null || ids.isEmpty) return const [];
    return [
      for (final id in ids)
        if (world.getEntity(id) case final child?
            when child.isActiveInHierarchy &&
                child.hasComponent<TransformComponent>() &&
                (child.getComponent<VirtualCameraComponent>()?.enabled ??
                    false))
          child,
    ];
  }

  CameraState? _stateOfChild(World world, Entity child, double dt, bool snap) {
    final vcam = child.getComponent<VirtualCameraComponent>();
    if (vcam == null) return null;
    final ranAt = _ranAt[child.id];
    if (ranAt == _frame) return _states[child.id];
    // Not one of the managers' children the brain knows of: forgotten at
    // the next evaluation unless it is one by then.
    if (!_alive.contains(child.id)) _strays = true;
    _ranAt[child.id] = _frame;
    final memory = _memory.putIfAbsent(child.id, CameraRigMemory.new);
    // A child that sat out a frame — its manager was on standby, or showed
    // another child — has stale damping, like a camera coming off standby:
    // it starts again from its target.
    if (ranAt != null && ranAt != _frame - 1) memory.reset();
    return _states[child.id] = _run(world, child, vcam, memory, dt, snap);
  }

  void _forgetAllBut(List<Entity> cameras, Set<EntityId> managed) {
    // This evaluation's cameras, in last evaluation's set, made the current.
    final alive = _wasAlive..clear();
    for (final camera in cameras) {
      alive.add(camera.id);
    }
    alive.addAll(managed);
    _wasAlive = _alive;
    _alive = alive;
    if (soloEntity != null && !alive.contains(soloEntity)) soloEntity = null;
    // Everything remembered is of a camera that stood at some evaluation
    // since the last time things were forgotten: while none of those has
    // gone, there is nothing to forget.
    var lost = _strays;
    _strays = false;
    if (!lost) {
      for (final id in _wasAlive) {
        if (!alive.contains(id)) {
          lost = true;
          break;
        }
      }
    }
    if (!lost) return;
    _ranAt.removeWhere(_gone);
    _memory.removeWhere(_gone);
    _states.removeWhere(_gone);
    _activation.removeWhere(_gone);
    _caches.removeWhere(_gone);
    // The live camera is kept even when it is gone: the next pick needs to
    // know what it is cutting away from.
  }
}

/// What the brain keeps of one camera between evaluations: its stage
/// pipeline, built again only when its stage components change, and its
/// copies of the target's pose.
class _CameraCache {
  final Vector3 targetAt = Vector3.zero();
  final Quaternion targetTurn = Quaternion.identity();

  // The stage components the pipeline was built from, in the entity's
  // order, and the registry's revision then.
  final List<Component> _found = [];
  int _revision = -1;
  List<(CameraStage, Component)> _steps = const [];

  /// [camera]'s pipeline: the last one, while its stage components and
  /// [stages] are as they were.
  List<(CameraStage, Component)> pipelineOf(
    Entity camera,
    CameraStageRegistry stages,
  ) {
    var same = _revision == stages.revision;
    var count = 0;
    for (final component in camera.components) {
      if (stages.stageFor(component) == null) continue;
      if (same &&
          (count >= _found.length || !identical(_found[count], component))) {
        same = false;
      }
      count++;
    }
    if (same && count == _found.length) return _steps;
    _found.clear();
    for (final component in camera.components) {
      if (stages.stageFor(component) != null) _found.add(component);
    }
    _revision = stages.revision;
    return _steps = stages.pipelineOf(camera);
  }
}
