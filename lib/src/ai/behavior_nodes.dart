/// The nodes every behaviour tree can use.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_dart/just_dart.dart' show Vector3;

import '../animation/animation.dart' show AnimatorComponent;
import '../ecs/ecs.dart';
import 'ai_events.dart';
import 'ai_mover.dart';
import 'behavior_node.dart';
import 'utility.dart';

// ── Composites ─────────────────────────────────────────────────────────────

/// Runs its children one after another while they succeed: "go there, then
/// wait, then come back". Fails as soon as one does.
class BtSequence extends BtComposite {
  int _at = 0;

  @override
  void onStart(BtRun run) => _at = 0;

  @override
  BtStatus tick(BtRun run) {
    while (_at < children.length) {
      final status = children[_at].run(run);
      if (status != BtStatus.success) return status;
      _at++;
    }
    return BtStatus.success;
  }
}

/// Runs the first of its children that works: "fight, or else look, or else
/// patrol". A child before the one that runs takes over when one of its
/// decorators says so ([BtDecorator.takesOver]).
class BtSelector extends BtComposite {
  int _at = 0;

  @override
  void onStart(BtRun run) => _at = 0;

  @override
  BtStatus tick(BtRun run) {
    for (var i = 0; i < _at && _at < children.length; i++) {
      final c = children[i];
      if (!c.decorators.any((d) => d.takesOver) || !c.mayStart(run)) continue;
      children[_at].abort(run);
      _at = i;
      break;
    }
    while (_at < children.length) {
      final status = children[_at].run(run);
      if (status != BtStatus.failure) return status;
      _at++;
    }
    return BtStatus.failure;
  }
}

/// Runs all its children at once. Done when the first is ([untilFirst], with
/// that one's result; the rest are cut short), or when all are: a success
/// unless one failed.
class BtParallel extends BtComposite {
  /// Runs all of them; see [untilFirst].
  BtParallel({this.untilFirst = false});

  /// Whether the first child to end ends it.
  final bool untilFirst;

  List<BtStatus> _done = const [];

  @override
  void onStart(BtRun run) =>
      _done = List.filled(children.length, BtStatus.running);

  @override
  BtStatus tick(BtRun run) {
    var running = false, failed = false;
    for (var i = 0; i < children.length; i++) {
      if (_done[i] == BtStatus.running) {
        _done[i] = children[i].run(run);
        if (untilFirst && _done[i] != BtStatus.running) return _done[i];
      }
      if (_done[i] == BtStatus.running) running = true;
      if (_done[i] == BtStatus.failure) failed = true;
    }
    if (running) return BtStatus.running;
    return failed ? BtStatus.failure : BtStatus.success;
  }
}

/// Runs one of its children by chance, each as likely as its weight
/// (`weights`, 1 for those beyond the list), and another when that fails.
class BtRandom extends BtComposite {
  /// Picks by [weights].
  BtRandom({this.weights = const []});

  /// How likely each child is, by its place.
  final List<double> weights;

  final List<int> _left = [];

  @override
  void onStart(BtRun run) {
    _left
      ..clear()
      ..addAll([for (var i = 0; i < children.length; i++) i]);
    _pick(run);
  }

  double _weight(int i) => i < weights.length ? math.max(0, weights[i]) : 1;

  /// Puts the one to run first in the list.
  void _pick(BtRun run) {
    var total = 0.0;
    for (final i in _left) {
      total += _weight(i);
    }
    var at = run.random.nextDouble() * total;
    for (var k = 0; k < _left.length; k++) {
      at -= _weight(_left[k]);
      if (at > 0 && k < _left.length - 1) continue;
      _left.insert(0, _left.removeAt(k));
      return;
    }
  }

  @override
  BtStatus tick(BtRun run) {
    while (_left.isNotEmpty) {
      final status = children[_left.first].run(run);
      if (status != BtStatus.failure) return status;
      _left.removeAt(0);
      _pick(run);
    }
    return BtStatus.failure;
  }
}

/// Runs the child that is worth most right now, by the scores on it
/// ([BtScore]): "eat, sleep or flee, whichever is needed most". One without
/// a score is worth 0.5.
///
/// Looks again every [recheck] seconds, and changes to another when that is
/// worth more by [margin], so it does not waver between two alike.
class BtUtility extends BtComposite {
  /// Looks again every [recheck] seconds.
  BtUtility({this.recheck = 0.5, this.margin = 0.1});

