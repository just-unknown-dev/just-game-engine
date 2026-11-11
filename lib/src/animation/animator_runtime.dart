/// The animator graph, run: a world-free state machine an `AnimatorSystem`
/// steps for each entity, and an editor steps on its own to preview a
/// graph without playing the game.
library;

import 'dart:math' as math;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

/// What the runtime knows of clips: how long each is and whether it loops.
/// A target gives one for the entity it drives (a sprite's atlas, a
/// model's clips), and an editor one for the source a graph's clips come
/// from, so both measure a state's progress the same way.
abstract class AnimatorClips {
  /// Const constructor so subclasses can be const.
  const AnimatorClips();

  /// [clip]'s length in seconds at speed 1; null while it is not known — its
  /// atlas or model still loading, or a clip the source does not have. A
  /// state whose length is not known holds: its exit times are not
  /// reached.
  double? lengthOf(String clip);

  /// Whether [clip] loops when its state does not say.
  bool loops(String clip) => true;

  /// How long one pass of a blend of [leaves] takes, in seconds at speed 1;
  /// null while not known. By default the 3-D rule ([animationCycleOf]).
  double? cycleOf(List<AnimatorBlendLeaf> leaves) =>
      animationCycleOf(leaves, lengthOf);

  /// Whether a blend of [leaves] loops when its state does not say.
  bool loopsBlend(List<AnimatorBlendLeaf> leaves) => true;
}

/// Clip lengths from a map, for tests and tools.
class AnimatorClipLengths extends AnimatorClips {
  /// Clips of [lengths] seconds; those in [notLooping] don't loop.
  const AnimatorClipLengths(this.lengths, {this.notLooping = const {}});

  /// Each clip's length in seconds.
  final Map<String, double> lengths;

  /// The clips that don't loop.
  final Set<String> notLooping;

  @override
  double? lengthOf(String clip) => lengths[clip];

  @override
  bool loops(String clip) => !notLooping.contains(clip);
}

/// How long one pass of a blend of [leaves] takes, in seconds at speed 1,
/// with each clip's length from [lengthOf]: each clip's length over its
/// weighted mean speed, weighted by its share. A clip played by several
/// motions counts once, with all of them. Null when no clip in it has a
/// known length.
///
/// The stride of a walk at one speed is the same as at another, so between
/// two of them its feet keep to the ground; a long idle keeps near its own
/// pace as a walk comes in.
double? animationCycleOf(
  List<AnimatorBlendLeaf> leaves,
  double? Function(String clip) lengthOf,
) {
  var cycle = 0.0, total = 0.0;
  for (var i = 0; i < leaves.length; i++) {
    final clip = leaves[i].clip;
    var seen = false;
    for (var k = 0; k < i; k++) {
      if (leaves[k].clip == clip) seen = true;
    }
    if (seen) continue;
    final duration = lengthOf(clip) ?? 0;
    if (duration <= 0) continue;
    var w = 0.0, rate = 0.0;
    for (var j = i; j < leaves.length; j++) {
      final wj = leaves[j].weight;
      if (leaves[j].clip != clip || wj <= 0) continue;
      w += wj;
      final speed = leaves[j].speed.abs();
      rate += wj * (speed > 0 ? speed : 1.0);
    }
    if (w <= 0) continue;
    cycle += w * w * duration / rate;
    total += w;
  }
  return total > 0 ? cycle / total : null;
}

/// A state's progress measured outside the runtime: a timeline's laps, or
/// an old-style target's own count. [progress] counts passes (a loop goes
/// past 1); [done] is a clip that has played to its end and stopped.
typedef AnimatorMeasure = ({double progress, bool done});

/// An event a state sent as its clip passed a moment of it.
class AnimatorFiredEvent {
  /// [name], sent by the state at [path] of layer [layer].
  const AnimatorFiredEvent(this.layer, this.path, this.name, this.signal);

  /// The layer's index (0 is the base layer).
  final int layer;

  /// The state's path in its layer.
  final String path;

  /// What was sent.
  final String name;

  /// Whether it also goes out on the engine's named signals.
  final bool signal;
}

/// An action that stopped playing on a slot layer this step: played out,
/// or cut short — stopped, or another started over it.
class AnimatorActionEnd {
  /// [action], on layer [layer]; [interrupted] when cut short.
  const AnimatorActionEnd(this.layer, this.action, {this.interrupted = false});

  /// The slot layer's index.
  final int layer;

  /// The action's title ([AnimatorAction.title]).
  final String action;

  /// Whether it was cut short rather than played out.
  final bool interrupted;
}

/// One layer after a step: what it plays, how much of it shows, and what
/// changed. Reused from step to step: read it, don't keep it.
class AnimatorLayerOutput {
  AnimatorLayerOutput._(this.index, this.name);

  /// Its index in the graph's layers (0 is the base layer).
  final int index;

  /// Its name.
  final String name;

  /// How much of it shows, 0–1.
  double weight = 1;

  /// How it goes over the layers below.
  AnimatorLayerBlending blending = AnimatorLayerBlending.override;

  /// The bones it moves.
  AnimatorMask mask = const AnimatorMask();

  /// The path of the state it is in; empty before it has entered one.
  String path = '';

  /// The state it is in; null before it has entered one.
  AnimatorState? state;

  /// The path of the state it was in before.
  String previousPath = '';

  /// Whether it entered [state] this step.
  bool entered = false;

  /// Whether this step's entry cut a crossfade short: what showed is the
  /// mix that was crossfading, frozen, rather than the old state's clip.
  bool interrupted = false;

