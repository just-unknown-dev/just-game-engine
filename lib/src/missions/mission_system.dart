/// Plays the missions of a world.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, debugPrint;
import 'package:flutter/painting.dart' show Color;
import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show
        MissionEffectData,
        MissionFile,
        MissionMarkerData,
        MissionObjectiveData;

import '../ai/ai_events.dart' show AiSignalEvent;
import '../ecs/ecs.dart';
import '../foundation/dimensions.dart' show SceneMode;
import '../persistence/persistence.dart';
import '../timeline/timeline.dart' show ContextTimeline;
import '../world_map/world_map.dart';
import 'mission.dart';
import 'mission_events.dart';
import 'mission_library.dart';
import 'mission_params.dart';
import 'mission_trigger_component.dart';

/// Plays missions: begins them, follows what the player does, shows the way
/// with markers, and keeps how far they are in a saved game.
///
/// A default system; `world.missions`:
///
/// ```dart
/// final missions = engine.world.missions!;
/// await missions.start('assets/missions/harbour.mission.json');
/// world.events.on<MissionFailedEvent>((e) => showRetry(e.mission));
/// // …
/// await missions.retry(mission.path);
/// ```
///
/// Each step it asks the objectives whose turn it is whether they are done.
/// Where a mission begins, and where an objective marked as a checkpoint
/// begins, it remembers the game as it is ([SaveGames.mark]); [retry] goes
/// back there.
class MissionSystem extends System implements SavePart {
  /// Plays missions.
  MissionSystem();

  @override
  int get priority => SystemPriorities.missions;

  @override
  List<Type> get requiredComponents => const [
    MissionTriggerComponent,
    TransformComponent,
  ];

  /// The colour of the markers that show the way.
  Color markerColor = const Color(0xFFFFC94A);

  final Map<String, Mission> _missions = {};
  final Map<String, SavedMoment> _moments = {};
  final Set<String> _starting = {};
  final Map<String, Map<String, dynamic>> _toRestore = {};
  final List<String> _heard = [];
  final Set<String> _shown = {};
  final Set<String> _unknown = {};
  final ValueNotifier<int> _changes = ValueNotifier(0);
  StreamSubscription<String>? _signals;
  EventSubscription? _aiSignals;
  String _tracked = '';
  int _lastSecond = -1;
  bool _retrying = false;
  bool _changed = false;
  bool _markDue = false;

  /// Goes up by one whenever something the player sees of a mission becomes
  /// different: an objective, a count, the seconds left.
  ValueListenable<int> get changes => _changes;

  /// Every mission that is on, was done or failed, the first begun first.
  Iterable<Mission> get all => _missions.values;

  /// The missions that are on.
  Iterable<Mission> get active =>
      all.where((m) => m.status == MissionStatus.active);

  /// The mission the player is shown: the one begun last, unless you say
  /// another.
  Mission? get tracked => _missions[_tracked];
  set tracked(Mission? value) {
    _tracked = value?.path ?? '';
    _changed = true;
  }

  /// The mission at [path] as it is played; null before it began.
  Mission? operator [](String path) => _missions[path];

  /// Whether the mission at [path] was done.
  bool isDone(String path) => _missions[path]?.status == MissionStatus.done;

  /// Whether the mission of [file] may begin: those before it are done.
  bool mayStart(MissionFile file) => file.after.every(isDone);

  /// Begins the mission at [path], read first if it has to be. Null when it
  /// cannot be read, may not begin yet, or was ended meanwhile. One that is
  /// on goes on; one that was done or failed begins again.
  Future<Mission?> start(String path) async {
    final now = _missions[path];
    if (now?.status == MissionStatus.active) return now;
    if (!_starting.add(path)) return null;
    try {
      final file = await world.context.missions.load(path);
      if (file == null || world.context.isDisposed) return null;
      if (!_starting.contains(path)) return null;
      return startFile(path, file);
    } finally {
      _starting.remove(path);
    }
  }

