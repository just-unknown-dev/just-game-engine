library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, debugPrint;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import '../ecs/ecs.dart';
import '../timeline/timeline_context.dart';
import '../timeline/timeline_player_component.dart';
import 'animation_targets.dart';
import 'animator_component.dart';
import 'animation_context.dart';
import 'animator_behaviours.dart';
import 'animator_runtime.dart';

/// A state change, for whoever wants to react: sound, particles, a debugger.
class AnimatorStateChange {
  /// [entity]'s animator leaving the state [from] for [to], on its layer
  /// [layer] (0, the base layer, unless said).
  const AnimatorStateChange(this.entity, this.from, this.to, {this.layer = 0});

  /// The entity whose animator changed state.
  final Entity entity;

  /// The state left, by its path; empty when the animator has just started
  /// and is entering its graph's entry state.
  final String from;

  /// The state entered, by its path. May equal [from]: a transition back
  /// into the same state restarts it.
  final String to;

  /// The layer's index: 0 is the base layer.
  final int layer;
}

/// An action that stopped playing on one of an animator's slot layers:
/// played out, or cut short (stopped, or another started over it).
class AnimatorActionEnded {
  /// [action] on [entity]'s slot layer [layer].
  const AnimatorActionEnded(
    this.entity,
    this.layer,
    this.action, {
    this.interrupted = false,
  });

  /// Whose animator.
  final Entity entity;

  /// The slot layer's index.
  final int layer;

  /// The action's title: its name, or its clip.
  final String action;

  /// Whether it was cut short rather than played out.
  final bool interrupted;
}

/// An event a state sent as its clip passed a moment of it: a footstep,
/// the frame a sword lands.
class AnimatorEventSignal {
  /// [name], sent by [entity]'s state at [path] on layer [layer].
  const AnimatorEventSignal(this.entity, this.layer, this.path, this.name);

  /// The entity whose animator sent it.
  final Entity entity;

  /// The layer's index: 0 is the base layer.
  final int layer;

  /// The state's path.
  final String path;

  /// What was sent.
  final String name;
}

class _Running {
  _Running(this.path);

  final String path;
  AnimatorGraph? graph;
  AnimatorRuntime? runtime;
  AnimationTarget? target;
  AnimatorClips? clips;
  AnimatorMeasure? Function(AnimatorLayerOutput layer)? measure;

  /// The base layer's state as last written to the component: a different
  /// one there is game code's.
  String mirrored = '';

  /// The frame this animator last ran in.
  int seenAt = 0;

  /// Whether any of [graph]'s states runs a behaviour; null before it is
  /// known.
  bool? behaves;

  /// Each layer's state whose behaviours were entered, and its path: left
  /// as the layer moves on, or the animator stops.
  final List<({AnimatorState state, String path})?> behaving = [];
}

/// Runs every [AnimatorComponent]: fills its bound parameters, steps its
/// graph ([AnimatorRuntime]) and hands what that decided to the first of the
/// context's [AnimationTarget]s that drives the entity — its sprite
/// (`SpriteAnimationTarget`, tried first) or a 3-D model's skeleton.
///
/// What it chooses is runtime state on those components — a sprite's
/// `playingClip`, `playingSpeed` and `playingFlipX`, a model player's
/// `playingClip`, `playingSpeed` and `playingLoop` — never the fields a
/// scene saves: an editor runs it while a scene is edited, so characters
/// animate there, and saves the scene as it was authored. When an
/// animator goes (taken off, switched off, given another graph), what it
/// drove is handed back to what was authored.
///
/// An animator may name an override set (`.animoverride.json`) where it
/// would name a graph: it then runs the set's graph with the set's clips.
class AnimatorSystem extends System {
  /// A system that reads each graph with [loader] — the world context's
  /// `animatorGraphs` when null — and each override set with
  /// [overrideLoader] (the context's `animatorOverrideSets`), once per
  /// path, shared by every animator that names it. [random] rolls the
  /// graphs' random drivers.
  AnimatorSystem({
    Future<AnimatorGraph> Function(String path)? loader,
    Future<AnimatorOverrideSet> Function(String path)? overrideLoader,
    Future<AnimatorAction> Function(String path)? actionLoader,
    math.Random? random,
  }) : _loader = loader,
       _overrideLoader = overrideLoader,
       _actionLoader = actionLoader,
       _random = random ?? math.Random();

