import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:just_dart/just_dart.dart' show Matrix4, Quaternion, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show BoneMaskFile, BoneMaskSpace, RigFile;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/renderer.dart';

import '../../ecs/ecs.dart';
import 'lod_3d_component.dart';
import 'model_components.dart';
import 'graphics_3d_models.dart';
import 'pose_layers.dart';
import 'root_motion.dart';
import 'skeleton/bone_masks_3d.dart';
import 'skeleton/clip_sources_3d.dart';
import 'skeleton/pose_modifier_3d.dart';
import 'skeleton/rig_binding.dart';
import 'skeleton/skeletons_3d.dart';

/// Poses to blend through while sampling a player: one set per model. It
/// also remembers what was last sampled, so a pose that would come out the
/// same is not worked out again ([samplePlayer]'s `skipUnchanged`).
final class PlayerScratch {
  /// Scratch for a model of [nodeCount] nodes.
  PlayerScratch(int nodeCount) : a = Pose(nodeCount), b = Pose(nodeCount);

  /// Each clip of a blend is sampled into this.
  final Pose a;

  /// What fades out is built here.
  final Pose b;

  // What a cut fade held is built here, made the first time it is.
  Pose? _c;
  Pose get _under => _c ??= Pose(a.nodeCount);

  // A layer's own pose, when this is a layer's scratch.
  Pose? _out;
  Pose get _layerPose => _out ??= Pose(a.nodeCount);

  // Each layer's scratch, mask and additive reference, made as needed.
  final List<PlayerScratch> _layers = [];
  final List<_Mask?> _masks = [];
  Float32List? _globals;
  final Map<String, Pose> _references = {};
  Pose? _blendReference;

  // What the player's modifiers work with, made the first time they run;
  // whether they changed the pose last sampled.
  PoseModifier3DContext? _context;
  bool _modified = false;

  PoseModifier3DContext _contextFor(GpuModel model) {
    final known = _context;
    if (known != null && identical(known.model, model.data)) return known;
    return _context = PoseModifier3DContext(model.data);
  }

  PlayerScratch _layerScratch(int i) {
    while (_layers.length <= i) {
      _layers.add(PlayerScratch(a.nodeCount));
    }
    return _layers[i];
  }

  /// Layer [i]'s weight per node: through its mask file (groups found
  /// through [rig]), else its list of bones; null for every node. Kept
  /// until any of them changes.
  Float32List? _maskFor(
    int i,
    ModelData data,
    AnimationLayerPlayback l,
    RigFile? rig,
  ) {
    while (_masks.length <= i) {
      _masks.add(null);
    }
    final known = _masks[i];
    if (known != null && known.isFor(data, l, rig)) return known.weights;
    final topology = SkeletonTopology.of(data);
    final file = l.maskFile;
    final weights = file != null
        ? resolveBoneMask(
            file,
            topology,
            rig == null ? null : RigBinding.of(data, rig),
          )
        : resolveBoneList(l.bones, l.recursive, topology);
    _masks[i] = _Mask(data, l.bones, l.recursive, file, rig, weights);
    return weights;
  }

  /// Model-space rotations while a layer is blended in the model's space:
  /// 12 floats per node.
  Float32List _globalsFor(int nodes) {
    final known = _globals;
    if (known != null && known.length >= nodes * 12) return known;
    return _globals = Float32List(nodes * 12);
  }

  /// The pose an additive layer's clip adds its difference from: its first
  /// frame (a blend's, at phase 0).
  Pose _referenceOf(GpuModel model, AnimationPlayerComponent p) {
    if (p.isBlending) {
      final out = _blendReference ??= Pose(a.nodeCount);
      _sampleMix(model, p.blendClips, p.blendWeights, p.blendSpeeds, 0, out, a);
      return out;
    }
    return _references.putIfAbsent(p.playingClip, () {
      final out = Pose(a.nodeCount)..setRest(model.data);
      model.clips[p.playingClip]?.sample(0, out);
      return out;
    });
  }

  // What was last sampled, and into which pose.
  Pose? _pose;
  bool _blending = false;
  String _clip = '';
  double _at = double.nan;
  final List<String> _clips = [];
  final List<double> _weights = [];
  final List<double> _speeds = [];
  bool _fading = false;
  double _fade = double.nan;
  String _from = '';
  double _fromAt = double.nan;
  final List<String> _fromClips = [];
  final List<double> _fromWeights = [];
  final List<double> _fromSpeeds = [];

