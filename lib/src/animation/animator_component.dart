library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import '../ecs/ecs.dart';
import 'animator_runtime.dart';

/// Runs an animation state machine on this entity: the graph decides which
/// clip the entity's [SpriteAnimationComponent] plays.
///
/// The graph is an `.animator.json` asset. Its parameters are the knobs —
/// some bound to the entity itself (speed, grounded) and filled in by
/// [AnimatorSystem], the rest set from game code with [setFloat] and
/// friends.
class AnimatorComponent extends Component {
  /// An animator running the graph at [graphPath] — none while it is empty
  /// — switched on, and not flipping the sprite to face its velocity.
  AnimatorComponent({
    this.graphPath = '',
    this.enabled = true,
    this.faceVelocity = false,
    this.applyRootMotion = false,
  });

  /// Asset path of the graph (e.g. `assets/sprites/hero.animator.json`).
  String graphPath;

  /// When false the animator holds its state and changes nothing.
  bool enabled;

  /// Flip the sprite to face the way the entity moves horizontally, keeping
  /// the last direction while it stands still.
  bool faceVelocity;

  /// Whether a 3-D model's clips move the entity, when the graph has root
  /// motion: how far its root bone travels moves it — its character body,
  /// or its transform — rather than the pose.
  bool applyRootMotion;

  // ── Runtime state (driven by AnimatorSystem) ─────────────────────────────

  /// Current parameter values, by name. Filled from the graph's defaults
  /// when it loads; values set before that are kept.
  final Map<String, Object> parameters = {};

  /// The base layer's state, by its path (`Locomotion/run` inside a
  /// sub-machine); empty until the graph has loaded. Set it to jump there
  /// at the next update, with no crossfade.
  String currentState = '';

  /// The base layer's state before this one; empty at the start.
  String previousState = '';

  /// Seconds spent in [currentState].
  double stateTime = 0.0;

  /// What the graph decided at the last update: every layer's state, what
  /// it plays, the events sent. Null until the graph has loaded. Read it;
  /// the system writes it.
  AnimatorOutput? output;

  /// Layer weights set from game code, by layer name, over the graph's
  /// own: see [setLayerWeight].
  final Map<String, double> layerWeights = {};

  /// Shows the layer called [layer] by [weight], 0–1, whatever the graph
  /// says, until [clearLayerWeight].
  void setLayerWeight(String layer, double weight) =>
      layerWeights[layer] = weight;

  /// Lets the graph weigh the layer called [layer] again.
  void clearLayerWeight(String layer) => layerWeights.remove(layer);

  /// The path of the state the layer at [layer] (0 is the base) is in;
  /// empty before it has entered one, or with no such layer.
  String stateOf(int layer) {
    final layers = output?.layers;
    if (layers == null || layer < 0 || layer >= layers.length) return '';
    return layers[layer].path;
  }

  /// Whether the layer at [layer] is in the state at [path], or anywhere
  /// inside the sub-machine at [path].
  bool isInState(String path, {int layer = 0}) {
    final now = layer == 0 ? currentState : stateOf(layer);
    return now == path || now.startsWith('$path${AnimatorMachine.separator}');
  }

  /// Whether a state any layer is in has [tag].
  bool hasTag(String tag) => output?.hasTag(tag) ?? false;

  /// Whether a state any layer is in has its window [name] open.
  bool isWindowOpen(String name) => output?.isWindowOpen(name) ?? false;

  /// Sets the parameter called [name] to [value]. A parameter bound to a
  /// source is overwritten each frame that source reads a value.
  void setFloat(String name, double value) => parameters[name] = value;

  /// Sets the parameter called [name] to [value]. A parameter bound to a
  /// source is overwritten each frame that source reads a value.
  void setInt(String name, int value) => parameters[name] = value;

  /// Sets the parameter called [name] to [value]. A parameter bound to a
  /// source is overwritten each frame that source reads a value.
  void setBool(String name, bool value) => parameters[name] = value;

  /// Sets a trigger; the transition that uses it switches it off again.
  void setTrigger(String name) => parameters[name] = true;

  /// Switches the trigger called [name] off without any transition having
  /// taken it.
  void resetTrigger(String name) => parameters[name] = false;

  /// The parameter called [name] as a double; 0 when it is unset. Read as
  /// [AnimatorParameter.asNumber] reads it, as conditions do: a bool
  /// (a trigger, say) is 1 or 0.
  double getFloat(String name) => AnimatorParameter.asNumber(parameters[name]);

  /// The parameter called [name] as an int (a double is truncated); 0 when
  /// it is unset. Read as [getFloat] reads it: a bool is 1 or 0.
  int getInt(String name) =>
      AnimatorParameter.asNumber(parameters[name]).toInt();