  /// Seconds the entry crossfades over; 0 cuts.
  double fadeSeconds = 0;

  /// The shape of that crossfade.
  AnimatorCurve curve = AnimatorCurve.linear;

  /// Where in its clip the state entered this step starts, 0–1.
  double startAt = 0;

  /// The clips it plays and their shares: one clip at 1, a blend tree's
  /// clips (with nested trees taken apart, every one in a fixed order,
  /// those out of play at 0), or none for an empty state.
  final List<AnimatorBlendLeaf> leaves = [];

  /// Whether [state] plays a blend tree.
  bool isBlend = false;

  /// How fast it plays: the state's speed times its speed parameter.
  double speed = 1;

  /// Whether [speed] changed this step without a state being entered — a
  /// speed parameter moved.
  bool speedChanged = false;

  /// Whether it loops.
  bool loop = true;

  /// How far through the state it is, in passes: a loop counts on past 1.
  double progress = 0;

  /// Whether a clip that doesn't loop has played to its end.
  bool done = false;

  /// Seconds in [state].
  double time = 0;

  /// One pass of what it plays, in seconds at speed 1 (a blend's motions'
  /// own speeds counted); null while not known.
  double? cycle;

  /// While it crossfades into [state], how far, 0–1; null when it isn't.
  double? transitionProgress;

  /// While it crossfades, the path of the state it fades from.
  String transitionFrom = '';

  /// A timeline to play from its start, this step: the state entered has
  /// one.
  String? startTimeline;

  /// Whether the timeline the state left played stops, this step.
  bool stopTimeline = false;

  /// The windows of [state] open now.
  final Set<String> openWindows = {};

  /// On a slot layer, the title of the action playing; null when none is.
  String? action;

  /// The section of [action] playing; null for the whole clip.
  String? section;

  /// Whether it plays nothing: no state yet, an empty state, or no clips.
  bool get isEmpty => state == null || state!.empty || leaves.isEmpty;

  /// The heaviest of [leaves], or null with none.
  AnimatorBlendLeaf? get heaviest {
    AnimatorBlendLeaf? best;
    for (final l in leaves) {
      if (best == null || l.weight > best.weight) best = l;
    }
    return best;
  }
}

/// What an animator's graph does after a step: every layer, the events its
/// states sent, the step's length.
class AnimatorOutput {
  AnimatorOutput._(this.layers, this.rootMotion);

  /// The graph's root motion: whether, and how, its 3-D clips move the
  /// character (for an animator told to apply it); null when they don't.
  final AnimatorRootMotion? rootMotion;

  /// Every layer, the base one first.
  final List<AnimatorLayerOutput> layers;

  /// The events sent this step, in the order they were.
  final List<AnimatorFiredEvent> events = [];

  /// The actions that stopped playing this step.
  final List<AnimatorActionEnd> actionEnds = [];

  /// The step's length in seconds.
  double deltaTime = 0;

  /// For a target that shows one layer at a time (a sprite): the layer it
  /// showed last. Its own memory, kept here because targets keep none.
  int shownLayer = -1;

  /// The base layer.
  AnimatorLayerOutput get base => layers.first;

  /// The layer called [name], or null.
  AnimatorLayerOutput? layerNamed(String name) {
    for (final l in layers) {
      if (l.name == name) return l;
    }
    return null;
  }

  /// Whether any layer's state has [tag].
  bool hasTag(String tag) {
    for (final l in layers) {
      if (l.state?.tags.contains(tag) ?? false) return true;
    }
    return false;
  }

  /// Whether any layer's state has the window [name] open.
  bool isWindowOpen(String name) {
    for (final l in layers) {
      if (l.openWindows.contains(name)) return true;
    }
    return false;
  }
}

/// A layer's state frozen at a moment: for a debugger or a rewind.
class AnimatorLayerSnapshot {
  /// Its index, path, progress, weight and crossfade.
  const AnimatorLayerSnapshot({
    required this.index,
    required this.path,
    required this.progress,
    required this.weight,
    required this.transitionFrom,
    required this.transitionProgress,
    required this.leaves,
  });

  /// The layer's index.
  final int index;

  /// The state's path.
  final String path;

  /// How far through the state, in passes.
  final double progress;

  /// How much of the layer shows.
  final double weight;

  /// The state a crossfade comes from; empty when none.
  final String transitionFrom;

  /// How far a crossfade is, 0–1; null when none.
  final double? transitionProgress;

  /// The clips played and their shares.
  final List<AnimatorBlendLeaf> leaves;
}

/// Where a state is in a layer: the machines on the way from the layer's
/// own, and its name in the last of them.
final class _Loc {
  _Loc(this.machines, this.name);

  final List<String> machines;
  final String name;

  String get path => machines.isEmpty
      ? name
      : '${machines.join(AnimatorMachine.separator)}'
            '${AnimatorMachine.separator}$name';

  bool sameAs(_Loc? other) {
    if (other == null || other.name != name) return false;
    if (other.machines.length != machines.length) return false;
    for (var i = 0; i < machines.length; i++) {
      if (other.machines[i] != machines[i]) return false;
    }
    return true;
  }
}

/// A transition found that can be taken: the ones passed through (more
/// than one through conduits and exits) and where it ends.
final class _Taken {
  _Taken(this.chain, this.to, this.entries);

  final List<AnimatorTransition> chain;
  final _Loc to;
  final List<AnimatorEntryTransition> entries;
}

final class _Crossfade {
  _Crossfade(this.transition, this.duration, this.from, this.fromState);

