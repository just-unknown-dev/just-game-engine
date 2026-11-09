import '../../ecs/ecs.dart';
import '../../animation/animation.dart';
import 'animation_3d_system.dart';
import 'graphics_3d_models.dart';
import 'model_components.dart';

/// Plays an animator graph's states on a 3-D model's skeleton: an entity
/// with an [AnimatorComponent], a [ModelComponent] and an
/// [AnimationPlayerComponent] (which it drives). A transition's duration
/// crossfades; a blend tree blends its motions, weighted by the graph's
/// parameters every update. It sets what the player plays at run time
/// (`playingClip`, `playingSpeed`, `playingLoop`), never what it saves.
///
/// `Graphics3D` registers it (`context.animationTargets`).
final class SkeletalAnimationTarget extends AnimationTarget {
  /// The one target; it keeps no state.
  const SkeletalAnimationTarget();

  @override
  bool drives(Entity entity) =>
      entity.hasComponent<AnimationPlayerComponent>() &&
      entity.hasComponent<ModelComponent>();

  @override
  AnimatorClips? clipsFor(Entity entity, World world) =>
      _ModelClips(entity, world.getSystem<Animation3DSystem>()?.models);

  /// Plays the runtime's output: the base layer on the player itself — a
  /// state entered plays its clip, or blends its blend tree's clips,
  /// crossfading from what played, a cut crossfade from the mix that showed
  /// — and each upper layer on one of the player's [AnimationPlayerComponent.layers],
  /// by its weight and blending, through its mask. An upper layer entering
  /// an empty state fades out over the transition's time, and one coming
  /// back from nothing fades in. While a state plays, a blend's weights
  /// follow the parameters and a speed parameter the speed.
  @override
  void apply(
    Entity entity,
    AnimatorComponent animator,
    AnimatorOutput output,
  ) => applyTo(
    entity.getComponent<AnimationPlayerComponent>()!,
    output,
    rootMotion: animator.applyRootMotion,
  );

  /// What [apply] does, to [player] alone: for a player on no entity — an
  /// editor's preview of an animator graph. With [rootMotion], a graph
  /// with root motion has [player] measure its root's travel (and take it
  /// out of the pose).
  static void applyTo(
    AnimationPlayerComponent player,
    AnimatorOutput output, {
    bool rootMotion = false,
  }) {
    final root = rootMotion ? output.rootMotion : null;
    player
      ..rootMotionBone = root?.bone
      ..rootMotionMode = root?.mode ?? AnimatorRootMotionMode.horizontal;
    final base = output.base;
    if (base.state != null && !base.isEmpty) {
      if (base.entered) {
        _start(player, base, base.fadeSeconds);
      } else {
        _follow(player, base);
      }
    }
    _layers(player, output);
  }

  static void _start(
    AnimationPlayerComponent player,
    AnimatorLayerOutput layer,
    double fade,
  ) {
    if (layer.isBlend) {
      player.playBlend(
        [for (final l in layer.leaves) l.clip],
        [for (final l in layer.leaves) l.weight],
        speeds: [for (final l in layer.leaves) l.speed],
        fade: fade,
      );
    } else {
      player.play(layer.leaves.single.clip, fade: fade, restart: true);
    }
    // Set after playing, so what fades out keeps its own speed and
    // looping.
    player
      ..playingSpeed = layer.speed
      ..playingLoop = layer.state!.loop ?? true
      ..startAt = layer.startAt;
  }

  static void _follow(AnimationPlayerComponent player, AnimatorLayerOutput l) {
    if (l.isBlend) {
      player.setBlendWeights([for (final leaf in l.leaves) leaf.weight]);
    }
    if (l.speedChanged) player.playingSpeed = l.speed;
  }