  /// Seconds between looks; 0 or less only when a child ends.
  final double recheck;

  /// How much more another must be worth to take over.
  final double margin;

  int _at = -1;
  double _left = 0;
  final Set<int> _failed = {};

  @override
  void onStart(BtRun run) {
    _at = -1;
    _failed.clear();
  }

  static double _worth(BtRun run, BtNode child) {
    var worth = -1.0;
    for (final d in child.decorators) {
      if (d is BtScore) worth = math.max(worth, d.score(run));
    }
    return worth < 0 ? 0.5 : worth;
  }

  int _best(BtRun run) {
    var best = -1;
    var most = 0.0;
    for (var i = 0; i < children.length; i++) {
      if (_failed.contains(i)) continue;
      if (i != _at && !children[i].mayStart(run)) continue;
      final worth = _worth(run, children[i]) + (i == _at ? margin : 0);
      if (worth > most) {
        most = worth;
        best = i;
      }
    }
    return best;
  }

  @override
  BtStatus tick(BtRun run) {
    _left -= run.deltaTime;
    if (_at >= 0 && recheck > 0 && _left <= 0) {
      _left = recheck;
      final best = _best(run);
      if (best >= 0 && best != _at) {
        children[_at].abort(run);
        _at = best;
      }
    }
    while (true) {
      if (_at < 0) {
        _at = _best(run);
        _left = recheck;
        if (_at < 0) return BtStatus.failure;
      }
      final status = children[_at].run(run);
      if (status != BtStatus.failure) return status;
      _failed.add(_at);
      _at = -1;
    }
  }
}

// ── Decorators ─────────────────────────────────────────────────────────────

/// How a [BtCompare] compares.
enum BtTest {
  /// There is a value, and it is not `false`, 0 or empty.
  isSet,

  /// There is none, or it is `false`, 0 or empty.
  isNotSet,

  /// It is the same.
  equals,

  /// It is not the same.
  notEquals,

  /// It is less.
  less,

  /// It is more.
  more,
}

/// Lets its node run while a value on the blackboard is as asked: "while
/// `targetSeen`", "when `ammo` is less than 5".
class BtCompare extends BtDecorator {
  /// Compares the value called [key] with [value] by [test].
  BtCompare(
    this.key, {
    this.test = BtTest.isSet,
    this.value,
    this.keepsChecking = true,
    this.takesOver = false,
  });

  /// The value's name.
  final String key;

  /// How it is compared.
  final BtTest test;

  /// What with; a text starting with `$` names another value.
  final Object? value;

  /// Whether the node is cut short when it no longer holds.
  final bool keepsChecking;

  @override
  final bool takesOver;

  @override
  bool mayStart(BtRun run) {
    final board = run.blackboard;
    switch (test) {
      case BtTest.isSet:
        return board.isOn(key);
      case BtTest.isNotSet:
        return !board.isOn(key);
      case _:
    }
    final to = switch (value) {
      final String s when s.startsWith(r'$') => board[s.substring(1)],
      _ => value,
    };
    final has = board[key];
    return switch (test) {
      BtTest.equals => has == to,
      BtTest.notEquals => has != to,
      BtTest.less => has is num && to is num && has < to,
      BtTest.more => has is num && to is num && has > to,
      _ => false,
    };
  }

  @override
  bool mayGoOn(BtRun run) => !keepsChecking || mayStart(run);
}

/// Lets its node run while the game's own check holds; registered by name
/// (`ai.nodes.condition`).
class BtCheck extends BtDecorator {
  /// Asks [check].
  BtCheck(this.check, {this.keepsChecking = true, this.takesOver = false});

  /// The game's check.
  final bool Function(BtRun run) check;

  /// Whether the node is cut short when it no longer holds.
  final bool keepsChecking;

  @override
  final bool takesOver;

  @override
  bool mayStart(BtRun run) => check(run);

  @override
  bool mayGoOn(BtRun run) => !keepsChecking || check(run);
}