  final Future<AnimatorGraph> Function(String path)? _loader;
  final Future<AnimatorOverrideSet> Function(String path)? _overrideLoader;
  final Future<AnimatorAction> Function(String path)? _actionLoader;

  // Actions read, by path; null while one is being read, and a path that
  // failed is not tried again until a reload.
  final Map<String, AnimatorAction?> _actions = {};
  final Set<String> _failedActions = {};
  final math.Random _random;
  final Map<String, Future<AnimatorGraph>> _graphs = {};
  final Map<Entity, _Running> _running = {};

  // Each graph's override sets that were read: reloading the graph reloads
  // them too.
  final Map<String, Set<String>> _sets = {};

  // Paths whose failure to load has been said.
  final Set<String> _reported = {};

  int _frame = 0;
  final StreamController<AnimatorStateChange> _changes =
      StreamController<AnimatorStateChange>.broadcast(sync: true);
  final StreamController<AnimatorEventSignal> _events =
      StreamController<AnimatorEventSignal>.broadcast(sync: true);
  final StreamController<AnimatorActionEnded> _actionEnds =
      StreamController<AnimatorActionEnded>.broadcast(sync: true);

  static const AnimatorClips _noClips = AnimatorClipLengths({});

  /// Below this horizontal speed the sprite keeps facing the way it was.
  static const double facingDeadZone = 1.0;

  /// Every state an animator enters, its first included, on every layer.
  /// Broadcast and synchronous: a listener runs inside [update], as the
  /// state changes, after the sprite or skeleton has been told.
  Stream<AnimatorStateChange> get stateChanges => _changes.stream;

  /// Every event an animator's states send, as they send them. Those
  /// marked to also go out on the engine's named signals (`context.signals`)
  /// do that too. Broadcast and synchronous.
  Stream<AnimatorEventSignal> get events => _events.stream;

  /// Every action that stops playing on a slot layer
  /// ([AnimatorComponent.playAction]): played out, or cut short.
  /// Broadcast and synchronous.
  Stream<AnimatorActionEnded> get actionEnded => _actionEnds.stream;

  // Before SpriteAnimationSystem, so a clip chosen this frame plays this
  // frame.
  @override
  int get priority => SystemPriorities.animation;

  @override
  List<Type> get requiredComponents => const [AnimatorComponent];

  /// The graph [entity] is running, once loaded: an override set's graph
  /// with the set's clips.
  AnimatorGraph? graphOf(Entity entity) => _running[entity]?.graph;

  /// The runtime stepping [entity]'s graph, once loaded: every layer's
  /// state, for a debugger.
  AnimatorRuntime? runtimeOf(Entity entity) => _running[entity]?.runtime;

  /// Reads [graphPath] again — it changed on disk — with every override set
  /// that runs it. Animators running any of them start over from the
  /// entry. Without a path, every graph and set.
  void reload([String? graphPath]) {
    if (graphPath == null || AnimatorAction.isAction(graphPath)) {
      // An action: played from the next time it is asked for.
      if (graphPath == null) {
        _actions.clear();
        _failedActions.clear();
      } else {
        _actions.remove(graphPath);
        _failedActions.remove(graphPath);
        return;
      }
    }
    final paths = <String>{};
    if (graphPath == null) {
      _graphs.clear();
      _sets.clear();
    } else {
      paths
        ..add(graphPath)
        ..addAll(_sets.remove(graphPath) ?? const {});
      paths.forEach(_graphs.remove);
    }
    _running.removeWhere((entity, r) {
      if (graphPath != null && !paths.contains(r.path)) return false;
      _release(entity, r);
      entity.getComponent<AnimatorComponent>()?.restart();
      return true;
    });
  }

