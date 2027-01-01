/// Runs the components that change 3-D poses after their clips — IK,
/// spring bones, face shapes, ragdolls: each model's in one modifier stack
/// on its player, fed every fixed step.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Matrix4, Vector3;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/renderer.dart' show GpuModel, gltfToEngine;

import '../../../animation/animation.dart';
import '../../../ecs/ecs.dart';
import '../../../skeleton/ik_math.dart';
import '../animation_3d_system.dart';
import '../model_components.dart';
import 'ik_3d_components.dart';
import 'ik_3d_modifiers.dart';
import 'morph_targets_3d_component.dart';
import 'morph_targets_3d_modifier.dart';
import 'pose_modifier_3d.dart';
import 'ragdoll_3d_component.dart';
import 'ragdoll_3d_modifier.dart';
import 'spring_bones_3d_component.dart';
import 'spring_bones_3d_modifier.dart';

/// Runs the components that change a 3-D model's pose after its clips: the
/// IK ([TwoBoneIK3DComponent], [ChainIK3DComponent], [LookAt3DComponent],
/// [FootPlacement3DComponent]), spring bones ([SpringBones3DComponent]),
/// face shapes ([MorphTargets3DComponent]) and ragdolls
/// ([Ragdoll3DComponent], through `context.ragdolls3D`). A model's rig — for its
/// springs and expressions — is read from beside it when no animator has.
///
/// A component on a model's entity — or, for IK, on an entity below it,
/// whose own place can be the goal — joins that model's stack of modifiers
/// on its [AnimationPlayerComponent.modifiers], in each component's `order`
/// (spring bones last). Each fixed step it finds the bones (through the
/// model's rig), reads the weights (from the animator's parameters where
/// one is named), takes the goals' places, looks for the ground under the
/// feet and swings the springs from the pose the rest made; the modifiers
/// work whenever the pose is sampled, drawn between steps as everything
/// is. Added with [Animation3DSystem] by `Graphics3D`.
final class PoseModifiers3DSystem extends System implements OriginShiftListener {
  /// The IK of the models [animations] plays.
  PoseModifiers3DSystem(this.animations) {
    priority = SystemPriorities.poseModifiers;
  }

  /// Where models, rigs and the players' clocks are.
  final Animation3DSystem animations;

  @override
  List<Type> get requiredComponents => const [];

  static const List<Type> _types = [
    TwoBoneIK3DComponent,
    ChainIK3DComponent,
    LookAt3DComponent,
    FootPlacement3DComponent,
    SpringBones3DComponent,
    MorphTargets3DComponent,
    Ragdoll3DComponent,
  ];

  final Map<Entity, _Owner> _owners = {};

  @override
  void onAddedToWorld() => world.floatingOrigin.addListener(this);

  @override
  void onRemovedFromWorld() => world.floatingOrigin.removeListener(this);

  /// The world moved back by [by]: every modifier's world points with it.
  @override
  void onOriginShift(Vector3 by) {
    for (final o in _owners.values) {
      for (final m in o.stack.modifiers) {
        if (m is IKModifier3D) m.shiftOrigin(by);
      }
    }
  }
  final Expando<IKModifier3D> _modifiers = Expando('ik3d');
  int _structure = -1;
  final Matrix4 _matrix = Matrix4.identity();

  /// How many models have a stack, for tests.
  int get debugOwners => _owners.length;

  @override
  void update(double deltaTime) {
    var version = world.queryVersion(const [AnimationPlayerComponent]);
    for (final t in _types) {
      version = version * 31 + world.queryVersion([t]);
    }
    if (version != _structure) {
      _structure = version;
      _gather();
    }
    for (final MapEntry(key: owner, value: o) in _owners.entries) {
      _step(owner, o, deltaTime);
    }
  }

