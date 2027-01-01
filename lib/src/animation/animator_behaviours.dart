/// Game code an animator's states run as they are entered, played and
/// left: Unity's StateMachineBehaviour.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show AnimatorParameter, AnimatorState, AnimatorStateBehaviour;

import '../ecs/ecs.dart';
import 'animator_component.dart';
import 'animator_runtime.dart';

/// One setting a state behaviour reads, edited per state in the Animator:
/// a duration, a switch, a name.
final class AnimatorBehaviourParam {
  /// The setting called [name], of [kind] — [FieldTypes.decimal],
  /// [FieldTypes.integer], [FieldTypes.boolean], [FieldTypes.text] or
  /// [FieldTypes.enumeration] (one of [options]) — at [defaultValue] until
  /// a state sets it.
  const AnimatorBehaviourParam(
    this.name,
    this.kind, {
    this.defaultValue,
    this.min,
    this.max,
    this.options = const [],
    this.description = '',
  });

  /// What it is called, in the state's `params`.
  final String name;

  /// What kind of value it is, and so how the Animator edits it.
  final FieldType kind;

  /// What it is when a state does not set it.
  final Object? defaultValue;

  /// The least a number may be; null for no floor.
  final double? min;

  /// The most a number may be; null for no ceiling.
  final double? max;

  /// What an [FieldTypes.enumeration] may be.
  final List<String> options;

  /// What it does, for the Animator's tooltip.
  final String description;
}

/// Game code a state runs: [onEnter] as an animator's layer enters it,
/// [onUpdate] every frame it stays, [onExit] as it leaves — or as the
/// animator stops (taken off, switched to another graph, started over),
/// so what [onEnter] did can always be undone.
///
/// Registered once per engine under an id (`context.animatorBehaviours`);
/// a state names the ids it runs, with settings ([params]) edited in the
/// Animator. One object serves every state and animator that names it, so
/// what it keeps per call belongs on the entity — on runtime fields, never
/// the ones a scene saves.
abstract class AnimatorBehaviour {
  /// A behaviour.
  const AnimatorBehaviour();

  /// Its name, in the Animator.
  String get label;

  /// What it does, in the Animator.
  String get description => '';

  /// The settings it reads.
  List<AnimatorBehaviourParam> get params => const [];

  /// A layer entered a state that runs it.
  void onEnter(AnimatorBehaviourCall call) {}

  /// A layer stayed in a state that runs it, another frame.
  void onUpdate(AnimatorBehaviourCall call) {}

  /// A layer left a state that runs it, or its animator stopped.
  void onExit(AnimatorBehaviourCall call) {}
}

/// One call of an [AnimatorBehaviour]: on whose animator, in which state of
/// which layer, with which settings.
final class AnimatorBehaviourCall {
  /// A call for [entity]'s [animator], in [state] (at [path]) on layer
  /// [layer], with [use]'s settings over [behaviour]'s defaults.
  AnimatorBehaviourCall({
    required this.entity,
    required this.animator,
    required this.behaviour,
    required this.use,
    required this.state,
    required this.path,
    this.layer = 0,
    this.output,
    this.deltaTime = 0,
  });

  /// Whose animator.
  final Entity entity;

  /// The animator: its parameters may be written, as game code would.
  final AnimatorComponent animator;

  /// What runs.
  final AnimatorBehaviour behaviour;

  /// The state's naming of it, with its settings.
  final AnimatorStateBehaviour use;

  /// The state.
  final AnimatorState state;

  /// The state's path in its layer.
  final String path;

  /// The layer's index: 0 is the base layer.
  final int layer;

  /// What the layer is doing — its time in the state, its progress; null
  /// as the animator stops.
  final AnimatorLayerOutput? output;

  /// Seconds since the last frame; 0 on entering and leaving.
  final double deltaTime;

  /// The setting called [name]: the state's, else the behaviour's default.
  Object? param(String name) {
    if (use.params.containsKey(name)) return use.params[name];
    for (final p in behaviour.params) {
      if (p.name == name) return p.defaultValue;
    }
    return null;
  }

  /// [param] as a number, as a condition reads one; 0 when unset.
  double number(String name) => AnimatorParameter.asNumber(param(name));

  /// [param] as a switch, as a condition reads one; false when unset.
  bool flag(String name) => AnimatorParameter.asBool(param(name));

  /// [param] as text; empty when unset.
  String text(String name) => param(name)?.toString() ?? '';
}

/// The behaviours an engine's animator states can run, by id.
///
/// A kit registers its own — a platformer's `platformer.lockMovement` —
/// for its graphs to name; the Animator lists them, with their settings.
/// Each engine has its own (`engine.context.animatorBehaviours`).
final class AnimatorBehaviours {
  final Map<String, AnimatorBehaviour> _byId = {};

  /// Adds (or replaces) [behaviour] under [id].
  void register(String id, AnimatorBehaviour behaviour) =>
      _byId[id] = behaviour;

  /// Removes the behaviour under [id]; nothing when there is none.
  void unregister(String id) => _byId.remove(id);

  /// The behaviour under [id], or null — a state naming it then runs
  /// nothing for it.
  AnimatorBehaviour? of(String id) => _byId[id];

  /// Every id, sorted, for an editor's list.
  List<String> get ids => _byId.keys.toList()..sort();
}