  /// Remembers that [pose] shows [p] at [at] (its clip's time, or its
  /// blend's phase); whether that differs from what it last remembered.
  bool _remember(AnimationPlayerComponent p, Pose pose, double at) {
    var changed = false;
    if (!identical(pose, _pose)) {
      _pose = pose;
      changed = true;
    }
    final blending = p.isBlending;
    if (blending != _blending || at != _at) {
      _blending = blending;
      _at = at;
      changed = true;
    }
    if (blending) {
      changed = _copy(p.blendClips, _clips) | changed;
      changed = _copy(p.blendWeights, _weights) | changed;
      changed = _copy(p.blendSpeeds, _speeds) | changed;
    } else if (p.playingClip != _clip) {
      _clip = p.playingClip;
      changed = true;
    }
    final fading = p.isFading;
    if (fading != _fading) {
      _fading = fading;
      changed = true;
    }
    if (!fading) return changed;
    final fromBlend = p.fadingFromBlend.isNotEmpty;
    final fromAt = fromBlend ? p.fadingFromPhase : p.fadingFromTime;
    if (p.fade != _fade || p.fadingFrom != _from || fromAt != _fromAt) {
      _fade = p.fade;
      _from = p.fadingFrom;
      _fromAt = fromAt;
      changed = true;
    }
    changed = _copy(p.fadingFromBlend, _fromClips) | changed;
    changed = _copy(p.fadingFromWeights, _fromWeights) | changed;
    changed = _copy(p.fadingFromSpeeds, _fromSpeeds) | changed;
    if (p.fadingUnderFade != _underFade) {
      _underFade = p.fadingUnderFade;
      changed = true;
    }
    return changed;
  }

  double _underFade = 1;

  /// Makes [kept] hold what [now] holds; whether it differed.
  static bool _copy<T>(List<T> now, List<T> kept) {
    var same = now.length == kept.length;
    for (var i = 0; same && i < now.length; i++) {
      same = now[i] == kept[i];
    }
    if (same) return false;
    kept
      ..clear()
      ..addAll(now);
    return true;
  }
}

/// Writes into [pose] what [player] shows, [alpha] of the way from its
/// previous update to its latest: its clip or blend, blended with what is
/// fading out. Nodes no clip moves keep [model]'s rest pose. A time past a
/// clip's ends is wrapped into it when it loops, else held at the end.
///
/// With [skipUnchanged] it writes nothing, and returns false, when [pose]
/// already holds this — the same clips at the same times, as [scratch]
/// remembers them from its last call; otherwise it returns true.
///
/// Last, the player's [AnimationPlayerComponent.modifiers] change the pose
/// (IK, look-at, foot placement), told the model stands at [modelRoot] —
/// engine world from the model's own axes, the entity's world matrix times
/// `gltfToEngine`; the identity when null. While any is active the pose is
/// always worked out again.
bool samplePlayer(
  AnimationPlayerComponent player,
  GpuModel model,
  Pose pose,
  PlayerScratch scratch, {
  double alpha = 1,
  bool skipUnchanged = false,
  Matrix4? modelRoot,
  bool modifiers = true,
}) {
  final blending = player.isBlending;
  final clip = blending ? null : model.clips[player.playingClip];
  final at = blending
      ? _inCycle(_blendPhaseAt(player, alpha), 1, player.playingLoop)
      : clip == null
      ? 0.0
      : _inCycle(
          _timeAt(player, clip.duration, alpha),
          clip.duration,
          player.playingLoop,
        );
  // Layers move on their own clocks, and modifiers follow what they aim at:
  // a pose with either is always worked out.
  // A pose a modifier changed last time is worked out again once it stops.
  final stack = player.modifiers;
  final modifying = modifiers && stack != null && stack.isActive;
  final wasModified = scratch._modified;
  scratch._modified = modifying;
  final changed =
      scratch._remember(player, pose, at) ||
      player.layers.isNotEmpty ||
      modifying ||
      wasModified;
  if (skipUnchanged && !changed) return false;
  if (blending) {
    _sampleMix(
      model,
      player.blendClips,
      player.blendWeights,
      player.blendSpeeds,
      at,
      pose,
      scratch.a,
    );
  } else {
    pose.setRest(model.data);
    clip?.sample(at, pose);
  }
  if (player.isFading) _fadeFrom(player, model, pose, scratch);
  // What the root travelled moves the entity: it is not drawn as well.
  final bone = player.rootMotionBone;
  if (bone != null) {
    RootBone.of(model.data, bone).strip(pose, player.rootMotionMode);
  }
  _overLayers(player, model, pose, scratch, alpha);
  if (modifying) {
    stack.apply(scratch._contextFor(model)..begin(pose, modelRoot, alpha));
  }
  return true;
}