  /// Finds every IK component's model, and makes each model's stack.
  void _gather() {
    final found = <Entity, List<(Component, Entity)>>{};
    for (final type in _types) {
      for (final archetype in world.queryArchetypes([type])) {
        final column = archetype.getColumn(type)!;
        for (var row = 0; row < archetype.length; row++) {
          final entity = archetype.entityAt(row);
          final owner = _ownerOf(entity);
          if (owner == null) continue;
          found.putIfAbsent(owner, () => []).add((column[row], entity));
        }
      }
    }
    // Models that lost their IK — destroyed, say: their stacks go, and a
    // ragdoll one lay in leaves the physics world with them.
    for (final MapEntry(key: owner, value: o) in _owners.entries) {
      if (found.containsKey(owner)) continue;
      _freeRagdolls(o.stack.modifiers);
      final player = owner.isAlive
          ? owner.getComponent<AnimationPlayerComponent>()
          : null;
      if (player != null && identical(player.modifiers, o.stack)) {
        player.modifiers = null;
      }
    }
    _owners.removeWhere((owner, _) => !found.containsKey(owner));
    for (final MapEntry(key: owner, value: parts) in found.entries) {
      final o = _owners.putIfAbsent(owner, _Owner.new)..parts = parts;
      final modifiers = [for (final (c, _) in parts) _modifierOf(c)];
      // a Ragdoll3DComponent taken off a limp model: its ragdoll too
      _freeRagdolls([
        for (final m in o.stack.modifiers)
          if (!modifiers.contains(m)) m,
      ]);
      o.stack.modifiers
        ..clear()
        ..addAll(
          modifiers..sort((a, b) {
            final byOrder = a.order.compareTo(b.order);
            return byOrder != 0 ? byOrder : a.rank.compareTo(b.rank);
          }),
        );
      owner.getComponent<AnimationPlayerComponent>()!.modifiers = o.stack;
    }
  }

  /// [entity] itself when it has a posed model, else the nearest above it.
  Entity? _ownerOf(Entity entity) {
    Entity? at = entity;
    for (var depth = 0; at != null && depth < 64; depth++) {
      if (at.hasComponent<AnimationPlayerComponent>() &&
          at.hasComponent<ModelComponent>()) {
        return at;
      }
      final parent = at.getComponent<ParentComponent>()?.parentId;
      at = parent == null ? null : world.getEntity(parent);
    }
    return null;
  }

  IKModifier3D _modifierOf(Component c) => _modifiers[c] ??= switch (c) {
    TwoBoneIK3DComponent() => TwoBoneIK3DModifier(),
    ChainIK3DComponent() => ChainIK3DModifier(),
    LookAt3DComponent() => LookAt3DModifier(),
    FootPlacement3DComponent() => FootPlacement3DModifier(),
    SpringBones3DComponent() => SpringBones3DModifier(),
    MorphTargets3DComponent() => MorphTargets3DModifier(),
    Ragdoll3DComponent() => Ragdoll3DModifier(),
    _ => throw ArgumentError.value(c, 'c', 'not a pose component'),
  };