  /// Hands what [entity]'s animator drove back to what was authored: the
  /// animator is gone, switched off, or plays another graph now.
  void _release(Entity entity, _Running running) {
    _leaveBehaviours(entity, running);
    if (!entity.isAlive) return;
    // A state's timeline first: ending, it gives back what it held (a
    // sprite clip) before the sprite goes back to what was authored.
    entity.getComponent<TimelinePlayerComponent>()?.stopTimeline();
    (running.target ?? world.context.animationTargets.targetFor(entity))
        ?.release(entity);
  }

  @override
  void update(double deltaTime) {
    final frame = ++_frame;
    var seen = 0;

    forEach((entity) {
      final animator = entity.getComponent<AnimatorComponent>()!;
      final target = world.context.animationTargets.targetFor(entity);
      if (target == null) return;
      final path = animator.graphPath.trim();
      var running = _running[entity];
      if (running == null || running.path != path) {
        // Another graph: what the old one chose goes with it.
        if (running != null) _release(entity, running);
        running = _running[entity] = _Running(path);
        animator.restart();
        if (path.isNotEmpty) _load(entity, running);
      }
      running.seenAt = frame;
      seen++;
      final graph = running.graph;
      if (graph == null || !animator.enabled || animator.isHeld) return;

      if (!identical(running.target, target)) {
        // A sprite or a model came or went: the new target starts over.
        _leaveBehaviours(entity, running);
        running.target?.release(entity);
        running
          ..target = target
          ..clips = target.clipsFor(entity, world)
          ..measure = null;
        running.runtime?.restart();
        running.mirrored = '';
        animator.restart();
      }

      if (animator.faceVelocity) {
        final vx = entity.getComponent<VelocityComponent>()?.velocity.x ?? 0;
        if (vx.abs() > facingDeadZone) target.face(entity, vx < 0);
      }

      for (final p in graph.parameters) {
        animator.parameters.putIfAbsent(p.name, () => p.initialValue);
        final read = p.binding == null
            ? null
            : world.context.animatorBindings.of(p.binding!);
        final value = read?.call(entity);
        if (value != null) animator.parameters[p.name] = value;
      }

      final runtime = running.runtime ??= AnimatorRuntime(
        graph,
        random: _random,
      );
      // Game code set the state itself (or restarted the animator).
      if (animator.currentState != running.mirrored) {
        if (animator.currentState.isEmpty ||
            !runtime.jumpTo(animator.currentState)) {
          runtime.restart();
        }
      }
      if (animator.actionRequests.isNotEmpty) {
        _takeRequests(entity, animator, runtime);
      }
      final out = runtime.step(
        animator.parameters,
        deltaTime,
        clips: running.clips ?? _noClips,
        measure: running.measure ??= _measureFor(entity, animator, running),
        layerWeights: animator.layerWeights,
      );
      final base = out.base;
      animator
        ..output = out
        ..currentState = base.path
        ..stateTime = base.time;
      if (base.entered) animator.previousState = base.previousPath;
      running.mirrored = base.path;

      // The timeline before the clip: the one the state being left played
      // ends here — replaced, or stopped when this state has none — and
      // gives back the clip it held, before this state sets its own.
      final player = entity.getComponent<TimelinePlayerComponent>();
      if (player != null) {
        for (final l in out.layers) {
          final start = l.startTimeline;
          if (start != null) {
            player.playTimeline(start);
          } else if (l.stopTimeline) {
            player.stopTimeline();
          }
        }
      }
      target.apply(entity, animator, out);
      if (running.behaves ??= _behaves(graph)) {
        _runBehaviours(entity, animator, running, out, deltaTime);
      }
      for (final l in out.layers) {
        if (!l.entered) continue;
        _changes.add(
          AnimatorStateChange(entity, l.previousPath, l.path, layer: l.index),
        );
      }
      for (final e in out.events) {
        _events.add(AnimatorEventSignal(entity, e.layer, e.path, e.name));
        if (e.signal) world.context.signals.emit(e.name);
      }
      for (final e in out.actionEnds) {
        _actionEnds.add(
          AnimatorActionEnded(
            entity,
            e.layer,
            e.action,
            interrupted: e.interrupted,
          ),
        );
      }
    });

    // An animator not run this frame — its entity destroyed, switched off
    // or without the components — is forgotten, and starts again from its
    // entry when it next runs.
    if (_running.length > seen) {
      _running.removeWhere((entity, running) {
        if (running.seenAt == frame) return false;
        _release(entity, running);
        return true;
      });
    }
  }

