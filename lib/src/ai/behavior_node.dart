/// The parts behaviour trees are made of.
library;

import 'dart:math' as math;

import '../ecs/ecs.dart';
import 'ai_context.dart';
import 'ai_library.dart';
import 'behavior_tree_component.dart';
import 'blackboard.dart';

/// How a node of a behaviour tree is getting on.
enum BtStatus {
  /// Not done yet: it is asked again at the next tick.
  running,

  /// Done, and it worked.
  success,

  /// Done, and it did not work.
  failure,
}

/// What a behaviour tree's nodes work with: whose tree it is, what it knows,
/// and how much time went by.
final class BtRun {
  /// A run of [component]'s tree for [entity] of [world].
  BtRun(this.world, this.entity, this.component);

  /// The world.
  final World world;

  /// Whose tree it is.
  final Entity entity;

  /// The component the tree runs on.
  final BehaviorTreeComponent component;

  /// What it knows.
  Blackboard get blackboard => component.blackboard;

  /// What AI characters share: how they move, their squads.
  AiLibrary get ai => world.context.ai;

  /// Seconds since this tree's last tick.
  double deltaTime = 0;

  /// Seconds this tree has run.
  double time = 0;

  /// Chance, the same each run for the same [BehaviorTreeComponent.seed].
  math.Random get random => component.random;

  /// How often the tree has ticked.
  int ticks = 0;
}

/// A node of a behaviour tree: a task that does something, or a composite
/// ([BtComposite]) that runs others.
///
/// Each character has nodes of its own, so a node may keep what it needs in
/// fields. Extend [BtTask] for a task.
abstract class BtNode {
  /// Names it in its file; the editor shows by it what runs.
  String id = '';

  /// What decides whether it may run, and what becomes of its result; the
  /// first is asked first.
  List<BtDecorator> decorators = const [];

  /// What goes on beside it while it runs.
  List<BtService> services = const [];

  bool _active = false, _began = false;

  /// What came of it the last time it ran; null before the first.
  BtStatus? lastStatus;

  /// The [BtRun.ticks] it last ran in.
  int lastTick = -1;

  /// Whether it is under way.
  bool get isActive => _active;

  /// Called as it begins.
  void onStart(BtRun run) {}

  /// Goes on with it.
  BtStatus tick(BtRun run);

  /// Called as it ends, or is cut short ([aborted]).
  void onEnd(BtRun run, {required bool aborted}) {}

  /// Whether every decorator lets it begin now.
  bool mayStart(BtRun run) {
    for (final d in decorators) {
      if (!d.mayStart(run)) return false;
    }
    return true;
  }

  /// Begins or goes on with it, its decorators and services with it. A
  /// composite calls this for its children.
  BtStatus run(BtRun run) {
    lastTick = run.ticks;
    if (!_active) {
      if (!mayStart(run)) return lastStatus = BtStatus.failure;
      _active = true;
      for (final d in decorators) {
        d.onStart(run);
      }
      for (final s in services) {
        s._start(run);
      }
    } else {
      for (var i = 0; i < decorators.length; i++) {
        if (decorators[i].mayGoOn(run)) continue;
        abort(run);
        // Those before it have their say in what that counts as.
        var status = BtStatus.failure;
        for (var j = i - 1; j >= 0; j--) {
          status = decorators[j].result(run, status);
        }
        return lastStatus = status;
      }
    }
    for (final s in services) {
      s._tick(run);
    }
    if (!_began) {
      _began = true;
      onStart(run);
    }
    final own = tick(run);
    if (own != BtStatus.running) {
      _began = false;
      onEnd(run, aborted: false);
    }
    var status = own;
    for (var i = decorators.length - 1; i >= 0; i--) {
      status = decorators[i].result(run, status);
    }
    if (status != BtStatus.running) {
      // A decorator may end what is still going (a time limit).
      if (_began) {
        _began = false;
        onEnd(run, aborted: true);
      }
      _stop(run);
    }
    return lastStatus = status;
  }

  /// Cuts it short, when it is under way.
  void abort(BtRun run) {
    if (!_active) return;
    if (_began) {
      _began = false;
      onEnd(run, aborted: true);
    }
    _stop(run);
  }

  void _stop(BtRun run) {
    _active = false;
    for (final d in decorators) {
      d.onEnd(run);
    }
    for (final s in services) {
      s.onEnd(run);
    }
  }
}

/// A node that does something: goes somewhere, waits, shoots.
///
/// ```dart
/// class Reload extends BtTask {
///   double _left = 0;
///
///   @override
///   void onStart(BtRun run) => _left = 2;
///
///   @override
///   BtStatus tick(BtRun run) {
///     _left -= run.deltaTime;
///     if (_left > 0) return BtStatus.running;
///     run.blackboard['ammo'] = 30;
///     return BtStatus.success;
///   }
/// }
/// ```
abstract class BtTask extends BtNode {}

/// A node that runs others, its [children].
abstract class BtComposite extends BtNode {
  /// What it runs, in order.
  List<BtNode> children = const [];

  @override
  void onEnd(BtRun run, {required bool aborted}) {
    for (final c in children) {
      c.abort(run);
    }
  }
}

/// Sits on a node: decides whether it may run, and what becomes of its
/// result.
abstract class BtDecorator {
  /// Whether the node may begin. Asked often, also while something else
  /// runs: change nothing here.
  bool mayStart(BtRun run) => true;

  /// Whether the node may go on; asked at each tick while it runs.
  bool mayGoOn(BtRun run) => true;

  /// Whether the node takes over from one further down its selector as soon
  /// as it may begin, rather than wait for that to end.
  bool get takesOver => false;

  /// Called as the node begins.
  void onStart(BtRun run) {}

  /// What the node's [status] counts as. `running` after it ended has it
  /// begin again at the next tick.
  BtStatus result(BtRun run, BtStatus status) => status;

  /// Called as the node ends, or is cut short.
  void onEnd(BtRun run) {}
}

/// Goes on beside a node while it runs, every [interval] seconds: keeps
/// something on the blackboard up to date.
abstract class BtService {
  /// Seconds between two updates; 0 for each tick.
  double interval = 0.5;

  double _left = 0;

  /// Does its work; [run]'s `deltaTime` is the tree's, not since the last
  /// update.
  void update(BtRun run);

  /// Called as the node ends, or is cut short.
  void onEnd(BtRun run) {}

  void _start(BtRun run) => _left = 0;

  void _tick(BtRun run) {
    _left -= run.deltaTime;
    if (_left > 0) return;
    _left = interval;
    update(run);
  }
}