  void _step(Entity owner, _Owner o, double dt) {
    if (!owner.isAlive || !owner.isActiveInHierarchy) return;
    final path = owner.getComponent<ModelComponent>()?.model ?? '';
    final model = path.isEmpty ? null : animations.models.get(path);
    if (model == null) return;
    final data = model.data;
    final player = owner.getComponent<AnimationPlayerComponent>()!;
    final skeletons = animations.skeletons;
    if (player.rig == null && !skeletons.hasReadRigOf(path)) {
      skeletons.loadRigOf(path);
    }
    final rig =
        player.rig ?? skeletons.rigOf(path) ?? skeletons.autoRigOf(path, data);
    final params = owner.getComponent<AnimatorComponent>()?.parameters;
    final transform = owner.getComponent<TransformComponent>();
    transform?.localToWorldInto(_matrix);
    final modelRoot = Matrix4.copy(_matrix)..multiply(gltfToEngine);
    for (final (c, entity) in o.parts) {
      final m = _modifiers[c]!;
      final active = entity.isActiveInHierarchy;
      switch (c) {
        case TwoBoneIK3DComponent():
          final mod = m as TwoBoneIK3DModifier;
          if (!identical(o.resolvedFor[c], data) || o.names[c] != c.bone) {
            o.resolvedFor[c] = data;
            o.names[c] = c.bone;
            mod.tip = ikNodeOf(data, rig, c.bone);
            final parents = SkeletonTopology.of(data).parents;
            mod.middle = mod.tip < 0 ? -1 : parents[mod.tip];
            mod.root = mod.middle < 0 ? -1 : parents[mod.middle];
          }
          mod
            ..order = c.order
            ..weight = active ? _weightOf(c.weight, c.weightParam, params) : 0
            ..rotationWeight = c.rotationWeight;
          if (_take(c.target, entity, mod.goal)) {
            _rotationOfLast(mod.goalRotation);
          }
          mod.hasPole = _take(c.pole, entity, mod.pole);
        case ChainIK3DComponent():
          final mod = m as ChainIK3DModifier;
          final key = '${c.rootBone}>${c.tipBone}';
          if (!identical(o.resolvedFor[c], data) || o.names[c] != key) {
            o.resolvedFor[c] = data;
            o.names[c] = key;
            final t = SkeletonTopology.of(data);
            final root = ikNodeOf(data, rig, c.rootBone);
            final tip = ikNodeOf(data, rig, c.tipBone);
            mod.chain = root < 0 || tip < 0
                ? const []
                : t.pathBetween(root, tip);
          }
          mod
            ..order = c.order
            ..weight = active ? _weightOf(c.weight, c.weightParam, params) : 0
            ..fabrik = c.solver == ChainIK3DSolver.fabrik
            ..iterations = c.iterations.clamp(1, 64);
          _take(c.target, entity, mod.goal);
        case LookAt3DComponent():
          final mod = m as LookAt3DModifier;
          final key = c.bones.join(',');
          if (!identical(o.resolvedFor[c], data) || o.names[c] != key) {
            o.resolvedFor[c] = data;
            o.names[c] = key;
            _resolveLook(mod, data, rig, c.bones);
          }
          final w = active ? _weightOf(c.weight, c.weightParam, params) : 0.0;
          // Eased in and out over the smoothing time.
          final ease = c.smoothing <= 0 ? 1.0 : 1 - math.exp(-dt / c.smoothing);
          final hasGoal = _take(c.target, entity, mod.goal, ease: ease);
          final reach = hasGoal ? _lookReach(c, mod, modelRoot, rig) : 0.0;
          mod
            ..order = c.order
            ..clamp = c.clampDegrees * math.pi / 180
            ..weight = mod.weight + (w * reach - mod.weight) * ease;
        case FootPlacement3DComponent():
          final mod = m as FootPlacement3DModifier;
          if (!identical(o.resolvedFor[c], data)) {
            o.resolvedFor[c] = data;
            _resolveFeet(mod, data, rig);
          }
          final probe = world.context.groundProbe3D;
          mod
            ..order = c.order
            ..weight = active && probe != null
                ? _weightOf(c.weight, c.weightParam, params)
                : 0
            ..maxPelvisDrop = c.maxPelvisDrop
            ..align = c.alignToGround
            ..maxTilt = c.maxTilt * math.pi / 180;
          if (probe != null) _probe(mod, c, probe, owner, modelRoot, dt);
        case SpringBones3DComponent():
          final mod = m as SpringBones3DModifier;
          final key = '${c.springs.join(',')}@${identityHashCode(rig)}';
          if (!identical(o.resolvedFor[c], data) || o.names[c] != key) {
            o.resolvedFor[c] = data;
            o.names[c] = key;
            mod.configure(data, rig, c.springs);
          }
          if (!active || mod.springCount == 0) {
            mod
              ..weight = 0
              ..reset();
            continue;
          }
          mod.weight = _weightOf(c.weight, c.weightParam, params);
          _swing(mod, c, o, player, model, modelRoot, dt);
        case MorphTargets3DComponent():
          final mod = m as MorphTargets3DModifier;
          if (!identical(o.resolvedFor[c], data)) {
            o.resolvedFor[c] = data;
            mod.configure(data);
          }
          mod.weight = active ? 1 : 0;
          mod.take(_faceOf(c, rig, params));
        case Ragdoll3DComponent():
          final mod = m as Ragdoll3DModifier;
          final key = '@${identityHashCode(rig)}';
          if (!identical(o.resolvedFor[c], data) || o.names[c] != key) {
            o.resolvedFor[c] = data;
            o.names[c] = key;
            mod.configure(data, rig);
          }
          _ragdoll(mod, c, o, owner, player, model, rig, modelRoot, dt);
      }
    }
  }