  static void _layers(AnimationPlayerComponent player, AnimatorOutput output) {
    final upper = output.layers.length - 1;
    while (player.layers.length > upper) {
      player.layers.removeLast();
    }
    for (var i = 1; i < output.layers.length; i++) {
      final out = output.layers[i];
      if (player.layers.length < i) {
        player.layers.add(AnimationLayerPlayback(out.name));
      } else if (player.layers[i - 1].name != out.name) {
        player.layers[i - 1] = AnimationLayerPlayback(out.name);
      }
      final layer = player.layers[i - 1]
        ..weight = out.weight
        ..additive = out.blending == AnimatorLayerBlending.additive
        ..bones = out.mask.bones
        ..recursive = out.mask.recursive;
      if (!out.entered) {
        if (!out.isEmpty) _follow(layer.player, out);
        continue;
      }
      if (out.isEmpty) {
        layer
          ..presenceTarget = 0
          ..presenceSeconds = out.fadeSeconds;
        continue;
      }
      // Nothing showed: start clean, and come in over the transition.
      final fresh = layer.presence <= 0;
      _start(layer.player, out, fresh ? 0 : out.fadeSeconds);
      layer.presenceTarget = 1;
      if (fresh) {
        layer.presenceSeconds = out.fadeSeconds;
        if (out.fadeSeconds <= 0) layer.presence = 1;
      }
    }
  }

  /// Plays [state] from its start, crossfading over [fade] seconds: what an
  /// animator's base layer does on entering it ([apply] plays the runtime's
  /// output the same way).
  @override
  void enter(Entity entity, AnimatorState state, {double fade = 0}) {
    final player = entity.getComponent<AnimationPlayerComponent>()!;
    final tree = state.blend;
    if (tree == null || tree.motions.isEmpty) {
      player.play(state.clipName, fade: fade, restart: true);
    } else {
      // Weights come with the first update; until then the first motion.
      player.playBlend(
        [for (final m in tree.motions) m.clip],
        [for (var i = 0; i < tree.motions.length; i++) i == 0 ? 1.0 : 0.0],
        speeds: [for (final m in tree.motions) m.speed],
        fade: fade,
      );
    }
    // Set after playing, so what fades out keeps its own speed and looping.
    player
      ..playingSpeed = state.speed
      ..playingLoop = state.loop ?? true;
  }

  /// Sets [state]'s blend weights from [animator]'s parameters.
  @override
  void update(
    Entity entity,
    AnimatorComponent animator,
    AnimatorState state,
    double deltaTime,
  ) {
    final tree = state.blend;
    if (tree == null) return;
    final x = AnimatorParameter.asNumber(animator.parameters[tree.parameter]);
    final y = AnimatorParameter.asNumber(animator.parameters[tree.parameterY]);
    entity.getComponent<AnimationPlayerComponent>()!.setBlendWeights(
      tree.weights(x, y),
    );
  }

  /// Cycles played, the way it plays: a clip played backwards goes from 0
  /// at its end to 1 at its start.
  @override
  double progress(
    Entity entity,
    AnimatorComponent animator,
    AnimatorState state,
  ) {
    final p = entity.getComponent<AnimationPlayerComponent>()!;
    if (p.startPending) return 0;
    final backwards = p.playingSpeed < 0;
    if (p.isBlending) return p.cycles + (backwards ? 1 - p.phase : p.phase);
    if (p.duration <= 0) return 0;
    final done = backwards ? p.duration - p.time : p.time;
    return p.cycles + done / p.duration;
  }

  /// Whether a clip that does not loop has reached its end — its start,
  /// played backwards.
  @override
  bool isComplete(Entity entity, AnimatorState state) {
    final p = entity.getComponent<AnimationPlayerComponent>()!;
    if (p.playingLoop || p.duration <= 0 || p.startPending) return false;
    if (p.playingSpeed < 0) return p.isBlending ? p.phase <= 0 : p.time <= 0;
    return p.isBlending ? p.phase >= 1 : p.time >= p.duration;
  }

  @override
  void release(Entity entity) {
    final player = entity.getComponent<AnimationPlayerComponent>();
    if (player == null) return;
    player.layers.clear();
    player.release(fade: 0);
  }
}

/// A model's clips, as the model loaded for its [ModelComponent] has them:
/// unknown until it has loaded, and a clip it lacks never ends. Every clip
/// loops unless its state says not.
final class _ModelClips extends AnimatorClips {
  _ModelClips(this.entity, this.models);

  final Entity entity;
  final Graphics3DModels? models;

  @override
  double? lengthOf(String clip) {
    final path = entity.getComponent<ModelComponent>()?.model ?? '';
    if (path.isEmpty) return null;
    final duration = models?.get(path)?.clips[clip]?.duration ?? 0;
    return duration > 0 ? duration : null;
  }
}