  final AnimatorTransition transition;
  final double duration;
  final _Loc from;
  final AnimatorState fromState;
  double elapsed = 0;
  double fromProgress = 0;
  double fromPrevious = 0;
  bool fromDone = false;
}

/// An action playing on a slot layer.
final class _Playing {
  _Playing(this.action, this.state, this.section, this.fadeIn, this.fadeOut);

  final AnimatorAction action;
  final AnimatorState state;
  AnimatorActionSection? section;
  final double fadeIn;
  final double fadeOut;

  /// The section game code said goes next, over [section]'s own.
  String? next;

  /// Where [section] ends, through the clip.
  double get end => section?.to ?? 1;

  /// Whether nothing plays after [section]: the action ends with it.
  bool get last =>
      !(section?.loop ?? false) && (next ?? section?.next ?? '').isEmpty;
}

final class _Layer {
  _Layer(this.layer, this.out);

  final AnimatorLayer layer;
  final AnimatorLayerOutput out;
  _Loc? current;
  AnimatorState? state;
  _Loc? jump;
  double previous = 0;
  double lastSpeed = double.nan;
  _Crossfade? fade;
  // A single clip's leaf, made once per state.
  AnimatorBlendLeaf? single;
  // A slot layer's action, and the one asked for at the next step.
  _Playing? action;
  _Playing? pending;
  double? stopFade;
  bool jumpSection = false;
  // The mask of the action this slot last started, while it has one of
  // its own: kept through its fade out, so its bones don't jump.
  AnimatorMask? actionMask;
}

/// One animator's graph, run without a world: each [step] reads the
/// parameters, moves every layer's clock on, sends what states send, and
/// takes the transitions that fire. What it decides is in [output]; an
/// `AnimatorSystem` hands that to the entity's sprite or skeleton, and an
/// editor's preview to a picture.
///
/// It keeps each state's progress itself, from the clips' lengths
/// ([AnimatorClips]), so a layer that isn't shown — a sprite shows one —
/// still keeps its time, and an editor stepping it at the game's fixed
/// step sees the same states enter on the same steps as the game does.
class AnimatorRuntime {
  /// A runtime for [graph], starting in its entries; [random] rolls the
  /// random drivers.
  AnimatorRuntime(this.graph, {math.Random? random})
    : _random = random ?? math.Random() {
    final all = graph.allLayers;
    output = AnimatorOutput._([
      for (var i = 0; i < all.length; i++)
        AnimatorLayerOutput._(i, all[i].name),
    ], graph.rootMotion);
    _layers = [
      for (var i = 0; i < all.length; i++) _Layer(all[i], output.layers[i]),
    ];
  }

  /// The graph it runs.
  final AnimatorGraph graph;

  final math.Random _random;
  late final List<_Layer> _layers;

  /// What the last [step] decided.
  late final AnimatorOutput output;

  /// How many states a step may pass through on one way (conduits, exits,
  /// sub-machines' entries) before it gives the way up.
  static const int maxHops = 16;

  /// How many passes of a looping clip a step sends events for; a longer
  /// step sends these and skips the rest.
  static const int maxPassesPerStep = 8;

