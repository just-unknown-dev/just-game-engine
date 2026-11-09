/// What animators keep per engine: what their parameters can be bound to,
/// what they play on, and where their graphs come from.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show AnimatorAction, AnimatorGraph, AnimatorOverrideSet;

import '../ecs/engine_context.dart';
import 'animation_targets.dart';
import 'animator_behaviours.dart';
import 'animator_bindings.dart';
import 'sprite_animation_target.dart';

/// Loads an animator graph by path.
typedef AnimatorGraphLoader = Future<AnimatorGraph> Function(String path);

/// Loads an override set (`.animoverride.json`) by path.
typedef AnimatorOverrideSetLoader =
    Future<AnimatorOverrideSet> Function(String path);

/// Loads an action (`.animaction.json`) by path.
typedef AnimatorActionLoader = Future<AnimatorAction> Function(String path);

/// The animation state of one [EngineContext]; read it through
/// [ContextAnimation].
final class AnimationContextState {
  AnimationContextState._(this._context)
    : bindings = AnimatorBindings(withBuiltIns: _context.withBuiltIns) {
    graphs = bundleLoader;
    overrideSets = bundleOverrideSetLoader;
    actions = bundleActionLoader;
    // Sprites first: an entity with one plays on it, whatever else it has.
    targets.register(const SpriteAnimationTarget());
  }

  /// [context]'s state, made the first time it is asked for.
  static AnimationContextState of(EngineContext context) =>
      context.slot(_key, () => AnimationContextState._(context));

  static final Object _key = Object();

  final EngineContext _context;

  /// See [ContextAnimation.animatorBindings].
  final AnimatorBindings bindings;

  /// See [ContextAnimation.animationTargets].
  final AnimationTargets targets = AnimationTargets();

  /// See [ContextAnimation.animatorBehaviours].
  final AnimatorBehaviours behaviours = AnimatorBehaviours();

  /// See [ContextAnimation.animatorGraphs].
  late AnimatorGraphLoader graphs;

  /// See [ContextAnimation.animatorOverrideSets].
  late AnimatorOverrideSetLoader overrideSets;

  /// See [ContextAnimation.animatorActions].
  late AnimatorActionLoader actions;

  /// Reads an animator graph from the context's bundle: the default
  /// [graphs].
  Future<AnimatorGraph> bundleLoader(String path) async =>
      AnimatorGraph.parse(await _context.bundle.loadString(path));

  /// Reads an override set from the context's bundle: the default
  /// [overrideSets].
  Future<AnimatorOverrideSet> bundleOverrideSetLoader(String path) async =>
      AnimatorOverrideSet.parse(await _context.bundle.loadString(path));

  /// Reads an action from the context's bundle: the default [actions].
  Future<AnimatorAction> bundleActionLoader(String path) async =>
      AnimatorAction.parse(await _context.bundle.loadString(path));
}

/// An engine's animation state, on its [EngineContext].
extension ContextAnimation on EngineContext {
  /// What an animator graph's parameters can be bound to.
  AnimatorBindings get animatorBindings =>
      AnimationContextState.of(this).bindings;

  /// The game code animator states can run ([AnimatorBehaviour]), by id:
  /// what a kit registers for its graphs to name.
  AnimatorBehaviours get animatorBehaviours =>
      AnimationContextState.of(this).behaviours;

  /// What animator graphs play on: sprites ([SpriteAnimationTarget],
  /// first), and what a package registers from its extension (a 3-D
  /// model's skeleton).
  AnimationTargets get animationTargets =>
      AnimationContextState.of(this).targets;

  /// Loads animator graphs for the `AnimatorSystem`. The bundle by default;
  /// an authoring tool points it at the project's files (`overrideLoaders`).
  AnimatorGraphLoader get animatorGraphs =>
      AnimationContextState.of(this).graphs;
  set animatorGraphs(AnimatorGraphLoader value) =>
      AnimationContextState.of(this).graphs = value;

  /// Loads override sets (`.animoverride.json`) for the `AnimatorSystem`:
  /// an animator naming one runs its graph with its clips. The bundle by
  /// default; an authoring tool points it at the project's files.
  AnimatorOverrideSetLoader get animatorOverrideSets =>
      AnimationContextState.of(this).overrideSets;
  set animatorOverrideSets(AnimatorOverrideSetLoader value) =>
      AnimationContextState.of(this).overrideSets = value;

  /// Loads actions (`.animaction.json`) for the `AnimatorSystem`: what
  /// `AnimatorComponent.playAction` plays when it names one. The bundle by
  /// default; an authoring tool points it at the project's files.
  AnimatorActionLoader get animatorActions =>
      AnimationContextState.of(this).actions;
  set animatorActions(AnimatorActionLoader value) =>
      AnimationContextState.of(this).actions = value;
}