  /// What stands in for the runtime's own count of a layer's progress: a
  /// state's timeline, and — for a target that counts its own — the
  /// target's.
  AnimatorMeasure? Function(AnimatorLayerOutput layer) _measureFor(
    Entity entity,
    AnimatorComponent animator,
    _Running running,
  ) => (layer) {
    final state = layer.state;
    if (state == null) return null;
    if (state.timeline.isNotEmpty) {
      final player = entity.getComponent<TimelinePlayerComponent>();
      if (player != null) {
        return (progress: player.playback?.laps ?? 0, done: player.isFinished);
      }
    }
    final target = running.target;
    if (running.clips == null && layer.index == 0 && target != null) {
      return (
        progress: target.progress(entity, animator, state),
        done: target.isComplete(entity, state),
      );
    }
    return null;
  };

  /// Carries out what game code asked of [animator]'s slot layers, in
  /// order — up to an action still being read, which waits, and what was
  /// asked after it with it.
  void _takeRequests(
    Entity entity,
    AnimatorComponent animator,
    AnimatorRuntime runtime,
  ) {
    final requests = animator.actionRequests;
    var done = 0;
    taking:
    for (final r in requests) {
      switch (r.kind) {
        case AnimatorActionRequestKind.play:
          final AnimatorAction action;
          if (AnimatorAction.isAction(r.target)) {
            final read = _actionAt(r.target);
            if (read == null) {
              if (_failedActions.contains(r.target)) {
                done++;
                continue;
              }
              break taking; // still being read: this and the rest wait
            }
            action = read;
          } else {
            action = AnimatorAction(clip: r.target);
          }
          if (!runtime.playAction(
                action,
                slot: r.slot,
                fadeIn: r.fadeIn,
                fadeOut: r.fadeOut,
                speed: r.speed,
                section: r.section,
              ) &&
              _reported.add('slot:${r.slot}:${animator.graphPath}')) {
            debugPrint(
              'AnimatorSystem: ${animator.graphPath} has no slot layer'
              '${r.slot == null ? '' : ' called "${r.slot}"'} to play '
              '"${r.target}" on.',
            );
          }
        case AnimatorActionRequestKind.stop:
          runtime.stopAction(slot: r.slot, fadeOut: r.fadeOut);
        case AnimatorActionRequestKind.nextSection:
          runtime.setNextSection(r.target, slot: r.slot);
        case AnimatorActionRequestKind.jumpToSection:
          runtime.jumpToSection(r.target, slot: r.slot);
      }
      done++;
    }
    requests.removeRange(0, done);
  }

  /// The action at [path] once read; null while it is read — the first
  /// call starts that — or when it could not be.
  AnimatorAction? _actionAt(String path) {
    if (_actions.containsKey(path)) return _actions[path];
    _actions[path] = null;
    (_actionLoader ?? world.context.animatorActions)(path).then(
      (action) {
        if (_actions.containsKey(path)) _actions[path] = action;
      },
      onError: (Object error) {
        _actions.remove(path);
        _failedActions.add(path);
        if (_reported.add(path)) {
          debugPrint(
            'AnimatorSystem: the action "$path" could not be loaded. $error',
          );
        }
      },
    );
    return null;
  }

  static bool _behaves(AnimatorGraph graph) => graph.allLayers.any(
    (l) => l.machine.allStates.any((s) => s.state.behaviours.isNotEmpty),
  );

  /// Each layer's behaviours: left and entered as the layer changes state,
  /// else run another frame.
  void _runBehaviours(
    Entity entity,
    AnimatorComponent animator,
    _Running running,
    AnimatorOutput out,
    double deltaTime,
  ) {
    final behaving = running.behaving;
    for (final l in out.layers) {
      while (behaving.length <= l.index) {
        behaving.add(null);
      }
      final state = l.state;
      if (l.entered) {
        final was = behaving[l.index];
        if (was != null) {
          _call(entity, animator, was.state, was.path, l.index, l, 0, _exit);
        }
        behaving[l.index] = state == null || state.behaviours.isEmpty
            ? null
            : (state: state, path: l.path);
        if (state != null) {
          _call(entity, animator, state, l.path, l.index, l, 0, _enter);
        }
      } else if (state != null && behaving[l.index] != null) {
        _call(entity, animator, state, l.path, l.index, l, deltaTime, _tick);
      }
    }
  }