  /// Begins the mission of [file], known as [path]. Null when it may not
  /// begin yet.
  Mission? startFile(String path, MissionFile file) {
    if (!mayStart(file)) return null;
    final before = _missions.remove(path);
    if (before != null && before.status == MissionStatus.active) _end(before);
    final mission = Mission(path, file);
    _missions[path] = mission;
    _tracked = path;
    world.events.fire(MissionStartedEvent(mission));
    _effects(file.onStart);
    for (final w in mission.watched) {
      _begin(mission, w);
    }
    _begin(mission, mission.root);
    _markDue = true;
    _changed = true;
    return mission;
  }

  /// Has the objective [id] of the mission at [path] be done, whatever it
  /// asks for: how a `task` ends. False when it is not on.
  bool complete(String path, String id) {
    final mission = _missions[path];
    final step = mission?.step(id);
    if (mission == null ||
        mission.status != MissionStatus.active ||
        step == null ||
        step.status != StepStatus.active) {
      return false;
    }
    _finish(mission, step, StepStatus.done);
    return true;
  }

  /// Has the mission at [path] fail, with [text] for the player to read.
  void fail(String path, [String text = '']) {
    final mission = _missions[path];
    if (mission == null || mission.status != MissionStatus.active) return;
    _fail(mission, MissionFailure.game, text);
  }

  /// Ends the mission at [path] as if it had never begun.
  void abandon(String path) {
    _starting.remove(path);
    _toRestore.remove(path);
    _moments.remove(path);
    final mission = _missions.remove(path);
    if (mission == null) return;
    _end(mission);
    _changed = true;
  }

  /// Goes back to the last checkpoint of the mission at [path], or to where
  /// it began: the level and the game's values as they were then, the
  /// mission with them.
  ///
  /// What has no save ID stays as it is now. In a world that is not the one
  /// `context.saves` saves, only the mission goes back, to its beginning.
  Future<Mission?> retry(String path) async {
    final moment = _moments[path];
    if (moment != null) {
      _retrying = true;
      try {
        await moment.restore();
      } finally {
        _retrying = false;
      }
      if (world.context.isDisposed) return null;
      // Those whose file is there are made again at once.
      _restorePending();
      return _missions[path];
    }
    final file = _missions[path]?.file;
    if (file == null) return start(path);
    abandon(path);
    return startFile(path, file);
  }

  // ── A step ──

  @override
  void onRemovedFromWorld() {
    _signals?.cancel();
    _signals = null;
    _aiSignals?.cancel();
    _aiSignals = null;
  }

  @override
  void update(double deltaTime) {
    if (world.context.saves.isLoading) return;
    _signals ??= world.context.signals.stream.listen(_heard.add);
    // Events are cleared with a level: listen again after each.
    if (_aiSignals == null || !world.events.hasListeners<AiSignalEvent>()) {
      _aiSignals = world.events.on<AiSignalEvent>((e) => _heard.add(e.name));
    }
    _restorePending();
    _triggers();
    if (active.isNotEmpty) {
      final heard = [..._heard];
      _heard.clear();
      for (final mission in [...active]) {
        _step(mission, deltaTime, heard);
      }
      _showTheWay();
      _tickSeconds();
    } else {
      _heard.clear();
      _showTheWay();
    }
    if (_markDue) _mark();
    if (_changed) {
      _changed = false;
      _changes.value++;
    }
  }

  void _step(Mission mission, double dt, List<String> heard) {
    for (final w in mission.watched) {
      if (w.status != StepStatus.active) continue;
      if (_isDone(w, dt, heard)) {
        w.status = StepStatus.done;
        _fail(mission, MissionFailure.condition, w.data.text);
        return;
      }
    }
    _advance(mission, mission.root, dt, heard);
    if (mission.status != MissionStatus.active) return;
    switch (mission.root.status) {
      case StepStatus.done:
        _end(mission);
        mission.status = MissionStatus.done;
        _moments.remove(mission.path);
        _changed = true;
        _effects(mission.file.onDone);
        world.events.fire(MissionDoneEvent(mission));
        world.context.saves.checkpointReached(world);
      case StepStatus.failed:
        // The one that did it: the last that failed.
        final step = mission.steps
            .where((s) => s.status == StepStatus.failed)
            .where((s) => s.data.text.isNotEmpty)
            .lastOrNull;
        _fail(mission, MissionFailure.time, step?.data.text ?? '');
      case _:
    }
  }