  /// Whether the parameter called [name] is on. Read as
  /// [AnimatorParameter.asBool] reads it, as conditions do: `true`, or a
  /// number other than 0. False when it is unset.
  bool getBool(String name) => AnimatorParameter.asBool(parameters[name]);

  // ── Actions ──────────────────────────────────────────────────────────────

  /// What game code asked of the slot layers since the last update, in
  /// order: the `AnimatorSystem` carries them out. Runtime only.
  final List<AnimatorActionRequest> actionRequests = [];

  /// Plays [action] on a slot layer over what the states are doing —
  /// Unreal's montage: an `.animaction.json` by path, or a clip by name.
  /// On the slot layer called [slot] (the action's own, else the graph's
  /// first), fading in over [fadeIn] and out over [fadeOut] (the action's
  /// when null), at [speed] times its own, from [section]. One playing
  /// there is cut short. Starts at the next update; the system's
  /// `actionEnded` says when it is over.
  void playAction(
    String action, {
    String? slot,
    double? fadeIn,
    double? fadeOut,
    double? speed,
    String? section,
  }) => actionRequests.add(
    AnimatorActionRequest._(
      AnimatorActionRequestKind.play,
      action,
      slot: slot,
      fadeIn: fadeIn,
      fadeOut: fadeOut,
      speed: speed,
      section: section,
    ),
  );

  /// Fades out the action on [slot] (the first slot when null) over
  /// [fadeOut] seconds, its own when null.
  void stopAction({String? slot, double? fadeOut}) => actionRequests.add(
    AnimatorActionRequest._(
      AnimatorActionRequestKind.stop,
      '',
      slot: slot,
      fadeOut: fadeOut,
    ),
  );

  /// Has the action on [slot] go on to [section] as the section it plays
  /// ends — a combo's next swing, pressed while the last plays.
  void setNextSection(String section, {String? slot}) => actionRequests.add(
    AnimatorActionRequest._(
      AnimatorActionRequestKind.nextSection,
      section,
      slot: slot,
    ),
  );

  /// Jumps the action on [slot] to [section] at once.
  void jumpToSection(String section, {String? slot}) => actionRequests.add(
    AnimatorActionRequest._(
      AnimatorActionRequestKind.jumpToSection,
      section,
      slot: slot,
    ),
  );

  /// Whether an action plays on a slot layer — on [slot], when given, and
  /// [action] (by its title), when given — as of the last update.
  bool isPlayingAction({String? slot, String? action}) {
    final out = output;
    if (out == null) return false;
    for (final l in out.layers) {
      if (l.action == null) continue;
      if (slot != null && l.name != slot) continue;
      if (action != null && l.action != action) continue;
      return true;
    }
    return false;
  }

  // ── Being held ───────────────────────────────────────────────────────────

  final Set<Object> _holders = Set.identity();

  /// Whether something plays the model in its place for now: a cutscene.
  /// Its state waits, and nothing it would send is sent.
  bool get isHeld => _holders.isNotEmpty;

  /// Has it wait while [holder] plays the model, until [letGo]. Several may
  /// hold it at once.
  void hold(Object holder) => _holders.add(holder);

  /// [holder] is done; it goes on in the state it was in once nobody holds
  /// it.
  void letGo(Object holder) => _holders.remove(holder);

  /// Forgets the current state, so the animator starts again from the
  /// graph's entry.
  void restart() {
    currentState = '';
    previousState = '';
    stateTime = 0.0;
    output = null;
  }

  @override
  String toString() => 'Animator($graphPath, state: $currentState)';
}

/// What an [AnimatorActionRequest] asks.
enum AnimatorActionRequestKind {
  /// [AnimatorComponent.playAction].
  play,

  /// [AnimatorComponent.stopAction].
  stop,

  /// [AnimatorComponent.setNextSection].
  nextSection,

  /// [AnimatorComponent.jumpToSection].
  jumpToSection,
}

/// One thing game code asked of an animator's slot layers, waiting for the
/// next update.
final class AnimatorActionRequest {
  AnimatorActionRequest._(
    this.kind,
    this.target, {
    this.slot,
    this.fadeIn,
    this.fadeOut,
    this.speed,
    this.section,
  });

  /// What is asked.
  final AnimatorActionRequestKind kind;

  /// The action (a path, or a clip) to play, or the section to go to.
  final String target;

  /// The slot layer, by name; null for the action's own or the first.
  final String? slot;

  /// Seconds to fade in over; null for the action's own.
  final double? fadeIn;

  /// Seconds to fade out over; null for the action's own.
  final double? fadeOut;

  /// Times the action's own speed; null for 1.
  final double? speed;

  /// The section to start from; null for the first.
  final String? section;
}