/// Blends into [pose] what fades out of [player]: what played, over
/// what a cut fade held under it.
void _fadeFrom(
  AnimationPlayerComponent player,
  GpuModel model,
  Pose pose,
  PlayerScratch scratch,
) {
  final from = scratch.b;
  if (player.fadingFromBlend.isNotEmpty) {
    _sampleMix(
      model,
      player.fadingFromBlend,
      player.fadingFromWeights,
      player.fadingFromSpeeds,
      player.fadingFromPhase,
      from,
      scratch.a,
    );
  } else {
    from.setRest(model.data);
    final clip = model.clips[player.fadingFrom];
    if (clip == null) return;
    clip.sample(player.fadingFromTime, from);
  }
  if (player.hasFadingUnder) {
    final under = scratch._under;
    if (player.fadingUnderBlend.isNotEmpty) {
      _sampleMix(
        model,
        player.fadingUnderBlend,
        player.fadingUnderWeights,
        player.fadingUnderSpeeds,
        player.fadingUnderPhase,
        under,
        scratch.a,
      );
    } else {
      under.setRest(model.data);
      model.clips[player.fadingUnder]?.sample(player.fadingUnderTime, under);
    }
    from.blend(under, from, player.fadingUnderFade);
  }
  pose.blend(from, pose, player.fade);
}

/// Puts [player]'s layers over [pose], bottom first: each sampled on its
/// own clock, then blended in — or added — by how much of it shows,
/// through its mask.
void _overLayers(
  AnimationPlayerComponent player,
  GpuModel model,
  Pose pose,
  PlayerScratch scratch,
  double alpha,
) {
  final layers = player.layers;
  for (var i = 0; i < layers.length; i++) {
    final l = layers[i];
    final w = l.shown;
    // A mask file not read yet: nothing, rather than every bone.
    if (w <= 1e-4 || l.maskPending) continue;
    final own = scratch._layerScratch(i);
    final layerPose = own._layerPose;
    samplePlayer(l.player, model, layerPose, own, alpha: alpha);
    final mask = scratch._maskFor(i, model.data, l, player.rig);
    if (l.additive) {
      addOver(pose, layerPose, own._referenceOf(model, l.player), w, mask);
    } else if (l.meshSpace || l.maskFile?.space == BoneMaskSpace.mesh) {
      blendOverMeshSpace(
        pose,
        layerPose,
        w,
        mask,
        SkeletonTopology.of(model.data),
        scratch._globalsFor(pose.nodeCount),
      );
    } else {
      blendOver(pose, layerPose, w, mask);
    }
  }
}

/// A layer's mask as worked out, and what it was worked out from.
final class _Mask {
  _Mask(
    this.data,
    this.bones,
    this.recursive,
    this.file,
    this.rig,
    this.weights,
  );

  final ModelData data;
  final List<String> bones;
  final bool recursive;
  final BoneMaskFile? file;
  final RigFile? rig;
  final Float32List? weights;

  bool isFor(ModelData data, AnimationLayerPlayback l, RigFile? rig) =>
      identical(this.data, data) &&
      identical(file, l.maskFile) &&
      identical(this.rig, rig) &&
      (file != null || (identical(bones, l.bones) && recursive == l.recursive));
}

