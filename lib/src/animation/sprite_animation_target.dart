/// The built-in animation target: an animator graph played on a sprite.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../ecs/ecs.dart';
import '../sprites/sprite_animation_component.dart';
import '../sprites/sprite_systems.dart';
import 'animation_targets.dart';
import 'animator_component.dart';
import 'animator_runtime.dart';

/// Plays an animator graph on an entity's [SpriteAnimationComponent],
/// which it drives through its runtime fields (`playingClip`,
/// `playingSpeed`, the looping), never what the scene saves. Registered
/// first in every context, so a sprite plays on its sprite whatever else
/// the entity has.
///
/// A sprite shows one clip, so of the graph's layers it shows the topmost
/// whose state plays something and that is half shown or more (it stays
/// shown down to 0.4, so a weight hovering at a half doesn't flicker), and
/// else the base layer. When the shown layer changes, the newly shown one
/// picks up where its own clock is. A blend tree plays its heaviest
/// motion: an 8-way sprite picks its direction that way. A crossfade cuts.
final class SpriteAnimationTarget extends AnimationTarget {
  /// The one target; it keeps no state.
  const SpriteAnimationTarget();

  /// The weight a layer needs to be shown.
  static const double showAt = 0.5;

  /// The weight below which a shown layer stops being shown.
  static const double hideBelow = 0.4;

  @override
  bool drives(Entity entity) => entity.hasComponent<SpriteAnimationComponent>();

  @override
  AnimatorClips? clipsFor(Entity entity, World world) =>
      _SpriteClips(entity, world.getSystem<SpriteAnimationSystem>());

  @override
  void apply(Entity entity, AnimatorComponent animator, AnimatorOutput output) {
    final sprite = entity.getComponent<SpriteAnimationComponent>()!;
    final layers = output.layers;
    var pick = -1;
    for (var i = layers.length - 1; i >= 1; i--) {
      final l = layers[i];
      if (l.isEmpty) continue;
      final need = i == output.shownLayer ? hideBelow : showAt;
      if (l.weight >= need) {
        pick = i;
        break;
      }
    }
    if (pick < 0) {
      if (layers.first.isEmpty) return;
      pick = 0;
    }
    final layer = layers[pick];
    final state = layer.state!;
    final motion = layer.heaviest!;
    final switched = pick != output.shownLayer;
    output.shownLayer = pick;
    final speed = layer.speed * motion.speed;

    if (layer.entered || switched) {
      sprite
        ..playingSpeed = speed
        ..switchClip(
          motion.clip,
          restartIfSame: layer.entered,
          loop: state.loop,
        );
      // Entered at an offset, or shown again partway through.
      final at = layer.entered
          ? layer.startAt
          : layer.progress - layer.progress.floorToDouble();
      final cycle = layer.cycle;
      if (at > 0 && cycle != null && cycle > 0) {
        sprite.elapsed =
            at * cycle * (layer.isBlend ? motion.speed.abs() : 1.0);
      }
      return;
    }
    if (layer.isBlend && motion.clip != sprite.playingClip) {
      sprite
        ..playingSpeed = speed
        ..switchClip(motion.clip, restartIfSame: false, loop: state.loop);
      return;
    }
    if (layer.speedChanged) sprite.playingSpeed = speed;
  }

  /// Mirrors the sprite to face left (runtime: `playingFlipX`).
  @override
  void face(Entity entity, bool left) =>
      entity.getComponent<SpriteAnimationComponent>()?.playingFlipX = left;

  @override
  void release(Entity entity) =>
      entity.getComponent<SpriteAnimationComponent>()?.release();
}

/// A sprite's clips, from the atlas its [SpriteAnimationSystem] loaded: a
/// clip it lacks is every frame of the atlas at a tenth of a second, as the
/// sprite plays it. A blend plays its heaviest clip.
final class _SpriteClips extends AnimatorClips {
  _SpriteClips(this.entity, this.sprites);

  final Entity entity;
  final SpriteAnimationSystem? sprites;

  @override
  double? lengthOf(String clip) {
    final atlas = sprites?.atlasOf(entity);
    if (atlas == null) return null;
    final named = atlas.getClip(clip);
    if (named != null) return named.totalDuration;
    return atlas.regionNames.length * 0.1;
  }

  @override
  bool loops(String clip) =>
      sprites?.atlasOf(entity)?.getClip(clip)?.loop ?? true;

  @override
  double? cycleOf(List<AnimatorBlendLeaf> leaves) {
    final h = _heaviest(leaves);
    if (h == null) return null;
    final length = lengthOf(h.clip);
    if (length == null) return null;
    final speed = h.speed.abs();
    return speed > 0 ? length / speed : length;
  }

  @override
  bool loopsBlend(List<AnimatorBlendLeaf> leaves) {
    final h = _heaviest(leaves);
    return h == null || loops(h.clip);
  }

  static AnimatorBlendLeaf? _heaviest(List<AnimatorBlendLeaf> leaves) {
    AnimatorBlendLeaf? best;
    for (final l in leaves) {
      if (best == null || l.weight > best.weight) best = l;
    }
    return best;
  }
}