  /// Goes on with [step], and with what is in it.
  void _advance(
    Mission mission,
    MissionStep step,
    double dt,
    List<String> heard,
  ) {
    if (step.status != StepStatus.active) return;
    if (step.secondsLeft case final left?) {
      step.secondsLeft = math.max(0, left - dt);
      if (left - dt <= 0) return _finish(mission, step, StepStatus.failed);
    }
    if (!step.data.isGroup) {
      if (_isDone(step, dt, heard)) _finish(mission, step, StepStatus.done);
      return;
    }
    switch (step.data.type) {
      case MissionObjectiveData.sequence:
        for (final s in step.steps) {
          if (s.isOver) continue;
          if (s.status == StepStatus.waiting) _begin(mission, s);
          _advance(mission, s, dt, heard);
          if (!s.isOver) return;
          if (_stops(s)) return _finish(mission, step, StepStatus.failed);
          // What gave this one is not for the next.
          heard = const [];
          dt = 0;
        }
        _finish(mission, step, StepStatus.done);
      case MissionObjectiveData.together:
        for (final s in step.steps) {
          _advance(mission, s, dt, heard);
          if (_stops(s)) return _finish(mission, step, StepStatus.failed);
        }
        final needed = step.steps.where((s) => !s.data.optional);
        if ((needed.isEmpty ? step.steps : needed).every((s) => s.isOver)) {
          _finish(mission, step, StepStatus.done);
        }
      case MissionObjectiveData.either:
        for (final s in step.steps) {
          _advance(mission, s, dt, heard);
          if (s.status == StepStatus.done) {
            return _finish(mission, step, StepStatus.done);
          }
        }
        if (step.steps.every((s) => s.isOver)) {
          _finish(mission, step, StepStatus.failed);
        }
    }
  }

  static bool _stops(MissionStep s) =>
      s.status == StepStatus.failed && !s.data.optional;

  bool _isDone(MissionStep step, double dt, List<String> heard) {
    final goal = step.goal;
    if (goal == null) return false;
    final before = goal.progress, all = goal.needed;
    goal.heard = heard;
    final done = goal.update(dt);
    if (goal.progress != before || goal.needed != all) _changed = true;
    return done;
  }

  void _begin(Mission mission, MissionStep step, {bool again = false}) {
    step.status = StepStatus.active;
    if (!step.data.isGroup) {
      step.goal = world.context.missions.goals.make(world, step.data);
      if (step.goal == null && _unknown.add(step.data.type)) {
        debugPrint(
          'Missions: nothing is registered as "${step.data.type}". Add it to '
          '`context.missions.goals` before the mission begins.',
        );
      }
      if (!again) step.goal?.onStart();
    }
    if (again) return;
    if (step.data.checkpoint) _markDue = true;
    _tell(mission, step);
    for (final s in step.steps) {
      _begin(mission, s);
      // The others of a sequence come as this one is over.
      if (step.data.type == MissionObjectiveData.sequence) break;
    }
  }

  void _finish(Mission mission, MissionStep step, StepStatus how) {
    if (step.isOver) return;
    step.goal?.onEnd();
    for (final s in step.steps) {
      if (s.status == StepStatus.active) {
        _finish(mission, s, StepStatus.passed);
      } else if (s.status == StepStatus.waiting) {
        s.status = StepStatus.passed;
      }
    }
    step.status = how;
    _tell(mission, step);
    if (how == StepStatus.done) _effects(step.data.onDone);
  }

  void _tell(Mission mission, MissionStep step) {
    _changed = true;
    if (step.data.id.isEmpty || mission.watched.contains(step)) return;
    world.events.fire(MissionStepEvent(mission, step));
  }