/// [clips] weighted by [weights], each at [phase] of its own length — from
/// its end, for a motion whose speed in [speeds] is negative — into [out];
/// [temp] holds each clip while it is folded in.
void _sampleMix(
  GpuModel model,
  List<String> clips,
  List<double> weights,
  List<double> speeds,
  double phase,
  Pose out,
  Pose temp,
) {
  var total = 0.0;
  for (var i = 0; i < clips.length; i++) {
    final w = i < weights.length ? weights[i] : 0.0;
    final clip = model.clips[clips[i]];
    if (w <= 1e-4 || clip == null) continue;
    final backwards = i < speeds.length && speeds[i] < 0;
    final at = (backwards ? 1 - phase : phase) * clip.duration;
    if (total == 0) {
      out.setRest(model.data);
      clip.sample(at, out);
      total = w;
      continue;
    }
    temp.setRest(model.data);
    clip.sample(at, temp);
    total += w;
    out.blend(out, temp, w / total);
  }
  if (total == 0) out.setRest(model.data);
}

/// The clip time between the player's last two updates.
double _timeAt(AnimationPlayerComponent p, double duration, double alpha) {
  if (alpha >= 1 || p.previousTime == p.time) return p.time;
  var current = p.time;
  // A loop that wrapped since the last update: unwrap to blend across.
  if (p.playingLoop && duration > 0) {
    if (p.playingSpeed > 0 && current < p.previousTime) current += duration;
    if (p.playingSpeed < 0 && current > p.previousTime) current -= duration;
  }
  final t = p.previousTime + (current - p.previousTime) * alpha;
  return p.playingLoop && duration > 0 ? _wrap(t, duration) : t;
}

/// The blend's phase between the player's last two updates.
double _blendPhaseAt(AnimationPlayerComponent p, double alpha) {
  if (alpha >= 1 || p.previousPhase == p.phase) return p.phase;
  var current = p.phase;
  if (p.playingLoop) {
    if (p.playingSpeed > 0 && current < p.previousPhase) current += 1;
    if (p.playingSpeed < 0 && current > p.previousPhase) current -= 1;
  }
  final t = p.previousPhase + (current - p.previousPhase) * alpha;
  return p.playingLoop ? _wrap(t, 1) : t;
}

double _wrap(double t, double duration) {
  final r = t % duration;
  return r < 0 ? r + duration : r;
}

/// [t] within a cycle [length] long: wrapped into it when it [loop]s,
/// else held at its ends.
double _inCycle(double t, double length, bool loop) {
  if (length <= 0) return 0;
  return loop ? _wrap(t, length) : t.clamp(0.0, length);
}

/// Seconds one cycle of a blend lasts: its clips' lengths over their
/// speeds, weighted.
///
/// Motions of one clip count as that clip at their speeds' weighted mean.
/// Its stride is the same at any speed, so between two of them its feet
/// keep to the ground, as they do at each; weighting their lengths instead
/// would play it too slowly. Different clips' lengths are weighted, so a
/// long idle keeps near its own pace as a walk comes in.
double _cycleOf(
  GpuModel? model,
  List<String> clips,
  List<double> weights,
  List<double> speeds,
) {
  var cycle = 0.0, total = 0.0;
  for (var i = 0; i < clips.length; i++) {
    // Each clip once, with every motion that plays it.
    if (clips.indexOf(clips[i]) < i) continue;
    final duration = model?.clips[clips[i]]?.duration ?? 0;
    if (duration <= 0) continue;
    var w = 0.0, rate = 0.0;
    for (var j = i; j < clips.length; j++) {
      final wj = j < weights.length ? weights[j] : 0.0;
      if (clips[j] != clips[i] || wj <= 0) continue;
      w += wj;
      // A motion played backwards goes as fast as one played forwards.
      final speed = j < speeds.length ? speeds[j].abs() : 1.0;
      rate += wj * (speed > 0 ? speed : 1.0);
    }
    if (w <= 0) continue;
    // Its weight times its length over its mean speed, rate / w.
    cycle += w * w * duration / rate;
    total += w;
  }
  return total > 0 ? cycle / total : 0;
}