  /// Forgets every layer's state: the next step starts each from its
  /// entry.
  void restart() {
    for (final l in _layers) {
      l
        ..current = null
        ..state = null
        ..fade = null
        ..jump = null
        ..action = null
        ..pending = null
        ..stopFade = null
        ..lastSpeed = double.nan;
      l.out
        ..path = ''
        ..state = null
        ..previousPath = ''
        ..leaves.clear()
        ..openWindows.clear()
        ..transitionProgress = null
        ..transitionFrom = ''
        ..action = null
        ..section = null;
    }
    output.shownLayer = -1;
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  /// The index of the slot layer called [slot] — the graph's first slot
  /// when [slot] is null or empty — or null when there is none.
  int? slotIndex([String? slot]) {
    for (var i = 1; i < _layers.length; i++) {
      final layer = _layers[i].layer;
      if (!layer.slot) continue;
      if (slot == null || slot.isEmpty || layer.name == slot) return i;
    }
    return null;
  }

  /// Plays [action] on the slot layer called [slot] (the action's own, else
  /// the graph's first slot) from the next step: it fades in over [fadeIn]
  /// (the action's when null), plays [section] — its first section, or the
  /// whole clip, when null — and those after it, and fades out over
  /// [fadeOut] before its end. One already playing there is cut short.
  /// False, and nothing happens, when there is no such slot.
  bool playAction(
    AnimatorAction action, {
    String? slot,
    double? fadeIn,
    double? fadeOut,
    double? speed,
    String? section,
  }) {
    final i = slotIndex(slot ?? action.slot);
    if (i == null) return false;
    final state = speed == null
        ? action.state
        : action.state.copyWith(speed: action.speed * speed);
    final start = section == null
        ? action.sections.firstOrNull
        : action.sectionNamed(section);
    _layers[i]
      ..pending = _Playing(
        action,
        state,
        start,
        math.max(0, fadeIn ?? action.fadeIn),
        math.max(0, fadeOut ?? action.fadeOut),
      )
      ..stopFade = null;
    return true;
  }

  /// Fades out the action on [slot] (the first slot when null) over
  /// [fadeOut] seconds — its own when null — at the next step. False when
  /// none plays there.
  bool stopAction({String? slot, double? fadeOut}) {
    final i = slotIndex(slot);
    if (i == null) return false;
    final l = _layers[i];
    if (l.pending != null) {
      l.pending = null;
      if (l.action == null) return true;
    }
    final a = l.action;
    if (a == null) return false;
    l.stopFade = math.max(0, fadeOut ?? a.fadeOut);
    return true;
  }

  /// Has the action on [slot] go on to [section] as the section it plays
  /// ends, rather than the one after it — a combo's next swing, pressed in
  /// time. False when none plays there, or it has no such section.
  bool setNextSection(String section, {String? slot}) {
    final a = _actionAt(slot);
    if (a == null || a.action.sectionNamed(section) == null) return false;
    a.next = section;
    return true;
  }

  /// Jumps the action on [slot] to [section], at the next step. False when
  /// none plays there, or it has no such section.
  bool jumpToSection(String section, {String? slot}) {
    final a = _actionAt(slot);
    final to = a?.action.sectionNamed(section);
    if (a == null || to == null) return false;
    a
      ..section = to
      ..next = null;
    _layers[slotIndex(slot)!].jumpSection = true;
    return true;
  }

  /// The action playing — or asked for — on [slot] (the first slot when
  /// null); null when none.
  AnimatorAction? actionOn([String? slot]) => _actionAt(slot)?.action;

  _Playing? _actionAt(String? slot) {
    final i = slotIndex(slot);
    if (i == null) return null;
    return _layers[i].pending ?? _layers[i].action;
  }

  /// Puts layer [layer] in the state at [path] at the next step, with no
  /// crossfade and no transition's say — game code setting the state
  /// itself. False, and nothing happens, when [path] leads to no state.
  bool jumpTo(String path, {int layer = 0}) {
    if (layer < 0 || layer >= _layers.length) return false;
    final l = _layers[layer];
    final loc = _resolve(l, const [], path, const {}, 0, null);
    if (loc == null) return false;
    l.jump = loc;
    return true;
  }

  /// Every layer as it is now.
  List<AnimatorLayerSnapshot> snapshot() => [
    for (final l in output.layers)
      AnimatorLayerSnapshot(
        index: l.index,
        path: l.path,
        progress: l.progress,
        weight: l.weight,
        transitionFrom: l.transitionFrom,
        transitionProgress: l.transitionProgress,
        leaves: List.unmodifiable(l.leaves),
      ),
  ];

  /// Moves every layer on by [deltaTime] seconds with [parameters] (which
  /// it may change: drivers write them, and taken transitions switch their
  /// triggers off), and returns [output].
  ///
  /// [clips] says how long each clip is. [measure], when it gives a value
  /// for a layer, stands in for the runtime's own count of the layer's
  /// progress — a state's timeline. [layerWeights] overrides layers'
  /// weights by name.
  AnimatorOutput step(
    Map<String, Object> parameters,
    double deltaTime, {
    AnimatorClips clips = const AnimatorClipLengths({}),
    AnimatorMeasure? Function(AnimatorLayerOutput layer)? measure,
    Map<String, double> layerWeights = const {},
  }) {
    output
      ..events.clear()
      ..actionEnds.clear()
      ..deltaTime = deltaTime;
    final consumed = <String>{};
    for (final l in _layers) {
      _stepLayer(
        l,
        parameters,
        deltaTime,
        clips,
        measure,
        layerWeights,
        consumed,
      );
    }
    for (final name in consumed) {
      if (graph.parameterNamed(name)?.type == AnimatorParameterType.trigger) {
        parameters[name] = false;
      }
    }
    return output;
  }

  void _stepLayer(
    _Layer l,
    Map<String, Object> params,
    double dt,
    AnimatorClips clips,
    AnimatorMeasure? Function(AnimatorLayerOutput layer)? measure,
    Map<String, double> layerWeights,
    Set<String> consumed,
  ) {
    final out = l.out
      ..entered = false
      ..interrupted = false
      ..startTimeline = null
      ..stopTimeline = false
      ..speedChanged = false
      ..blending = l.layer.blending
      ..mask = l.layer.mask;
    final override = layerWeights[l.layer.name];
    final weight =
        override ??
        (l.layer.weightParam.isEmpty
            ? l.layer.weight
            : AnimatorParameter.asNumber(params[l.layer.weightParam]));
    out.weight = out.index == 0 ? 1 : weight.clamp(0.0, 1.0);
    if (l.layer.slot) {
      _stepSlot(l, params, dt, clips);
      out.mask = l.actionMask ?? l.layer.mask;
      return;
    }

    final jump = l.jump;
    if (l.current == null || jump != null) {
      l.jump = null;
      final to = jump ?? _enterMachine(l, const [], params, 0, consumed);
      if (to == null) {
        out
          ..state = null
          ..path = ''
          ..leaves.clear();
        return;
      }
      _enter(l, to, const [], params, clips, consumed);
      return;
    }

    // The clock.
    _play(l, params, clips);
    l.previous = out.progress;
    final measured = measure?.call(out);
    if (measured != null) {
      out
        ..progress = measured.progress
        ..done = measured.done;
    } else {
      _advance(l, clips, dt);
    }
    out.time += dt;
    final fade = l.fade;
    if (fade != null) {
      fade.elapsed += dt;
      _advanceFrom(fade, params, clips, dt);
      if (fade.elapsed >= fade.duration) {
        l.fade = null;
        out
          ..transitionProgress = null
          ..transitionFrom = '';
      } else {
        out.transitionProgress = fade.elapsed / fade.duration;
      }
    }
    _send(l, l.previous, out.progress, out.state!);
    _windows(out);

    final taken = _choose(l, params);
    if (taken == null) return;
    for (final t in taken.chain) {
      for (final c in t.conditions) {
        consumed.add(c.parameter);
      }
    }
    for (final e in taken.entries) {
      for (final c in e.conditions) {
        consumed.add(c.parameter);
      }
    }
    _enter(l, taken.to, taken.chain, params, clips, consumed);
  }

  static const AnimatorState _none = AnimatorState(name: '', empty: true);

  /// A slot layer's step: an action asked for starts, the one playing
  /// moves on — through its sections — and fades out before its end.
  void _stepSlot(
    _Layer l,
    Map<String, Object> params,
    double dt,
    AnimatorClips clips,
  ) {
    final out = l.out;
    final pending = l.pending;
    if (pending != null) {
      l.pending = null;
      final was = l.action;
      if (was != null) {
        output.actionEnds.add(
          AnimatorActionEnd(out.index, was.action.title, interrupted: true),
        );
      }
      l.action = pending;
      final mask = pending.action.mask;
      l.actionMask = mask.isEmpty && !mask.meshSpace ? null : mask;
      _startAction(
        l,
        pending,
        params,
        clips,
        fadeSeconds: pending.fadeIn,
        cutShort: was != null,
      );
      return;
    }
    final a = l.action;
    if (a == null) return;
    final stop = l.stopFade;
    if (stop != null) {
      l.stopFade = null;
      _blendOut(l, a, stop, interrupted: true);
      return;
    }
    if (l.jumpSection) {
      l.jumpSection = false;
      _startAction(l, a, params, clips, fadeSeconds: 0);
      return;
    }

    _play(l, params, clips);
    l.previous = out.progress;
    final cycle = out.cycle = _cycle(out, clips);
    if (cycle == null) return; // its length not known yet: hold
    final speed = out.speed.abs();
    var p = cycle <= 0 ? a.end : out.progress + dt * speed / cycle;
    out.time += dt;
    final end = a.end;
    if (p >= end) {
      out.progress = end;
      _send(l, l.previous, end, a.state);
      final nextName = a.next ?? a.section?.next ?? '';
      final next = nextName.isEmpty ? null : a.action.sectionNamed(nextName);
      if (next != null || (a.section?.loop ?? false)) {
        if (next != null) a.section = next;
        a.next = null;
        _startAction(l, a, params, clips, fadeSeconds: 0);
        return;
      }
      _blendOut(l, a, 0);
      return;
    }
    out.progress = p;
    _send(l, l.previous, p, a.state);
    _windows(out);
    // Fading out as it ends: begun while what is left is the fade.
    if (a.last && a.fadeOut > 0 && speed > 0) {
      final left = (end - p) * cycle / speed;
      if (left <= a.fadeOut) _blendOut(l, a, left);
    }
  }

  /// Enters [a]'s section (or its clip's start) on [l].
  void _startAction(
    _Layer l,
    _Playing a,
    Map<String, Object> params,
    AnimatorClips clips, {
    required double fadeSeconds,
    bool cutShort = false,
  }) {
    final out = l.out;
    final at = a.section?.from ?? 0;
    final section = a.section;
    l
      ..state = a.state
      ..single = null
      ..lastSpeed = double.nan
      ..fade = null;
    out
      ..previousPath = out.path
      ..path = section == null
          ? a.action.title
          : '${a.action.title}${AnimatorMachine.separator}${section.name}'
      ..state = a.state
      ..entered = true
      ..interrupted = cutShort
      ..fadeSeconds = fadeSeconds
      ..curve = AnimatorCurve.linear
      ..startAt = at
      ..progress = at
      ..done = false
      ..time = 0
      ..transitionProgress = null
      ..transitionFrom = ''
      ..action = a.action.title
      ..section = section?.name;
    _play(l, params, clips);
    out.cycle = _cycle(out, clips);
    l.previous = at;
    _send(l, at - 1e-9, at, a.state);
    _windows(out);
  }

  /// [l]'s action stops driving it: it fades out over [fadeSeconds], to
  /// what the layers below show.
  void _blendOut(
    _Layer l,
    _Playing a,
    double fadeSeconds, {
    bool interrupted = false,
  }) {
    final out = l.out;
    l
      ..action = null
      ..state = null
      ..single = null
      ..jumpSection = false;
    out
      ..previousPath = out.path
      ..path = ''
      ..state = _none
      ..entered = true
      ..interrupted = false
      ..fadeSeconds = fadeSeconds
      ..curve = AnimatorCurve.linear
      ..startAt = 0
      ..progress = 0
      ..done = false
      ..time = 0
      ..transitionProgress = null
      ..transitionFrom = ''
      ..action = null
      ..section = null;
    out.leaves.clear();
    out.openWindows.clear();
    output.actionEnds.add(
      AnimatorActionEnd(out.index, a.action.title, interrupted: interrupted),
    );
  }

  /// Works out what [l]'s state plays now: its clips and their shares,
  /// speed and looping.
  void _play(_Layer l, Map<String, Object> params, AnimatorClips clips) {
    final out = l.out;
    final s = l.state!;
    out.leaves.clear();
    out.isBlend = s.blend != null && !s.empty;
    if (!s.empty) {
      final tree = s.blend;
      if (tree != null) {
        out.leaves.addAll(
          tree.leaves(
            (p) => AnimatorParameter.asNumber(params[p]),
            all: true,
            mirror: s.mirror,
          ),
        );
      } else {
        out.leaves.add(l.single ??= AnimatorBlendLeaf(s.playedClip, 1, 1));
      }
    }
    final speed = s.speedParam.isEmpty
        ? s.speed
        : s.speed * AnimatorParameter.asNumber(params[s.speedParam]);
    if (!l.lastSpeed.isNaN && speed != l.lastSpeed) out.speedChanged = true;
    l.lastSpeed = speed;
    out
      ..speed = speed
      ..loop =
          s.loop ??
          (out.leaves.isEmpty
              ? true
              : out.isBlend
              ? clips.loopsBlend(out.leaves)
              : clips.loops(out.leaves.single.clip));
  }

  /// One pass of what [out] plays, in seconds at speed 1; null while
  /// unknown.
  static double? _cycle(AnimatorLayerOutput out, AnimatorClips clips) {
    if (out.leaves.isEmpty) return null;
    return out.isBlend
        ? clips.cycleOf(out.leaves)
        : clips.lengthOf(out.leaves.single.clip);
  }

  void _advance(_Layer l, AnimatorClips clips, double dt) {
    final out = l.out;
    final cycle = out.cycle = _cycle(out, clips);
    if (cycle == null) return; // not known yet: hold
    var p = out.progress;
    if (cycle <= 0) {
      p = math.max(p, 1);
    } else {
      p += dt * out.speed.abs() / cycle;
    }
    if (!out.loop && p > 1) p = 1;
    out
      ..progress = p
      ..done = !out.loop && p >= 1;
  }

  /// Moves the state a crossfade comes from on, for transitions from it
  /// that may still cut in.
  void _advanceFrom(
    _Crossfade f,
    Map<String, Object> params,
    AnimatorClips clips,
    double dt,
  ) {
    final s = f.fromState;
    if (s.empty) return;
    double? cycle;
    final tree = s.blend;
    if (tree != null) {
      cycle = clips.cycleOf(
        tree.leaves((p) => AnimatorParameter.asNumber(params[p]), all: true),
      );
    } else {
      cycle = clips.lengthOf(s.playedClip);
    }
    if (cycle == null) return;
    final loop = s.loop ?? true;
    f.fromPrevious = f.fromProgress;
    var p = f.fromProgress + (cycle <= 0 ? 1 : dt * s.speed.abs() / cycle);
    if (!loop && p > 1) p = 1;
    f
      ..fromProgress = p
      ..fromDone = !loop && p >= 1;
  }

  /// Enters [to] by [chain] (empty for an entry or a jump).
  void _enter(
    _Layer l,
    _Loc to,
    List<AnimatorTransition> chain,
    Map<String, Object> params,
    AnimatorClips clips,
    Set<String> consumed,
  ) {
    final out = l.out;
    final machine = _machineAt(l, to.machines);
    final state = machine!.stateNamed(to.name)!;
    final leaving = l.state;
    final leavingLoc = l.current;
    final wasFading = l.fade != null;
    if (leaving != null) _drive(leaving, AnimatorDriverWhen.exit, params);

    // What the crossfade is: the transition out of the last conduit when
    // it says, else the first.
    final effective = chain.isEmpty
        ? null
        : chain.lastWhere((t) => t.duration > 0, orElse: () => chain.first);
    final offset = chain.isEmpty
        ? 0.0
        : (chain.last.offset != 0 ? chain.last.offset : chain.first.offset);
    var fadeSeconds = 0.0;
    if (effective != null && effective.duration > 0 && leaving != null) {
      fadeSeconds = effective.durationMode == AnimatorDurationMode.normalized
          ? effective.duration * _secondsPerPass(out, clips)
          : effective.duration;
    }
    final startAt = offset > 0
        ? offset
        : state.cycleOffsetParam.isNotEmpty
        ? AnimatorParameter.asNumber(params[state.cycleOffsetParam])
        : state.cycleOffset;
    final start = startAt.isFinite ? startAt - startAt.floorToDouble() : 0.0;

    l
      ..current = to
      ..state = state
      ..single = null
      ..lastSpeed = double.nan
      ..fade = fadeSeconds > 0 && leavingLoc != null
          ? (_Crossfade(effective!, fadeSeconds, leavingLoc, leaving!)
              ..fromProgress = out.progress
              ..fromPrevious = out.progress
              ..fromDone = out.done)
          : null;
    out
      ..previousPath = out.path
      ..path = to.path
      ..state = state
      ..entered = true
      ..interrupted = wasFading && leaving != null
      ..fadeSeconds = fadeSeconds
      ..curve = effective?.curve ?? AnimatorCurve.linear
      ..startAt = start
      ..progress = start
      ..done = false
      ..time = 0
      ..transitionProgress = l.fade == null ? null : 0
      ..transitionFrom = l.fade == null ? '' : leavingLoc!.path
      ..startTimeline = state.timeline.isNotEmpty ? state.timeline : null
      ..stopTimeline =
          state.timeline.isEmpty && (leaving?.timeline.isNotEmpty ?? false);
    _drive(state, AnimatorDriverWhen.enter, params);
    _play(l, params, clips);
    out.cycle = _cycle(out, clips);
    l.previous = start;
    _send(l, start - 1e-9, start, state);
    _windows(out);
  }

  /// Seconds one pass of what [out] plays now takes: for a crossfade's
  /// length given as a share of the clip being left.
  double _secondsPerPass(AnimatorLayerOutput out, AnimatorClips clips) {
    final cycle = _cycle(out, clips);
    if (cycle == null || cycle <= 0) return 0;
    final speed = out.speed.abs();
    return speed > 0 ? cycle / speed : cycle;
  }

  void _drive(
    AnimatorState s,
    AnimatorDriverWhen when,
    Map<String, Object> params,
  ) {
    for (final d in s.drivers) {
      if (d.when != when) continue;
      final type = graph.parameterNamed(d.parameter)?.type;
      if (type == null) continue;
      params[d.parameter] = d.apply(
        params[d.parameter],
        type,
        read: (p) => params[p],
        random: _random,
      );
    }
  }

  /// Sends the events of [s] its clip passed going from [from] to [to].
  void _send(_Layer l, double from, double to, AnimatorState s) {
    if (s.events.isEmpty || to <= from) return;
    for (final e in s.events) {
      // Each pass k at which k + at lies in (from, to].
      final first = (from - e.at).floor() + 1;
      final last = (to - e.at).floor();
      final passes = math.min(last - first + 1, maxPassesPerStep);
      for (var k = 0; k < passes; k++) {
        if (first + k < 0) continue;
        output.events.add(
          AnimatorFiredEvent(l.out.index, l.out.path, e.name, e.signal),
        );
      }
    }
  }

  static void _windows(AnimatorLayerOutput out) {
    out.openWindows.clear();
    final s = out.state;
    if (s == null || s.windows.isEmpty) return;
    final p = out.progress;
    final pass = out.loop ? p - p.floorToDouble() : math.min(p, 1.0);
    for (final w in s.windows) {
      if (w.isOpenAt(pass)) out.openWindows.add(w.name);
    }
  }

  AnimatorMachine? _machineAt(_Layer l, List<String> machines) {
    AnimatorMachine? m = l.layer.machine;
    for (final name in machines) {
      m = m?.machineNamed(name);
    }
    return m;
  }

  /// The transition [l] takes this step, if one fires.
  _Taken? _choose(_Layer l, Map<String, Object> params) {
    final out = l.out;
    final current = l.current!;
    final fade = l.fade;
    final interruption =
        fade?.transition.interruption ?? AnimatorInterruption.legacy;

    // Who may speak: the state entered (as before interruption was a
    // setting), or, while a crossfade says so, the state it fades from.
    final fromCurrent =
        fade == null ||
        interruption == AnimatorInterruption.legacy ||
        interruption == AnimatorInterruption.next ||
        interruption == AnimatorInterruption.currentThenNext ||
        interruption == AnimatorInterruption.nextThenCurrent;
    final fromSource =
        fade != null &&
        (interruption == AnimatorInterruption.current ||
            interruption == AnimatorInterruption.currentThenNext ||
            interruption == AnimatorInterruption.nextThenCurrent);
    if (fade != null && interruption == AnimatorInterruption.none) return null;

    // Any State and aliases first, from the outermost machine in.
    final global = _globals(
      l,
      current,
      params,
      out.progress,
      l.previous,
      out.done,
      out.loop,
    );
    if (global != null) return global;

    _Taken? own() => _fromState(
      l,
      current,
      params,
      out.progress,
      l.previous,
      out.done,
      out.loop,
    );
    _Taken? source() => _fromState(
      l,
      fade!.from,
      params,
      fade.fromProgress,
      fade.fromPrevious,
      fade.fromDone,
      fade.fromState.loop ?? true,
      before: fade.orderedLimit(this, l),
    );
    if (interruption == AnimatorInterruption.nextThenCurrent || !fromSource) {
      if (fromCurrent) {
        final t = own();
        if (t != null) return t;
      }
      if (fromSource) return source();
      return null;
    }
    // current, currentThenNext: the source first.
    final t = source();
    if (t != null) return t;
    return fromCurrent && interruption != AnimatorInterruption.current
        ? own()
        : null;
  }

  _Taken? _globals(
    _Layer l,
    _Loc current,
    Map<String, Object> params,
    double progress,
    double previous,
    bool done,
    bool loop,
  ) {
    var machine = l.layer.machine;
    final depth = current.machines.length;
    final where = <AnimatorMachine>[machine];
    for (final name in current.machines) {
      machine = machine.machineNamed(name)!;
      where.add(machine);
    }
    for (var i = 0; i <= depth; i++) {
      final m = where[i];
      final machines = current.machines.sublist(0, i);
      for (final t in m.anyTransitions) {
        final r = _try(l, t, machines, params, progress, previous, done, loop);
        if (r != null && (t.canTransitionToSelf || !r.to.sameAs(current))) {
          return r;
        }
      }
    }
    for (var i = 0; i <= depth; i++) {
      final m = where[i];
      if (m.aliases.isEmpty) continue;
      final machines = current.machines.sublist(0, i);
      final relative = [
        ...current.machines.sublist(i),
        current.name,
      ].join(AnimatorMachine.separator);
      for (final a in m.aliasesCovering(relative)) {
        for (final t in m.transitionsFrom(a.name)) {
          final r = _try(
            l,
            t,
            machines,
            params,
            progress,
            previous,
            done,
            loop,
          );
          if (r != null && (t.canTransitionToSelf || !r.to.sameAs(current))) {
            return r;
          }
        }
      }
    }
    return null;
  }

  _Taken? _fromState(
    _Layer l,
    _Loc state,
    Map<String, Object> params,
    double progress,
    double previous,
    bool done,
    bool loop, {
    int? before,
  }) {
    final holder = _machineAt(l, state.machines);
    if (holder == null) return null;
    final list = holder.transitionsFrom(state.name);
    final end = before == null ? list.length : math.min(before, list.length);
    for (var i = 0; i < end; i++) {
      final r = _try(
        l,
        list[i],
        state.machines,
        params,
        progress,
        previous,
        done,
        loop,
      );
      if (r != null) return r;
    }
    return null;
  }

  /// [t], in the machine at [machines], if it fires now: its exit time
  /// reached, its conditions holding, and a way through to a state.
  _Taken? _try(
    _Layer l,
    AnimatorTransition t,
    List<String> machines,
    Map<String, Object> params,
    double progress,
    double previous,
    bool done,
    bool loop,
  ) {
    if (t.hasExitTime) {
      if (t.exitEveryLoop && loop && t.exitTime < 1) {
        // Unity's rule: the moment of each pass, crossed this step.
        final k = (progress - t.exitTime).floor();
        final at = k + t.exitTime;
        if (!(at > previous && at <= progress)) return null;
      } else if (t.exitEveryLoop && loop) {
        if (!(t.exitTime > previous && t.exitTime <= progress)) return null;
      } else if (progress < t.exitTime && !done) {
        return null;
      }
    }
    if (!_holds(t.conditions, params)) return null;
    final chain = <AnimatorTransition>[t];
    final entries = <AnimatorEntryTransition>[];
    final consumed = <String>{};
    final to = t.toExit
        ? _exit(l, machines, params, 0, chain, entries, consumed)
        : _resolve(l, machines, t.to, params, 0, (chain, entries, consumed));
    if (to == null) return null;
    return _Taken(chain, to, entries);
  }

  bool _holds(List<AnimatorCondition> conditions, Map<String, Object> params) {
    for (final c in conditions) {
      final type = graph.parameterNamed(c.parameter)?.type;
      if (type == null || !c.holds(params[c.parameter], type)) return false;
    }
    return true;
  }

  /// Where [ref], in the machine at [machines], leads: a state, a
  /// sub-machine's entry, through a conduit. Null when it leads nowhere.
  /// [trail] collects the transitions and entry transitions passed through.
  _Loc? _resolve(
    _Layer l,
    List<String> machines,
    String ref,
    Map<String, Object> params,
    int hops,
    (List<AnimatorTransition>, List<AnimatorEntryTransition>, Set<String>)?
    trail,
  ) {
    if (hops > maxHops) return null;
    final m = _machineAt(l, machines);
    final p = m?.resolve(ref);
    if (p == null) return null;
    final holder = [
      ...machines,
      for (var i = 1; i < p.machines.length; i++) p.machines[i].name,
    ];
    switch (p.kind) {
      case AnimatorNodeKind.state:
        return _Loc(holder, p.name);
      case AnimatorNodeKind.machine:
        return _enterMachine(
          l,
          [...holder, p.name],
          params,
          hops + 1,
          trail?.$3 ?? <String>{},
          trail: trail,
        );
      case AnimatorNodeKind.conduit:
        for (final t in p.holder.transitionsFrom(p.name)) {
          if (!_holds(t.conditions, params)) continue;
          trail?.$1.add(t);
          final to = t.toExit
              ? _exit(
                  l,
                  holder,
                  params,
                  hops + 1,
                  trail?.$1 ?? [],
                  trail?.$2 ?? [],
                  trail?.$3 ?? <String>{},
                )
              : _resolve(l, holder, t.to, params, hops + 1, trail);
          if (to != null) return to;
          trail?.$1.removeLast();
        }
        return null;
      case AnimatorNodeKind.alias:
        return null;
    }
  }

  /// Where entering the machine at [machines] leads: its first entry
  /// transition that holds, else its entry.
  _Loc? _enterMachine(
    _Layer l,
    List<String> machines,
    Map<String, Object> params,
    int hops,
    Set<String> consumed, {
    (List<AnimatorTransition>, List<AnimatorEntryTransition>, Set<String>)?
    trail,
  }) {
    if (hops > maxHops) return null;
    final m = _machineAt(l, machines);
    if (m == null) return null;
    for (final e in m.entryOrder) {
      if (!_holds(e.conditions, params)) continue;
      trail?.$2.add(e);
      final to = _resolve(l, machines, e.to, params, hops + 1, trail);
      if (to != null) {
        for (final c in e.conditions) {
          consumed.add(c.parameter);
        }
        return to;
      }
      trail?.$2.removeLast();
    }
    final name = m.entryName;
    if (name.isEmpty) return null;
    return _resolve(l, machines, name, params, hops + 1, trail);
  }

  /// Where leaving the machine at [machines] by its exit leads: its
  /// parent's first transition from it that holds, else the parent's entry
  /// — or, for a layer's own machine, its entry again.
  _Loc? _exit(
    _Layer l,
    List<String> machines,
    Map<String, Object> params,
    int hops,
    List<AnimatorTransition> chain,
    List<AnimatorEntryTransition> entries,
    Set<String> consumed,
  ) {
    if (hops > maxHops) return null;
    final trail = (chain, entries, consumed);
    if (machines.isEmpty) {
      return _enterMachine(
        l,
        const [],
        params,
        hops + 1,
        consumed,
        trail: trail,
      );
    }
    final parent = machines.sublist(0, machines.length - 1);
    final name = machines.last;
    final holder = _machineAt(l, parent);
    if (holder == null) return null;
    for (final t in holder.transitionsFrom(name)) {
      if (!_holds(t.conditions, params)) continue;
      chain.add(t);
      final to = t.toExit
          ? _exit(l, parent, params, hops + 1, chain, entries, consumed)
          : _resolve(l, parent, t.to, params, hops + 1, trail);
      if (to != null) return to;
      chain.removeLast();
    }
    return _enterMachine(l, parent, params, hops + 1, consumed, trail: trail);
  }
}

extension on _Crossfade {
  /// With ordered interruption and a crossfade from the state's own
  /// transition, only those tried before it may cut in.
  int? orderedLimit(AnimatorRuntime runtime, _Layer l) {
    if (!transition.orderedInterruption) return null;
    final holder = runtime._machineAt(l, from.machines);
    if (holder == null) return null;
    final at = holder.transitionsFrom(from.name).indexOf(transition);
    return at < 0 ? null : at;
  }
}