  void _fail(Mission mission, MissionFailure why, String text) {
    _end(mission);
    mission
      ..status = MissionStatus.failed
      ..failure = why
      ..failedText = text;
    _changed = true;
    _effects(mission.file.onFail);
    world.events.fire(MissionFailedEvent(mission));
  }

  /// Lets go of what [mission] holds.
  void _end(Mission mission) {
    for (final s in [...mission.steps, ...mission.watched]) {
      if (s.status == StepStatus.active) s.goal?.onEnd();
    }
  }

  void _effects(List<MissionEffectData> effects) {
    for (final e in effects) {
      final known = world.context.missions.effects.run(
        world,
        e.type,
        MissionParams(e.params),
      );
      if (!known && _unknown.add('effect ${e.type}')) {
        debugPrint('Missions: no effect is registered as "${e.type}".');
      }
    }
  }

  void _triggers() {
    if (entities.isEmpty) return;
    final flat = world.sceneMode == SceneMode.twoD;
    for (final entity in [...entities]) {
      final t = entity.getComponent<MissionTriggerComponent>()!;
      if (!t.enabled || t.mission.isEmpty || !entity.isActive) continue;
      if (_missions.containsKey(t.mission) || _starting.contains(t.mission)) {
        continue;
      }
      final at = entity.getComponent<TransformComponent>()!.position;
      for (final who in world.allTagged(t.who)) {
        final p = who.getComponent<TransformComponent>()?.position;
        if (p == null || !who.isActive) continue;
        final dx = p.x - at.x, dy = p.y - at.y, dz = flat ? 0.0 : p.z - at.z;
        if (dx * dx + dy * dy + dz * dz > t.radius * t.radius) continue;
        final file = world.context.missions.file(t.mission);
        if (file == null) {
          start(t.mission).ignore();
        } else {
          startFile(t.mission, file);
        }
        break;
      }
    }
  }

  /// Once a second what is left of a time limit has changed.
  void _tickSeconds() {
    var seconds = 0;
    for (final m in active) {
      for (final s in m.current) {
        final left = s.secondsLeft ?? s.goal?.secondsLeft;
        if (left != null) seconds = seconds * 7 + left.ceil() + 1;
      }
    }
    if (seconds != _lastSecond) _changed = true;
    _lastSecond = seconds;
  }

  // ── The way ──

  static const String _prefix = 'mission ';

  void _showTheWay() {
    final markers = world.markers;
    final now = <String>{};
    for (final mission in active) {
      for (final step in mission.steps) {
        if (step.status != StepStatus.active || step.data.isGroup) continue;
        final m = step.data.marker ?? const MissionMarkerData();
        if (m.hidden) continue;
        final places = _placesOf(step, m).toList();
        for (var i = 0; i < places.length; i++) {
          final id = '$_prefix${mission.path} ${step.data.id} $i';
          final at = places[i];
          final there = markers[id];
          now.add(id);
          final color = _colorOf(m.color) ?? markerColor;
          final same =
              there != null &&
              there.color == color &&
              (at is Entity ? there.entity == at : there.at == at);
          if (same) continue;
          markers.add(
            WorldMarker(
              id,
              at: at is Vector3 ? at : null,
              entity: at is Entity ? at : null,
              icon: m.icon.isEmpty ? 'diamond' : m.icon,
              color: color,
              label: step.data.text,
              route: m.route && i == 0,
            ),
          );
        }
      }
    }
    final gone = _shown.difference(now);
    if (gone.isNotEmpty) markers.removeWhere(gone.contains);
    _shown
      ..clear()
      ..addAll(now);
  }

  Iterable<Object> _placesOf(MissionStep step, MissionMarkerData m) {
    if (m.tag.isNotEmpty) return world.allTagged(m.tag);
    if (m.target.isNotEmpty) return [?world.findEntityByName(m.target)];
    return step.goal?.places ?? const [];
  }

  static Color? _colorOf(String text) {
    final hex = text.startsWith('#') ? text.substring(1) : text;
    final value = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    return value == null ? null : Color(0xFF000000 | value);
  }

  // ── Checkpoints and saved games ──