/// Moves animation time on and places sockets: for every entity with an
/// [AnimationPlayerComponent] and a [ModelComponent], advances its clip
/// (looping or holding at the end) and its crossfade; then moves each
/// [Socket3DComponent] entity to its node in its parent's posed model.
///
/// The renderer draws the pose between the last two updates, so motion is
/// smooth at any frame rate. A socket's entity gets a previous pose too —
/// its node where the update began, on its parent as the renderer draws it
/// there — so it is drawn between the two, in the hand, not ahead of it.
/// Each parent is posed once an update, however many sockets it carries.
/// Added to the world by `Graphics3D`.
final class Animation3DSystem extends System {
  /// A system reading clip lengths and skeletons from [models], and rigs
  /// and bone masks through [skeletons] (made over [models]' reader when
  /// null).
  Animation3DSystem(this.models, {Skeletons3D? skeletons})
    : skeletons = skeletons ?? Skeletons3D(models.readIfPresent) {
    priority = SystemPriorities.animation;
  }

  /// Where models are loaded.
  final Graphics3DModels models;

  /// Where rigs and bone masks are read.
  final Skeletons3D skeletons;

  /// Where clips a model names from other model files are found, bound
  /// to its skeleton or retargeted.
  late final ClipSources3D clipSources = ClipSources3D(
    models.read,
    skeletons,
    readData: models.readData,
  );

  @override
  List<Type> get requiredComponents => const [AnimationPlayerComponent];

  // One posed copy per socket parent, kept while the parent lives.
  final Map<Entity, _SocketParent> _parents = {};
  final Matrix4 _socketWorld = Matrix4.identity();
  final Matrix4 _modelRoot = Matrix4.identity();
  final Matrix4 _node = Matrix4.identity();
  final Quaternion _rotation = Quaternion.identity();
  int _structure = -1;
  int _updates = 0;

  /// How many socket parents are posed for their sockets, for tests.
  @visibleForTesting
  int get debugSocketParents => _parents.length;

  /// How many times a socket parent has been posed, for tests.
  @visibleForTesting
  int debugPoses = 0;

  @override
  void update(double deltaTime) {
    for (final archetype in world.queryArchetypes(const [
      AnimationPlayerComponent,
      ModelComponent,
    ])) {
      final players = archetype.getColumn(AnimationPlayerComponent)!;
      final modelColumn = archetype.getColumn(ModelComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        if (!archetype.entityAt(row).isActiveInHierarchy) continue;
        final path = (modelColumn[row] as ModelComponent).model;
        final model = path.isEmpty ? null : models.get(path);
        _advance(players[row] as AnimationPlayerComponent, model, deltaTime);
      }
    }
    _placeSockets();
  }

  /// Moves [p] on by [dt] seconds as this system does each update: its
  /// clip or blend (of [model]'s clips), its crossfade, its layers. For a
  /// player on no entity — an editor's preview of an animator graph.
  static void advancePlayer(
    AnimationPlayerComponent p,
    GpuModel? model,
    double dt,
  ) => _advance(p, model, dt);

  static void _advance(AnimationPlayerComponent p, GpuModel? model, double dt) {
    final blending = p.isBlending;
    final length = blending
        ? _cycleOf(model, p.blendClips, p.blendWeights, p.blendSpeeds)
        : model?.clips[p.playingClip]?.duration ?? 0;
    p
      ..duration = length
      // Just started: backwards from its end.
      ..placeStart(length)
      ..previousTime = p.time
      ..previousPhase = p.phase;
    final cycles = p.cycles;
    final fading = p.fade < 1;
    final fadingFrom = p.fadingFrom;
    final fadingFromBlend = p.fadingFromBlend;
    final fromTime = p.fadingFromTime, fromPhase = p.fadingFromPhase;
    if (p.isPlaying && length > 0) _move(p, length, dt);
    _advanceFade(p, model, dt);
    if (p.rootMotionBone != null && model != null) {
      _rootTravel(
        p,
        model,
        dt,
        laps: p.cycles - cycles,
        fading: fading,
        fadingFrom: fadingFrom,
        fadingFromBlend: fadingFromBlend,
        fromTime: fromTime,
        fromPhase: fromPhase,
      );
    }
    for (final l in p.layers) {
      _advance(l.player, model, dt);
      l.advancePresence(dt);
    }
  }

