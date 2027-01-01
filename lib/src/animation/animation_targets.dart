/// What an animator graph plays its states on: a sprite, a 3-D model's
/// skeleton, or a kit's own kind of animation.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import '../ecs/ecs.dart';
import 'animator_component.dart';
import 'animator_runtime.dart';

/// Something an `AnimatorSystem` plays a graph's states on: a sprite
/// (`SpriteAnimationTarget`, built in and tried first), a 3-D model's
/// skeleton, or a kit's own kind of animation.
///
/// An entity with an [AnimatorComponent] plays on the first registered
/// target that [drives] it (`context.animationTargets`); with none, its
/// animator does nothing.
///
/// Each step the system hands the target the runtime's output ([apply]),
/// which says what every layer plays and what changed. A target writes
/// only what changed — a state entered, a heavier motion, a new speed —
/// so a timeline's clip track that holds the clip for a while is not
/// written over. What it sets is runtime state only, never what a scene
/// saves.
abstract class AnimationTarget {
  /// Const constructor so subclasses can be const.
  const AnimationTarget();

  /// Whether this target plays on [entity].
  bool drives(Entity entity);

  /// How long [entity]'s clips are, for the runtime to keep each state's
  /// progress by: called once when an animator starts on [entity], the
  /// answer asked again every step. Null for a target that counts progress
  /// itself ([progress], [isComplete]).
  AnimatorClips? clipsFor(Entity entity, World world) => null;

  /// Loads what [graph] needs on [entity] before it plays — clips from
  /// other files, bone masks, a rig — so it never shows half-ready; null
  /// when there is nothing to wait for (the default). The animator starts
  /// once the future completes, whether or not it succeeds.
  Future<void>? prepare(Entity entity, AnimatorGraph graph, World world) =>
      null;

  /// Plays [output] on [entity]. By default the base layer, through
  /// [enter] (on a state entered) and [update] (every step).
  void apply(Entity entity, AnimatorComponent animator, AnimatorOutput output) {
    final base = output.base;
    final state = base.state;
    if (state == null) return;
    if (base.entered) enter(entity, state, fade: base.fadeSeconds);
    update(entity, animator, state, base.entered ? 0 : output.deltaTime);
  }

  /// [entity] enters [state], blending from what it played over [fade]
  /// seconds where it can. What the default [apply] calls.
  void enter(Entity entity, AnimatorState state, {double fade = 0}) {}

  /// Once per update while in [state], after the animator's parameters are
  /// filled. What the default [apply] calls.
  void update(
    Entity entity,
    AnimatorComponent animator,
    AnimatorState state,
    double deltaTime,
  ) {}

  /// How far through [state]'s clip [entity] is, 0–1; a looping clip
  /// counts on past 1. Read only for a target with no [clipsFor].
  double progress(
    Entity entity,
    AnimatorComponent animator,
    AnimatorState state,
  ) => 0;

  /// Whether [state]'s clip has played to its end and stopped. Read only
  /// for a target with no [clipsFor].
  bool isComplete(Entity entity, AnimatorState state) => false;

  /// Turns [entity] to face left ([left]) or right: what an animator facing
  /// its velocity asks (runtime only). Nothing by default.
  void face(Entity entity, bool left) {}

  /// [entity]'s animator has gone — taken off, switched off, playing
  /// another graph: hand what it drove back to what was authored.
  void release(Entity entity) {}
}

/// The [AnimationTarget]s of one engine context, tried in the order they
/// were registered. Register a package's own from its `ContextExtension`.
final class AnimationTargets {
  final List<AnimationTarget> _targets = [];

  /// Every target, in the order tried.
  List<AnimationTarget> get all => List.unmodifiable(_targets);

  /// Adds [target]; one of the same runtime type is replaced in place (so
  /// a hot reload's re-registration doesn't add a second).
  void register(AnimationTarget target) {
    final at = _targets.indexWhere((t) => t.runtimeType == target.runtimeType);
    if (at >= 0) {
      _targets[at] = target;
    } else {
      _targets.add(target);
    }
  }

  /// The first target that drives [entity], or null.
  AnimationTarget? targetFor(Entity entity) {
    for (final target in _targets) {
      if (target.drives(entity)) return target;
    }
    return null;
  }
}