/// Turns success into failure and failure into success.
class BtInvert extends BtDecorator {
  @override
  BtStatus result(BtRun run, BtStatus status) => switch (status) {
    BtStatus.success => BtStatus.failure,
    BtStatus.failure => BtStatus.success,
    BtStatus.running => status,
  };
}

/// Counts a failure as a success: for what may not work and matters little.
class BtAlwaysSucceed extends BtDecorator {
  @override
  BtStatus result(BtRun run, BtStatus status) =>
      status == BtStatus.failure ? BtStatus.success : status;
}

/// Has its node run again when it ends, [times] in all (0: for ever). Stops
/// as a failure when the node fails, or with [untilFailure] as a success.
class BtRepeat extends BtDecorator {
  /// Repeats it [times].
  BtRepeat({this.times = 0, this.untilFailure = false});

  /// How often it runs in all; 0 for ever.
  final int times;

  /// Whether the node failing is how it is meant to end.
  final bool untilFailure;

  int _done = 0;

  @override
  void onStart(BtRun run) => _done = 0;

  @override
  BtStatus result(BtRun run, BtStatus status) {
    if (status == BtStatus.running) return status;
    if (status == BtStatus.failure) {
      return untilFailure ? BtStatus.success : status;
    }
    _done++;
    return times > 0 && _done >= times ? BtStatus.success : BtStatus.running;
  }
}

/// Keeps its node from beginning again for [seconds] (and up to [spread]
/// more) after it ended.
class BtCooldown extends BtDecorator {
  /// Waits [seconds] between two goes.
  BtCooldown(this.seconds, {this.spread = 0});

  /// How long.
  final double seconds;

  /// How much longer at most, by chance.
  final double spread;

  double _until = double.negativeInfinity;

  @override
  bool mayStart(BtRun run) => run.time >= _until;

  @override
  void onEnd(BtRun run) =>
      _until = run.time + seconds + run.random.nextDouble() * spread;
}

/// Ends its node as a failure when it takes longer than [seconds].
class BtTimeLimit extends BtDecorator {
  /// Gives it [seconds].
  BtTimeLimit(this.seconds);

  /// How long it may take.
  final double seconds;

  double _from = 0;

  @override
  void onStart(BtRun run) => _from = run.time;

  @override
  bool mayGoOn(BtRun run) => run.time - _from <= seconds;
}

/// Lets its node begin one time in so many ([chance], 0 to 1). It is drawn
/// once a second, not at each look.
class BtChance extends BtDecorator {
  /// Lets it begin with a chance of [chance].
  BtChance(this.chance);

  /// 0 (never) to 1 (always).
  final double chance;

  double _drawn = double.negativeInfinity;
  bool _yes = false;

  @override
  bool mayStart(BtRun run) {
    if (run.time - _drawn >= 1) {
      _drawn = run.time;
      _yes = run.random.nextDouble() < chance;
    }
    return _yes;
  }

  @override
  void onEnd(BtRun run) => _drawn = double.negativeInfinity;
}

/// Lets only so many characters run their nodes at once: at most [most] of
/// a squad (or, with none, of everyone) hold the token called [name].
/// Whoever has waited longest is next, so attackers take turns.
class BtToken extends BtDecorator {
  /// At most [most] at once hold [name].
  BtToken(this.name, {this.most = 1, this.rest = 0});

  /// The token's name: `attack`.
  final String name;

  /// How many may hold one at once.
  final int most;

  /// Seconds before the same character may have one again.
  final double rest;

  @override
  bool mayStart(BtRun run) =>
      run.ai.squads.mayTake(run.world, run.entity, name, most: most);

  @override
  void onStart(BtRun run) => run.ai.squads.take(run.world, run.entity, name);

  @override
  void onEnd(BtRun run) =>
      run.ai.squads.giveBack(run.world, run.entity, name, rest: rest);
}

/// What its node is worth to a [BtUtility] above it: the product of its
/// [considerations], times [weight].
class BtScore extends BtDecorator {
  /// Worth by [considerations].
  BtScore(this.considerations, {this.weight = 1});

  /// What it depends on.
  final List<Consideration> considerations;

  /// Makes it count for more or less than its rivals.
  final double weight;