  /// How far [p]'s root bone travelled in the update just made — what
  /// plays, and what fades out, by their shares — into
  /// [AnimationPlayerComponent.rootDelta].
  static void _rootTravel(
    AnimationPlayerComponent p,
    GpuModel model,
    double dt, {
    required int laps,
    required bool fading,
    required String fadingFrom,
    required List<String> fadingFromBlend,
    required double fromTime,
    required double fromPhase,
  }) {
    final root = RootBone.of(model.data, p.rootMotionBone!);
    final travel = Vector3.zero();
    if (root.node >= 0) {
      final shown = fading ? p.fade : 1.0;
      final backwards = p.playingSpeed < 0;
      if (p.isBlending) {
        _blendTravel(
          model,
          root.node,
          p.blendClips,
          p.blendWeights,
          p.blendSpeeds,
          p.previousPhase,
          p.phase,
          laps,
          backwards,
          shown,
          travel,
        );
      } else if (model.clips[p.playingClip] case final clip?) {
        addTravel(
          clip.data,
          root.node,
          p.previousTime,
          p.time,
          laps,
          travel,
          backwards: backwards,
          weight: shown,
        );
      }
      if (fading && shown < 1) {
        // What fades out went on as it played; a loop of it wraps at most
        // once a frame.
        final back = p.fadingFromSpeed < 0;
        if (fadingFromBlend.isNotEmpty) {
          final wrapped = back
              ? p.fadingFromPhase > fromPhase
              : p.fadingFromPhase < fromPhase;
          _blendTravel(
            model,
            root.node,
            fadingFromBlend,
            p.fadingFromWeights,
            p.fadingFromSpeeds,
            fromPhase,
            p.fadingFromPhase,
            wrapped ? 1 : 0,
            back,
            1 - shown,
            travel,
          );
        } else if (model.clips[fadingFrom] case final clip?) {
          final wrapped = back
              ? p.fadingFromTime > fromTime
              : p.fadingFromTime < fromTime;
          addTravel(
            clip.data,
            root.node,
            fromTime,
            p.fadingFromTime,
            wrapped ? 1 : 0,
            travel,
            backwards: back,
            weight: 1 - shown,
          );
        }
      }
    }
    p
      ..rootDelta.setFrom(root.toModel(travel, p.rootMotionMode))
      ..rootDeltaSeconds = dt;
  }

  /// A blend's travel from phase [from] to [to], each clip at that point
  /// of its own length — from its end, for a motion played backwards — by
  /// its weight times [share], into [out].
  static void _blendTravel(
    GpuModel model,
    int node,
    List<String> clips,
    List<double> weights,
    List<double> speeds,
    double from,
    double to,
    int laps,
    bool backwards,
    double share,
    Vector3 out,
  ) {
    for (var i = 0; i < clips.length; i++) {
      final w = (i < weights.length ? weights[i] : 0.0) * share;
      final clip = model.clips[clips[i]];
      if (w <= 1e-4 || clip == null) continue;
      final reversed = i < speeds.length && speeds[i] < 0;
      final d = clip.duration;
      addTravel(
        clip.data,
        node,
        (reversed ? 1 - from : from) * d,
        (reversed ? 1 - to : to) * d,
        laps,
        out,
        backwards: backwards != reversed,
        weight: w,
      );
    }
  }

  /// Moves [p]'s time on by [dt] at its speed: a loop wraps, counting the
  /// laps; anything else stops at its end — its start, played backwards.
  static void _move(AnimationPlayerComponent p, double length, double dt) {
    final backwards = p.playingSpeed < 0;
    if (p.isBlending) {
      final next = p.phase + dt * p.playingSpeed / length;
      if (p.playingLoop) {
        p
          ..cycles += _laps(p.phase, next, 1, backwards: backwards)
          ..phase = _wrapFor(next, 1, backwards: backwards);
      } else {
        p.phase = next.clamp(0.0, 1.0);
      }
      p.time = p.phase * length;
      return;
    }
    final t = p.time + dt * p.playingSpeed;
    if (p.playingLoop) {
      p
        ..cycles += _laps(p.time, t, length, backwards: backwards)
        ..time = _wrapFor(t, length, backwards: backwards);
    } else {
      p.time = t.clamp(0.0, length);
    }
  }

  /// How many times time going from [from] to [to] passed a loop's end,
  /// [length] long, the way it plays.
  static int _laps(
    double from,
    double to,
    double length, {
    required bool backwards,
  }) => backwards
      ? (from / length).ceil() - (to / length).ceil()
      : (to / length).floor() - (from / length).floor();