  /// Leaves every state whose behaviours [running] entered: its animator
  /// stops, or starts over.
  void _leaveBehaviours(Entity entity, _Running running) {
    final animator = entity.getComponent<AnimatorComponent>();
    for (var i = 0; i < running.behaving.length; i++) {
      final was = running.behaving[i];
      running.behaving[i] = null;
      if (was == null || animator == null) continue;
      _call(entity, animator, was.state, was.path, i, null, 0, _exit);
    }
  }

  static void _enter(AnimatorBehaviour b, AnimatorBehaviourCall c) =>
      b.onEnter(c);
  static void _tick(AnimatorBehaviour b, AnimatorBehaviourCall c) =>
      b.onUpdate(c);
  static void _exit(AnimatorBehaviour b, AnimatorBehaviourCall c) =>
      b.onExit(c);

  /// Calls [run] on each behaviour [state] names that is registered. One
  /// that throws is reported, and the others still run.
  void _call(
    Entity entity,
    AnimatorComponent animator,
    AnimatorState state,
    String path,
    int layer,
    AnimatorLayerOutput? output,
    double deltaTime,
    void Function(AnimatorBehaviour b, AnimatorBehaviourCall c) run,
  ) {
    for (final use in state.behaviours) {
      final behaviour = world.context.animatorBehaviours.of(use.id);
      if (behaviour == null) continue;
      try {
        run(
          behaviour,
          AnimatorBehaviourCall(
            entity: entity,
            animator: animator,
            behaviour: behaviour,
            use: use,
            state: state,
            path: path,
            layer: layer,
            output: output,
            deltaTime: deltaTime,
          ),
        );
      } catch (error, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'just_game_engine',
            context: ErrorDescription(
              'while the animator behaviour "${use.id}" ran in state '
              '"$path"',
            ),
          ),
        );
      }
    }
  }

  Future<void> _load(Entity entity, _Running running) async {
    try {
      final graph = await (_graphs[running.path] ??= _read(running.path));
      if (_running[entity] != running) return;
      // What the graph needs on this entity first: clips from other files,
      // masks, a rig.
      final ready = world.context.animationTargets
          .targetFor(entity)
          ?.prepare(entity, graph, world);
      if (ready != null) {
        try {
          await ready;
        } catch (error) {
          debugPrint(
            'AnimatorSystem: what "${running.path}" needs on '
            '"${entity.name}" could not all be loaded. $error',
          );
        }
      }
      if (_running[entity] == running) running.graph = graph;
    } catch (error) {
      // Not tried again for this animator; said once per file.
      _graphs.remove(running.path);
      if (_reported.add(running.path)) {
        debugPrint(
          'AnimatorSystem: "${running.path}" could not be loaded; animators '
          'using it stay still. $error',
        );
      }
    }
  }

  /// The graph [path] names: the graph itself, or an override set's graph
  /// with the set's clips.
  Future<AnimatorGraph> _read(String path) async {
    final graphs = _loader ?? world.context.animatorGraphs;
    if (!AnimatorOverrideSet.isOverrideSet(path)) return graphs(path);
    final set = await (_overrideLoader ?? world.context.animatorOverrideSets)(
      path,
    );
    _sets.putIfAbsent(set.graphPath, () => {}).add(path);
    final base = _graphs[set.graphPath] ??= graphs(set.graphPath);
    try {
      return set.applyTo(await base);
    } catch (_) {
      _graphs.remove(set.graphPath);
      rethrow;
    }
  }

  @override
  void dispose() {
    // Taken out of the world: what it drove goes back to what was authored.
    for (final MapEntry(key: entity, value: running) in _running.entries) {
      _release(entity, running);
    }
    _running.clear();
    _changes.close();
    _events.close();
    _actionEnds.close();
    super.dispose();
  }
}