  void _mark() {
    _markDue = false;
    final saves = world.context.saves;
    if (!saves.isOf(world)) return;
    final moment = saves.mark();
    for (final m in active) {
      _moments[m.path] = moment;
    }
    saves.checkpointReached(world);
  }

  @override
  String get saveName => 'missions';

  @override
  Object? saveState() => _missions.isEmpty && _toRestore.isEmpty
      ? null
      : {
          'tracked': _tracked,
          'missions': {..._toRestore, for (final m in all) m.path: _stateOf(m)},
        };

  Map<String, dynamic> _stateOf(Mission m) => {
    'status': m.status.name,
    if (m.failure case final why?) 'failure': why.name,
    if (m.failedText.isNotEmpty) 'text': m.failedText,
    if (m.status == MissionStatus.active)
      'steps': {
        for (final s in [m.root, ...m.steps, ...m.watched])
          if (s.status != StepStatus.waiting)
            s.data.id: {
              'status': s.status.name,
              'left': ?s.secondsLeft,
              'goal': ?s.goal?.save(),
            },
      },
  };

  @override
  void restoreState(Object? state) {
    for (final m in active) {
      _end(m);
    }
    _missions.clear();
    _starting.clear();
    _toRestore.clear();
    _heard.clear();
    _tracked = '';
    _changed = true;
    // A game that was loaded has nothing to do with where this one was.
    if (!_retrying) _moments.clear();
    if (state is! Map) return;
    _tracked = state['tracked'] as String? ?? '';
    for (final MapEntry(:key, :value)
        in (state['missions'] as Map? ?? const {}).entries) {
      _toRestore['$key'] = (value as Map).cast<String, dynamic>();
    }
  }

  /// Makes the missions of a saved game again, once their files are read.
  void _restorePending() {
    if (_toRestore.isEmpty) return;
    final library = world.context.missions;
    for (final MapEntry(key: path, value: state) in [..._toRestore.entries]) {
      final file = library.file(path);
      if (file == null) {
        library.load(path).then((file) {
          // Not there any more: a mission of nothing keeps that it was done.
          if (file == null) library.put(path, const MissionFile());
        }).ignore();
        continue;
      }
      _toRestore.remove(path);
      final mission = Mission(path, file)
        ..status =
            MissionStatus.values.asNameMap()[state['status']] ??
            MissionStatus.active
        ..failure = MissionFailure.values.asNameMap()[state['failure']]
        ..failedText = state['text'] as String? ?? '';
      _missions[path] = mission;
      if (mission.status != MissionStatus.active) continue;
      _restoreSteps(mission, state['steps'] as Map? ?? const {});
      // A retry comes back to here, unless it has somewhere better.
      if (!_moments.containsKey(path)) _markDue = true;
    }
    _changed = true;
  }

  void _restoreSteps(Mission mission, Map states) {
    for (final s in [mission.root, ...mission.steps, ...mission.watched]) {
      final state = states[s.data.id];
      if (state is! Map) continue;
      final status =
          StepStatus.values.asNameMap()[state['status']] ?? StepStatus.waiting;
      if (status == StepStatus.active) {
        _begin(mission, s, again: true);
        s
          ..secondsLeft = (state['left'] as num?)?.toDouble()
          ..goal?.onStart()
          ..goal?.restore(state['goal']);
      } else {
        s.status = status;
      }
    }
    if (mission.root.status != StepStatus.active) _begin(mission, mission.root);
    // The file has changed since: what is new in a group that is on.
    for (final s in mission.steps) {
      final group = s.group;
      if (s.status == StepStatus.waiting &&
          group != null &&
          group.status == StepStatus.active &&
          group.data.type != MissionObjectiveData.sequence) {
        _begin(mission, s);
      }
    }
    for (final w in mission.watched) {
      if (w.status == StepStatus.waiting) _begin(mission, w);
    }
  }
}

/// A world's missions.
extension WorldMissions on World {
  /// Plays this world's missions; null when it has no [MissionSystem].
  MissionSystem? get missions => getSystem<MissionSystem>();
}