  /// What it is worth now, 0 to [weight].
  double score(BtRun run) =>
      weight * Consideration.together(considerations, run.blackboard);
}

// ── Services ───────────────────────────────────────────────────────────────

/// Keeps how far it is to something on the blackboard: sets [into] to the
/// distance to [to].
class BtMeasure extends BtService {
  /// Measures the distance to the place or entity called [to].
  BtMeasure(this.to, this.into);

  /// The place's or entity's name.
  final String to;

  /// The name the distance gets.
  final String into;

  @override
  void update(BtRun run) {
    final place = run.blackboard.place(to);
    final at = run.entity.getComponent<TransformComponent>()?.position;
    run.blackboard[into] = place == null || at == null
        ? null
        : at.distanceTo(place);
  }
}

/// Runs the game's own code every so often beside a node; registered by
/// name (`ai.nodes.service`).
class BtDo extends BtService {
  /// Runs [action].
  BtDo(this.action);

  /// The game's code.
  final void Function(BtRun run) action;

  @override
  void update(BtRun run) => action(run);
}

// ── Tasks ──────────────────────────────────────────────────────────────────

/// The game's own task; registered by name (`ai.nodes.task`).
class BtAction extends BtTask {
  /// Asks [action] at each tick until it says it is done.
  BtAction(this.action);

  /// The game's code.
  final BtStatus Function(BtRun run) action;

  @override
  BtStatus tick(BtRun run) => action(run);
}

/// Waits [seconds], and up to [spread] more by chance.
class BtWait extends BtTask {
  /// Waits [seconds].
  BtWait(this.seconds, {this.spread = 0});

  /// How long.
  final double seconds;

  /// How much longer at most.
  final double spread;

  double _until = 0;

  @override
  void onStart(BtRun run) =>
      _until = run.time + seconds + run.random.nextDouble() * spread;

  @override
  BtStatus tick(BtRun run) =>
      run.time >= _until ? BtStatus.success : BtStatus.running;
}

/// Sets a value on the blackboard; a text starting with `$` copies another.
class BtSet extends BtTask {
  /// Sets [key] to [value] (null removes it).
  BtSet(this.key, this.value);

  /// The value's name.
  final String key;

  /// What it becomes.
  final Object? value;

  @override
  BtStatus tick(BtRun run) {
    final v = value;
    run.blackboard[key] = v is String && v.startsWith(r'$')
        ? run.blackboard[v.substring(1)]
        : v;
    return BtStatus.success;
  }
}

/// Goes to a place or an entity on the blackboard, the way its mover
/// ([AiMover]) knows: round walls with a navmesh, else straight there.
/// Follows one that moves. Fails when there is no way.
class BtMoveTo extends BtTask {
  /// Goes to what [to] names, to [within] of it.
  BtMoveTo(this.to, {this.speed, this.within = 0.5});

  /// The place's or entity's name.
  final String to;

  /// How fast; null for its own speed.
  final double? speed;

  /// How near is there.
  final double within;

  Vector3? _going;

  @override
  void onStart(BtRun run) => _going = null;

  @override
  BtStatus tick(BtRun run) {
    final mover = run.ai.moverOf(run.world, run.entity);
    final to = run.blackboard.place(this.to);
    final at = run.entity.getComponent<TransformComponent>()?.position;
    if (to == null || at == null) return BtStatus.failure;
    final going = _going;
    if (going == null || going.distanceTo(to) > math.max(within, 0.05)) {
      _going = Vector3.copy(to);
      mover.moveTo(run.world, run.entity, to, speed: speed, within: within);
      if (going == null) return BtStatus.running;
    }
    return switch (mover.stateOf(run.world, run.entity)) {
      AiMoveState.moving => BtStatus.running,
      AiMoveState.arrived => BtStatus.success,
      AiMoveState.idle || AiMoveState.blocked => BtStatus.failure,
    };
  }

  @override
  void onEnd(BtRun run, {required bool aborted}) =>
      run.ai.moverOf(run.world, run.entity).stop(run.world, run.entity);
}

/// Picks somewhere to go, within [radius] of a place, and puts it on the
/// blackboard as [into]: on the navmesh when there is one.
class BtFindPlace extends BtTask {
  /// Picks a place about what [around] names (itself when empty).
  BtFindPlace(this.into, {this.around = '', this.radius = 10});