  /// [t] within a loop [length] long: 0 up to (not including) [length]
  /// forwards; above 0 up to [length] backwards, so a backwards loop that
  /// lands on its start counts the lap and goes on from its end.
  static double _wrapFor(double t, double length, {required bool backwards}) {
    final r = _wrap(t, length);
    return backwards && r == 0 ? length : r;
  }

  /// Moves what fades out on by [dt], and the fade.
  static void _advanceFade(
    AnimationPlayerComponent p,
    GpuModel? model,
    double dt,
  ) {
    if (p.fade < 1) {
      final seconds = p.fadeSeconds;
      p.fade = seconds <= 0 ? 1 : math.min(1, p.fade + dt / seconds);
      // What fades out goes on as it played: at its own speed, looping or
      // holding at its end.
      final step = dt * p.fadingFromSpeed;
      if (p.fadingFromBlend.isNotEmpty) {
        final cycle = _cycleOf(
          model,
          p.fadingFromBlend,
          p.fadingFromWeights,
          p.fadingFromSpeeds,
        );
        if (cycle > 0) {
          final next = p.fadingFromPhase + step / cycle;
          p.fadingFromPhase = p.fadingFromLoop
              ? _wrap(next, 1)
              : next.clamp(0.0, 1.0);
        }
      } else {
        final fromDuration = model?.clips[p.fadingFrom]?.duration ?? 0;
        if (fromDuration > 0) {
          final next = p.fadingFromTime + step;
          p.fadingFromTime = p.fadingFromLoop
              ? _wrap(next, fromDuration)
              : next.clamp(0.0, fromDuration);
        }
      }
      if (p.fade >= 1) {
        p
          ..fadingFrom = ''
          ..fadingFromBlend = const [];
      }
    }
  }