  /// Goes limp, follows the ragdoll, gets up, as [c] asks: the ragdoll is
  /// made from the pose the clips make this step, moving as the entity
  /// was; getting up moves the entity to where the hips lie and tells the
  /// animator which way up it is.
  void _ragdoll(
    Ragdoll3DModifier mod,
    Ragdoll3DComponent c,
    _Owner o,
    Entity owner,
    AnimationPlayerComponent player,
    GpuModel model,
    RigFile? rig,
    Matrix4 modelRoot,
    double dt,
  ) {
    final ragdolls = world.context.ragdolls3D;
    final transform = owner.getComponent<TransformComponent>();
    if (c.wantLimp) {
      c.wantLimp = false;
      if (!c.limp && ragdolls != null && mod.partCount > 0) {
        mod.sampling = true;
        final Float32List pose;
        try {
          pose = _sample(o, player, model, modelRoot);
        } finally {
          mod.sampling = false;
        }
        final parts = mod.start(pose, modelRoot, c.mass);
        // Moving as the entity was.
        final velocities = Float32List(parts.length * 6);
        if (transform != null && dt > 0) {
          final v = (transform.position - transform.prevPosition) / dt;
          for (var i = 0; i < parts.length; i++) {
            velocities
              ..[i * 6] = v.x
              ..[i * 6 + 1] = v.y
              ..[i * 6 + 2] = v.z;
          }
        }
        final made = ragdolls.create(
          owner,
          parts,
          velocities: velocities,
          layer: c.layer,
        );
        if (made != 0) {
          mod
            ..ragdoll = made
            ..phase = RagdollPhase3D.limp
            ..weight = 0;
          c.limp = true;
          final push = c.pushImpulse;
          if (push != null) {
            ragdolls.push(made, mod.partOf(model.data, rig, c.pushBone), push);
          }
        }
      }
      c.pushImpulse = null;
    }
    if (mod.ragdoll != 0) {
      if (ragdolls != null && ragdolls.read(mod.ragdoll, mod.scratch)) {
        mod.take(mod.scratch);
      } else {
        // Its world went: up again.
        c.wantRecover = true;
      }
    }
    if (c.wantRecover) {
      c.wantRecover = false;
      if (c.limp) {
        mod.freeze();
        ragdolls?.destroy(mod.ragdoll);
        mod
          ..ragdoll = 0
          ..phase = RagdollPhase3D.gettingUp;
        c.limp = false;
        // Where the hips lie, along the ground; the engine's +Y is down.
        final hips = mod.hipsAt();
        if (transform != null) {
          transform.position
            ..x = hips.$1
            ..z = hips.$3;
          transform.settlePrevious();
        }
        final animator = owner.getComponent<AnimatorComponent>();
        if (animator != null) {
          if (c.faceUpParam.isNotEmpty) {
            animator.setBool(c.faceUpParam, mod.facing().$2 < 0);
          }
          if (c.recoverTrigger.isNotEmpty) {
            animator.setTrigger(c.recoverTrigger);
          }
        }
      }
    }
    switch (mod.phase) {
      case RagdollPhase3D.limp:
        mod.weight = math.min(1, mod.weight + dt / math.max(c.blendIn, 1e-6));
      case RagdollPhase3D.gettingUp:
        mod.weight -= dt / math.max(c.getUpSeconds, 1e-6);
        if (mod.weight <= 0) {
          mod
            ..weight = 0
            ..phase = RagdollPhase3D.idle;
        }
      case RagdollPhase3D.idle:
        mod.weight = 0;
    }
  }

