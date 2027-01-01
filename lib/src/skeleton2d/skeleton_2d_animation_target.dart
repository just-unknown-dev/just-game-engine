/// The animator playing a 2-D skeleton.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../animation/animation_targets.dart';
import '../animation/animator_component.dart';
import '../animation/animator_runtime.dart';
import '../ecs/ecs.dart';
import 'bone_player_2d.dart';
import 'skeleton_2d_component.dart';
import 'skeletons_2d.dart';

/// Plays an animator on a [Skeleton2DComponent]: its states' clips —
/// blends, layers through masks (bones, or a `.bonemask.json` naming the
/// skeleton's groups), additive layers — crossfading as its transitions
/// say. The skeleton's system writes the pose each step ([BonePlayer2D]);
/// facing velocity turns it round.
final class Skeleton2DAnimationTarget extends AnimationTarget {
  /// The target.
  const Skeleton2DAnimationTarget();

  @override
  bool drives(Entity entity) => entity.hasComponent<Skeleton2DComponent>();

  @override
  AnimatorClips? clipsFor(Entity entity, World world) => _Clips(entity);

  @override
  Future<void>? prepare(Entity entity, AnimatorGraph graph, World world) async {
    final c = entity.getComponent<Skeleton2DComponent>();
    if (c == null || c.skeleton.isEmpty) return;
    final skeletons = world.context.skeletons2D;
    try {
      await skeletons.load(c.skeleton);
    } catch (_) {
      // Said by the skeleton's system; plays nothing meanwhile.
    }
    await Future.wait([
      for (final l in graph.allLayers)
        if (l.mask.asset.isNotEmpty) skeletons.loadMask(l.mask.asset),
    ]);
  }

  @override
  void apply(Entity entity, AnimatorComponent animator, AnimatorOutput output) {
    final c = entity.getComponent<Skeleton2DComponent>();
    final instance = c?.instance;
    final world = entity.world;
    if (c == null || instance == null || world == null) return;
    final skeletons = world.context.skeletons2D;
    instance.animated = true;
    final player = instance.player ??= BonePlayer2D(instance.data);
    player.apply(
      output,
      (mask) => boneMask2D(
        instance.data,
        mask,
        mask.asset.isEmpty ? null : skeletons.maskReady(mask.asset),
      ),
    );
  }

  @override
  void face(Entity entity, bool left) =>
      entity.getComponent<Skeleton2DComponent>()?.facingOverride = left;

  @override
  void release(Entity entity) {
    final c = entity.getComponent<Skeleton2DComponent>();
    if (c == null) return;
    c.facingOverride = null;
    c.instance
      ?..animated = false
      ..player = null;
  }
}

/// A skeleton's clips' lengths: unknown until it has loaded.
final class _Clips extends AnimatorClips {
  _Clips(this.entity);

  final Entity entity;

  @override
  double? lengthOf(String clip) {
    final d = entity
        .getComponent<Skeleton2DComponent>()
        ?.instance
        ?.data
        .clipNamed(clip)
        ?.duration;
    return d != null && d > 0 ? d : null;
  }

  @override
  bool loops(String clip) =>
      entity
          .getComponent<Skeleton2DComponent>()
          ?.instance
          ?.data
          .clipNamed(clip)
          ?.clip
          .loop ??
      true;
}