  /// The name the place gets.
  final String into;

  /// The place's or entity's name; empty for where it stands.
  final String around;

  /// How far from there at most.
  final double radius;

  @override
  BtStatus tick(BtRun run) {
    final centre = around.isEmpty
        ? run.entity.getComponent<TransformComponent>()?.position
        : run.blackboard.place(around);
    if (centre == null) return BtStatus.failure;
    final found = run.ai
        .moverOf(run.world, run.entity)
        .randomPlace(run.world, centre, radius, run.random);
    if (found == null) return BtStatus.failure;
    run.blackboard[into] = found;
    return BtStatus.success;
  }
}

/// Turns to face a place or an entity, until it does (or, with [keep], for
/// as long as it runs).
class BtFace extends BtTask {
  /// Faces what [to] names, turning [speed] radians a second.
  BtFace(this.to, {this.speed = 6, this.keep = false});

  /// The place's or entity's name.
  final String to;

  /// Radians a second.
  final double speed;

  /// Whether it goes on facing it.
  final bool keep;

  @override
  BtStatus tick(BtRun run) {
    final place = run.blackboard.place(to);
    if (place == null) return BtStatus.failure;
    final mover = run.ai.moverOf(run.world, run.entity)
      ..face(run.world, run.entity, place, speed: speed);
    if (keep) return BtStatus.running;
    // Near enough: what it faces may be moving.
    return mover.isTurnedTo(run.world, run.entity, place)
        ? BtStatus.success
        : BtStatus.running;
  }

  @override
  void onEnd(BtRun run, {required bool aborted}) =>
      run.ai.moverOf(run.world, run.entity).stopFacing(run.world, run.entity);
}

/// Fires an [AiSignalEvent] on the world's events: for a sound, an effect,
/// anything the game listens for.
class BtSignal extends BtTask {
  /// Fires one called [name].
  BtSignal(this.name);

  /// Which signal.
  final String name;

  @override
  BtStatus tick(BtRun run) {
    run.world.events.fire(AiSignalEvent(name, run.entity));
    return BtStatus.success;
  }
}

/// Runs another behaviour tree's root in its place, with the same
/// blackboard.
class BtSubtree extends BtTask {
  /// Runs the tree at [path].
  BtSubtree(this.path);

  /// The tree's file.
  final String path;

  /// Its nodes, once it is loaded.
  BtNode? root;

  bool _asked = false;

  @override
  BtStatus tick(BtRun run) {
    final tree = root ??= run.ai.trees.make(path);
    if (tree != null) return tree.run(run);
    if (run.ai.trees.hasFailed(path)) return BtStatus.failure;
    if (!_asked) {
      _asked = true;
      run.ai.trees.load(path).ignore();
    }
    return BtStatus.running;
  }

  @override
  void onEnd(BtRun run, {required bool aborted}) => root?.abort(run);
}

/// Writes a line to the console, while making a tree.
class BtLog extends BtTask {
  /// Writes [text]; `{name}` shows a value on the blackboard.
  BtLog(this.text);

  /// The line.
  final String text;

  @override
  BtStatus tick(BtRun run) {
    debugPrint(
      'AI ${run.entity.name ?? run.entity.id}: '
      '${text.replaceAllMapped(RegExp(r'\{([\w.]+)\}'), (m) => '${run.blackboard[m[1]!]}')}',
    );
    return BtStatus.success;
  }
}

/// Sets a parameter of the entity's animator: a trigger to `true`, a speed
/// to a number. A text starting with `$` takes a value on the blackboard.
class BtAnimate extends BtTask {
  /// Sets [parameter] to [value].
  BtAnimate(this.parameter, this.value);

  /// The parameter's name.
  final String parameter;

  /// What it becomes.
  final Object value;

  @override
  BtStatus tick(BtRun run) {
    final animator = run.entity.getComponent<AnimatorComponent>();
    if (animator == null) return BtStatus.failure;
    final v = value;
    final to = v is String && v.startsWith(r'$')
        ? run.blackboard[v.substring(1)]
        : v;
    if (to == null) return BtStatus.failure;
    animator.parameters[parameter] = to;
    return BtStatus.success;
  }
}