  /// Every node's model-space matrix in the pose [player]'s clips (and
  /// the modifiers not left out) make this step, in [o]'s scratch.
  Float32List _sample(
    _Owner o,
    AnimationPlayerComponent player,
    GpuModel model,
    Matrix4 modelRoot,
  ) {
    final data = model.data;
    final count = data.nodes.length;
    if (o.pose?.nodeCount != count) {
      o
        ..pose = Pose(count)
        ..scratch = PlayerScratch(count)
        ..matrices = Float32List(count * 16);
    }
    final pose = o.pose!;
    samplePlayer(player, model, pose, o.scratch!, modelRoot: modelRoot);
    SkeletonTopology.of(data).evaluate(pose, o.matrices!);
    return o.matrices!;
  }

  /// Moves [mod]'s springs on by [dt] from the pose the clips and the IK
  /// make this step — sampled with the springs left out.
  void _swing(
    SpringBones3DModifier mod,
    SpringBones3DComponent c,
    _Owner o,
    AnimationPlayerComponent player,
    GpuModel model,
    Matrix4 modelRoot,
    double dt,
  ) {
    mod.sampling = true;
    final Float32List pose;
    try {
      pose = _sample(o, player, model, modelRoot);
    } finally {
      mod.sampling = false;
    }
    mod.step(
      pose,
      modelRoot,
      dt,
      gravityScale: c.gravityScale,
      resetDistance: c.resetDistance,
    );
  }

  /// [c]'s targets' weights this step, by name: the expression first,
  /// then its own weights, its parameters', and game code's over all.
  Map<String, double> _faceOf(
    MorphTargets3DComponent c,
    RigFile? rig,
    Map<String, Object>? params,
  ) {
    final values = <String, double>{};
    final expression = c.expression.isEmpty
        ? null
        : rig?.expressionNamed(c.expression);
    if (expression != null) {
      final w = _weightOf(c.expressionWeight, c.expressionParam, params);
      for (final e in expression.weights.entries) {
        values[e.key] = e.value * w;
      }
    }
    values.addAll(c.weights);
    if (params != null) {
      for (final MapEntry(key: target, value: param) in c.params.entries) {
        if (params.containsKey(param)) {
          values[target] = AnimatorParameter.asNumber(params[param]);
        }
      }
    }
    values.addAll(c.weightsNow);
    return values;
  }

  double _weightOf(double weight, String param, Map<String, Object>? params) {
    if (param.isEmpty || params == null) return weight.clamp(0.0, 1.0);
    return AnimatorParameter.asNumber(params[param]).clamp(0.0, 1.0);
  }

  final Matrix4 _goal = Matrix4.identity();

  /// Takes where [target] (for [entity]) is into [point]; whether there
  /// is one. With [ease] under 1, the point moves only that far toward it.
  bool _take(
    EntityTarget target,
    Entity entity,
    IKPoint3D point, {
    double ease = 1,
  }) {
    if (target.isNone) return false;
    final goal = target.resolve(world, entity);
    final t = goal?.getComponent<TransformComponent>();
    if (t == null) return false;
    t.localToWorldInto(_goal);
    final s = _goal.storage;
    final at = Vector3(s[12], s[13], s[14]);
    if (ease < 1 && point.known) {
      at
        ..sub(point.current)
        ..scale(ease)
        ..add(point.current);
    }
    point.take(at);
    return true;
  }

  /// The last goal's turn in the world, into [out].
  void _rotationOfLast(Float64List out) =>
      ikRotationOfMatrix(_goal.storage, 0, out, 0);