  void _placeSockets() {
    final version = world.queryVersion(const [
      TransformComponent,
      ModelComponent,
    ]);
    if (version != _structure) {
      _structure = version;
      _parents.removeWhere((entity, _) => !entity.isAlive);
    }
    _updates++;
    for (final archetype in world.queryArchetypes(const [
      Socket3DComponent,
      ParentComponent,
      TransformComponent,
    ])) {
      final sockets = archetype.getColumn(Socket3DComponent)!;
      final links = archetype.getColumn(ParentComponent)!;
      final transforms = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        if (!archetype.entityAt(row).isActiveInHierarchy) continue;
        final parentId = (links[row] as ParentComponent).parentId;
        final parent = parentId == null ? null : world.getEntity(parentId);
        final parentTransform = parent?.getComponent<TransformComponent>();
        final modelComponent = parent?.getComponent<ModelComponent>();
        if (parent == null ||
            parentTransform == null ||
            modelComponent == null) {
          continue;
        }
        final model = modelComponent.model.isEmpty
            ? null
            : models.get(modelComponent.model);
        if (model == null) continue;
        var posed = _parents[parent];
        if (posed == null || !identical(posed.posed.model, model)) {
          posed = _parents[parent] = _SocketParent(model, parentTransform);
        }
        final node = posed.nodeNamed((sockets[row] as Socket3DComponent).node);
        if (node < 0) continue;
        if (posed.posedAt != _updates) {
          _pose(posed, parent, parentTransform);
          posed.posedAt = _updates;
        }
        final t = transforms[row] as TransformComponent;
        // Where the update began, kept as its previous pose; then where it
        // is now.
        _socketInto(posed.previousWorld, posed.previousNodes, node);
        _place(t, _socketWorld);
        t.capturePrevious();
        _socketInto(posed.world, posed.posed.nodeMatrices, node);
        _place(t, _socketWorld);
      }
    }
  }

  /// Poses [p]'s model as [parent] shows it at the update's start and now,
  /// and where [transform] puts it then and now — the start from its
  /// previous pose when something captured one in the update (as the
  /// renderer draws it), else from where it is.
  void _pose(_SocketParent p, Entity parent, TransformComponent transform) {
    // A far (or unseen) character's sockets ride its last pose, where it
    // stands now: its pose is worked out only as often as its Level of
    // Detail says.
    final lod = parent.getComponent<Lod3DComponent>();
    if (lod != null && p.posedAt >= 0 && !lod.samplesAt(_updates, parent.id.hashCode & 15)) {
      p.captures = transform.captureCount;
      transform.localToWorldInto(p.world);
      p.previousWorld.setFrom(p.world);
      p.previousNodes.setAll(0, p.posed.nodeMatrices);
      return;
    }
    debugPoses++;
    final count = transform.captureCount;
    final fresh = count != p.captures && p.posedAt == _updates - 1;
    p.captures = count;
    transform.localToWorldInto(p.world);
    if (fresh) {
      transform.interpolatedToWorldInto(p.previousWorld, 0);
    } else {
      p.previousWorld.setFrom(p.world);
    }
    final posed = p.posed;
    final model = posed.model;
    final player = parent.getComponent<AnimationPlayerComponent>();
    final moving =
        player != null &&
        (player.previousTime != player.time ||
            player.previousPhase != player.phase ||
            player.layers.isNotEmpty);
    if (moving) {
      samplePlayer(
        player,
        model,
        posed.pose,
        p.scratch,
        alpha: 0,
        modifiers: lod?.modifiersOn ?? true,
        modelRoot: _modelRoot
          ..setFrom(p.previousWorld)
          ..multiply(gltfToEngine),
      );
      model.skeleton.evaluate(posed.pose, p.previousNodes);
    }
    if (player != null) {
      samplePlayer(
        player,
        model,
        posed.pose,
        p.scratch,
        modelRoot: _modelRoot
          ..setFrom(p.world)
          ..multiply(gltfToEngine),
        modifiers: lod?.modifiersOn ?? true,
      );
    } else {
      posed.pose.setRest(model.data);
    }
    model.skeleton.evaluate(posed.pose, posed.nodeMatrices);
    if (!moving) p.previousNodes.setAll(0, posed.nodeMatrices);
  }

  /// Into [_socketWorld]: the frame of [node] — its matrix in [nodes] — on
  /// a model placed at [parentWorld], in engine axes.
  void _socketInto(Matrix4 parentWorld, Float32List nodes, int node) {
    final m = _node.storage;
    for (var i = 0; i < 16; i++) {
      m[i] = nodes[node * 16 + i];
    }
    // The joint's frame in engine axes: a model hung on the socket gets its
    // own axis turn when drawn, so the joint's is undone after.
    _socketWorld
      ..setFrom(parentWorld)
      ..multiply(gltfToEngine)
      ..multiply(_node)
      ..multiply(gltfToEngine);
  }

  /// Moves [t] to [m]'s position and rotation, keeping [t]'s scale.
  void _place(TransformComponent t, Matrix4 m) {
    final s = m.storage;
    t.position.setValues(s[12], s[13], s[14]);
    double length(int o) =>
        math.sqrt(s[o] * s[o] + s[o + 1] * s[o + 1] + s[o + 2] * s[o + 2]);
    final sx = length(0), sy = length(4), sz = length(8);
    if (sx < 1e-12 || sy < 1e-12 || sz < 1e-12) return;
    _rotation.setFromRotationElements(
      s[0] / sx,
      s[4] / sy,
      s[8] / sz, //
      s[1] / sx,
      s[5] / sy,
      s[9] / sz,
      s[2] / sx,
      s[6] / sy,
      s[10] / sz,
    );
    t.setRotation(_rotation);
  }
}

/// A socket parent's model, posed for its sockets once an update.
final class _SocketParent {
  _SocketParent(GpuModel model, TransformComponent transform)
    : posed = PosedModel(model),
      scratch = PlayerScratch(model.data.nodes.length),
      previousNodes = Float32List(model.data.nodes.length * 16),
      captures = transform.captureCount;

  /// The model in its pose now.
  final PosedModel posed;

  /// Where a blend is put together.
  final PlayerScratch scratch;

  /// Every node's model-space matrix at the update's start, 16 floats each.
  final Float32List previousNodes;

  /// Where the parent is now, and where it was drawn from at the update's
  /// start.
  final Matrix4 world = Matrix4.identity();
  final Matrix4 previousWorld = Matrix4.identity();

  /// The parent transform's capture count when last posed.
  int captures;

  /// The update it was last posed in.
  int posedAt = -1;

  final Map<String, int> _nodes = {};

  /// The index of the node called [name], or -1.
  int nodeNamed(String name) => _nodes[name] ??= posed.nodeNamed(name);
}
