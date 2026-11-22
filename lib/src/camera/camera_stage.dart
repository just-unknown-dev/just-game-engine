/// The pipeline a virtual camera's state runs through each frame.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart' show Offset, Size;
import 'package:just_dart/just_dart.dart';

import 'virtual_camera_component.dart';
import '../ecs/ecs.dart';
import 'camera_brain.dart';
import 'camera_state.dart';

/// Where in the pipeline a stage runs. Within a phase, by [CameraStage.order].
enum CameraStagePhase {
  /// Where the camera *is*: framing a target, riding a path.
  body,

  /// Which way it points — in 2D, its roll.
  aim,

  /// What is laid over the settled shot: handheld noise, impulses.
  noise,

  /// Corrections that must have the last word: confining to the level.
  finalize,
}

/// What one virtual camera remembers between frames.
///
/// Damping is a relationship between this frame and the last, so a stage
/// needs somewhere to keep "the last". Owned by the brain, one per camera,
/// dropped when the camera goes away.
class CameraRigMemory {
  /// False until the camera has produced a state; a stage treats that as
  /// "snap", so a camera's first frame is already on its target.
  bool isInitialized = false;

  /// The damped camera position the body stage left off at.
  Offset position = Offset.zero;

  /// The smoothed target velocity lookahead uses.
  Offset lookaheadVelocity = Offset.zero;

  /// Where the target was last frame, for a target with no velocity of its
  /// own to read.
  Offset? previousTargetPosition;

  /// Seconds of noise played, so a shot's shake does not restart each frame.
  double noiseTime = 0;

  /// Anything else a stage needs to remember, keyed by the stage.
  final Map<Object, Object?> extra = {};

  /// Forgets the camera's history, so its next frame snaps to its target:
  /// every field goes back to how a new memory starts.
  void reset() {
    isInitialized = false;
    position = Offset.zero;
    lookaheadVelocity = Offset.zero;
    previousTargetPosition = null;
    noiseTime = 0;
    extra.clear();
  }
}

/// Everything a stage may look at while shaping one camera's state.
class CameraStageContext {
  /// Made by the brain for each camera it runs; the target fields are null
  /// / zero when the camera follows nothing or its target is missing.
  CameraStageContext({
    required this.brain,
    required this.world,
    required this.entity,
    required this.vcam,
    required this.memory,
    required this.viewportSize,
    required this.snap,
    this.target,
    this.targetPosition,
    this.targetVelocity = Offset.zero,
    this.targetPosition3,
    this.targetRotation,
    this.alpha = 1,
  });

  /// The brain running the pipeline: its target resolver, impulses and
  /// the rest.
  final CameraBrain brain;

  /// The world the camera lives in.
  final World world;

  /// The virtual camera's entity.
  final Entity entity;

  /// The virtual camera component on [entity].
  final VirtualCameraComponent vcam;

  /// This camera's memory between frames; a stage keeps its own workings
  /// in [CameraRigMemory.extra], keyed by itself.
  final CameraRigMemory memory;

  /// The output's size in pixels; zero before the first frame is laid out.
  final Size viewportSize;

  /// True when damping must be skipped: the camera's first frame, a camera
  /// that just went live from standby, or the editor evaluating a frozen
  /// game.
  final bool snap;

  /// The entity being followed, if it exists right now.
  final Entity? target;

  /// Where [target] is, in world space; null when there is no target or
  /// it has no position.
  final Offset? targetPosition;

  /// [target]'s velocity, in world units per second, when it reports one;
  /// [Offset.zero] otherwise.
  final Offset targetVelocity;

  /// Where [target] is in 3-D (its transform's position), or null. When the
  /// brain runs per rendered frame ([CameraUpdateMode.frame]) this is
  /// blended between the target's last two fixed updates by [alpha], so a
  /// camera follows a body smoothly between physics steps.
  ///
  /// Every stage of the pipeline reads this one vector: a stage must not
  /// change it (work on a copy), or the stages after it see another
  /// target.
  final Vector3? targetPosition3;

  /// [target]'s rotation, blended like [targetPosition3]; null without a
  /// target. Like [targetPosition3], never to be changed by a stage.
  final Quaternion? targetRotation;

  /// How far this evaluation lies between the last two fixed updates: 1
  /// when the brain runs on fixed updates.
  final double alpha;

  /// The part of the world in view at [zoom], in world units.
  Size viewAt(double zoom) => zoom <= 0 || viewportSize.isEmpty
      ? Size.zero
      : Size(viewportSize.width / zoom, viewportSize.height / zoom);
}