  /// How much of a look at [mod]'s goal shows for where it is: 1 within
  /// [LookAt3DComponent.maxAngleDegrees] of where the body faces and
  /// [LookAt3DComponent.maxDistance] of it, falling to 0 over the last
  /// [lookFadeDegrees] and the last tenth of the distance (at least
  /// half a metre). Measured across the ground, so a target above or
  /// below is not taken for one behind.
  static double _lookReach(
    LookAt3DComponent c,
    LookAt3DModifier mod,
    Matrix4 modelRoot,
    RigFile? rig,
  ) {
    final origin = ikToWorld(modelRoot, (0, 0, 0));
    final (fx, fy, fz) = (rig?.forward ?? RigAxis.positiveZ).vector;
    final ahead = IKVecs.sub(ikToWorld(modelRoot, (fx, fy, fz)), origin);
    final goal = mod.goal.current;
    // The engine's +Y is down: the ground is x and z.
    final tx = goal.x - origin.$1, tz = goal.z - origin.$3;
    var reach = 1.0;
    final distance = math.sqrt(tx * tx + tz * tz);
    if (c.maxDistance > 0) {
      final fade = math.max(0.5, c.maxDistance * 0.1);
      reach = ((c.maxDistance - distance) / fade).clamp(0.0, 1.0);
    }
    final along = math.sqrt(ahead.$1 * ahead.$1 + ahead.$3 * ahead.$3);
    if (along > 1e-9 && distance > 1e-6 && c.maxAngleDegrees < 180) {
      final cos = (ahead.$1 * tx + ahead.$3 * tz) / (along * distance);
      final angle = math.acos(cos.clamp(-1.0, 1.0)) * 180 / math.pi;
      final fromEdge = (c.maxAngleDegrees - angle) / lookFadeDegrees;
      reach *= fromEdge.clamp(0.0, 1.0);
    }
    return reach;
  }

  /// Over how many degrees a look fades out at the edge of
  /// [LookAt3DComponent.maxAngleDegrees].
  static const double lookFadeDegrees = 15;

  void _resolveLook(
    LookAt3DModifier mod,
    ModelData data,
    RigFile? rig,
    List<String> names,
  ) {
    final bones = <int>[];
    if (names.isEmpty) {
      for (final b in const [
        HumanoidBone.spine,
        HumanoidBone.chest,
        HumanoidBone.upperChest,
        HumanoidBone.neck,
        HumanoidBone.head,
      ]) {
        final n = ikNodeOf(data, rig, b.key);
        if (n >= 0) bones.add(n);
      }
    } else {
      for (final name in names) {
        final n = ikNodeOf(data, rig, name);
        if (n >= 0) bones.add(n);
      }
    }
    mod.bones = bones;
    // The head turns most: shares rising up the chain.
    final raw = [for (var i = 0; i < bones.length; i++) (i + 1).toDouble()];
    final sum = raw.fold(0.0, (a, b) => a + b);
    mod.shares = [for (final r in raw) r / sum];
    if (bones.isEmpty) return;
    // The head's forward in its own space, from the model's at rest.
    final (fx, fy, fz) = (rig?.forward ?? RigAxis.positiveZ).vector;
    final rest = SkeletonTopology.of(data).restModelSpace;
    final g = Float64List(4);
    ikRotationOfMatrix(rest, bones.last * 16, g, 0);
    mod.forward = IKQuat.rotateInverse(g, 0, (fx, fy, fz));
  }

  void _resolveFeet(FootPlacement3DModifier mod, ModelData data, RigFile? rig) {
    const legs = [
      (
        HumanoidBone.leftUpperLeg,
        HumanoidBone.leftLowerLeg,
        HumanoidBone.leftFoot,
        HumanoidBone.leftToes,
      ),
      (
        HumanoidBone.rightUpperLeg,
        HumanoidBone.rightLowerLeg,
        HumanoidBone.rightFoot,
        HumanoidBone.rightToes,
      ),
    ];
    final rest = SkeletonTopology.of(data).restModelSpace;
    final (ux, uy, uz) = (rig?.up ?? RigAxis.positiveY).vector;
    mod
      ..hips = ikNodeOf(data, rig, HumanoidBone.hips.key)
      ..up = (ux, uy, uz);
    for (var s = 0; s < 2; s++) {
      final (u, l, f, t) = legs[s];
      mod.upper[s] = ikNodeOf(data, rig, u.key);
      mod.lower[s] = ikNodeOf(data, rig, l.key);
      mod.foot[s] = ikNodeOf(data, rig, f.key);
      mod.toe[s] = ikNodeOf(data, rig, t.key);
      double height(int n) => n < 0
          ? 0
          : rest[n * 16 + 12] * ux +
                rest[n * 16 + 13] * uy +
                rest[n * 16 + 14] * uz;
      mod.footHeight[s] = height(mod.foot[s]);
      mod.toeHeight[s] = height(mod.toe[s]);
    }
  }

  /// Looks for the ground under each foot; moves each foot's offset toward
  /// what it found.
  void _probe(
    FootPlacement3DModifier mod,
    FootPlacement3DComponent c,
    GroundProbe3D probe,
    Entity owner,
    Matrix4 modelRoot,
    double dt,
  ) {
    final ease = c.smoothing <= 0 ? 1.0 : 1 - math.exp(-dt / c.smoothing);
    final up = mod.up;
    // The world's up for the model's: the engine's +Y points down.
    final worldUp =
        IKVecs.normalized(
          IKVecs.sub(ikToWorld(modelRoot, up), ikToWorld(modelRoot, (0, 0, 0))),
        ) ??
        (0.0, -1.0, 0.0);
    for (var s = 0; s < 2; s++) {
      final foot = mod.lastFoot[s];
      var target = 0.0;
      var grounded = false;
      Vector3? normal;
      if (foot != null) {
        final from = Vector3(
          foot.x + worldUp.$1 * c.probeUp,
          foot.y + worldUp.$2 * c.probeUp,
          foot.z + worldUp.$3 * c.probeUp,
        );
        final hit = probe.cast(
          from,
          Vector3(-worldUp.$1, -worldUp.$2, -worldUp.$3),
          c.probeUp + c.probeDown,
          ignore: owner,
        );
        grounded = hit != null;
        // A hit where the ray starts: the foot reaches into a wall, or into
        // something taller than [probeUp]. That is no ground to stand on;
        // the foot stays at the character's own level.
        if (hit != null && hit.point.distanceToSquared(from) > 1e-6) {
          // In the model: how high the ground is under the foot. The foot
          // keeps its height over it as the clip has it (and is lifted out
          // of it where the clip has it lower: see the modifier).
          final ground = ikToModel(modelRoot, (
            hit.point.x,
            hit.point.y,
            hit.point.z,
          ));
          target = IKVecs.dot(ground, up);
          normal = hit.normal;
        }
      }
      mod.grounded[s] = grounded;
      mod.offsetTarget[s] = target;
      mod.offset[s] += (target - mod.offset[s]) * ease;
      mod.normal[s] = normal;
    }
  }

  /// Takes the ragdolls [modifiers] made out of the physics world: their
  /// models went, or stopped being ragdolls.
  void _freeRagdolls(Iterable<Object> modifiers) {
    for (final m in modifiers) {
      if (m is! Ragdoll3DModifier || m.ragdoll == 0) continue;
      world.context.ragdolls3D?.destroy(m.ragdoll);
      m
        ..ragdoll = 0
        ..phase = RagdollPhase3D.idle;
    }
  }

  @override
  void dispose() {
    for (final o in _owners.values) {
      _freeRagdolls(o.stack.modifiers);
    }
    for (final MapEntry(key: owner, value: o) in _owners.entries) {
      if (!owner.isAlive) continue;
      final player = owner.getComponent<AnimationPlayerComponent>();
      if (player != null && identical(player.modifiers, o.stack)) {
        player.modifiers = null;
      }
    }
    _owners.clear();
    super.dispose();
  }
}

final class _Owner {
  final PoseModifierStack3D stack = PoseModifierStack3D();

  /// The pose springs swing from, sampled each step.
  Pose? pose;
  PlayerScratch? scratch;
  Float32List? matrices;
  List<(Component, Entity)> parts = const [];
  final Expando<ModelData> resolvedFor = Expando('ik3dResolved');
  final Expando<String> names = Expando('ik3dNames');
}