/// One step of a virtual camera's pipeline, driven by one component type.
///
/// Put a `T` on a virtual camera's entity and this stage runs for it. That
/// is the whole extension story: a kit that wants a camera behaviour of its
/// own writes a component and a stage, registers the stage with
/// [CameraBrain.stages], and the inspector, the picker and the save format
/// already know what to do with the component.
abstract class CameraStage<T extends Component> {
  /// Const constructor so subclasses can be const.
  const CameraStage();

  /// The part of the pipeline this stage runs in.
  CameraStagePhase get phase;

  /// Order within [phase]; lower runs first.
  int get order => 0;

  /// The component type this stage runs for.
  Type get componentType => T;

  /// [state] as this stage leaves it.
  CameraState apply(
    CameraStageContext context,
    T component,
    CameraState state,
    double dt,
  );

  /// [apply] for a component typed only as [Component].
  CameraState applyAny(
    CameraStageContext context,
    Component component,
    CameraState state,
    double dt,
  ) => apply(context, component as T, state, dt);

  /// How much of a gap to close this frame so that 99% of it is gone after
  /// [dampTime] seconds — the same at 30 and 144 frames a second.
  static double damp(double dampTime, double dt) {
    if (dampTime <= 0 || dt <= 0) return dampTime <= 0 ? 1 : 0;
    return 1 - math.exp(-_ln100 / dampTime * dt);
  }

  /// [from] eased after a target that went from [targetFrom] to [targetTo]
  /// over the frame's [dt] seconds, at [damp]'s rate for [dampTime]: one
  /// axis of it.
  ///
  /// For a target standing still it is [damp]. For a moving one it takes
  /// the target's way across the frame into account, rather than only where
  /// it ended: a target moving steadily is trailed by the same distance
  /// however long the frames are. With [damp] alone that distance shrinks
  /// as frames lengthen, so frames of uneven length (a busy frame, a debug
  /// build) shook whatever follows a moving target.
  static double follow(
    double from,
    double targetFrom,
    double targetTo,
    double dampTime,
    double dt,
  ) {
    if (dampTime <= 0) return targetTo;
    if (dt <= 0) return from;
    final x = _ln100 / dampTime * dt;
    final e = math.exp(-x);
    // The share of the frame's own movement still to be made up; (1 - e)/x,
    // which tends to 1 - x/2 as x does to zero.
    final behind = x < 1e-6 ? 1 - x / 2 : (1 - e) / x;
    return targetTo -
        (targetTo - targetFrom) * behind +
        (from - targetFrom) * e;
  }

  static final double _ln100 = math.log(100);
}

/// Which stage runs for which component.
class CameraStageRegistry {
  final Map<Type, CameraStage> _stages = {};

  /// Changes whenever a stage is registered or unregistered, so a pipeline
  /// kept from [pipelineOf] knows to be built again.
  int get revision => _revision;
  int _revision = 0;

  /// Registers [stage] for its component type. A second stage for the same
  /// type is refused unless [override] is set — replacing a built-in should
  /// be something a project says out loud.
  void register(CameraStage stage, {bool override = false}) {
    if (!override && _stages.containsKey(stage.componentType)) {
      throw StateError(
        'A camera stage for ${stage.componentType} is already registered',
      );
    }
    _stages[stage.componentType] = stage;
    _revision++;
  }

  /// [register]s each of [stages] in turn; without [override], one whose
  /// type is taken throws, leaving the ones before it registered.
  void registerAll(Iterable<CameraStage> stages, {bool override = false}) {
    for (final stage in stages) {
      register(stage, override: override);
    }
  }

  /// Removes the stage for [componentType], if any.
  void unregister(Type componentType) {
    if (_stages.remove(componentType) != null) _revision++;
  }

  /// The stage registered for [component]'s exact runtime type (not a
  /// supertype), or null.
  CameraStage? stageFor(Component component) => _stages[component.runtimeType];

  /// The stages [entity] carries, with their components, in pipeline order.
  List<(CameraStage, Component)> pipelineOf(Entity entity) {
    final steps = <(CameraStage, Component)>[
      for (final component in entity.components)
        if (_stages[component.runtimeType] case final stage?)
          (stage, component),
    ];
    steps.sort((a, b) {
      final byPhase = a.$1.phase.index.compareTo(b.$1.phase.index);
      return byPhase != 0 ? byPhase : a.$1.order.compareTo(b.$1.order);
    });
    return steps;
  }
}
