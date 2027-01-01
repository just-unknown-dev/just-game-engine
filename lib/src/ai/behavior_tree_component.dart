/// A behaviour tree on an entity.
library;

import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';
import 'behavior_node.dart';
import 'blackboard.dart';

/// Has an entity think: runs the behaviour tree at [treePath]
/// (`*.bt.json`), made in the editor's Behaviour Tree window.
///
/// ```dart
/// guard.addComponent(BehaviorTreeComponent(treePath: 'assets/ai/guard.bt.json'));
/// guard.getComponent<BehaviorTreeComponent>()!.blackboard['post'] = gate;
/// ```
class BehaviorTreeComponent extends Component implements ShiftsWithOrigin {
  /// Runs the tree at [treePath].
  BehaviorTreeComponent({
    this.treePath = '',
    this.enabled = true,
    this.ticksPerSecond = 10,
    Map<String, dynamic>? values,
    this.seed = 0,
  }) : values = values ?? {};

  /// Runs [root], a tree made in code.
  BehaviorTreeComponent.of(
    BtNode root, {
    this.enabled = true,
    this.ticksPerSecond = 10,
    Map<String, dynamic>? values,
    this.seed = 0,
  }) : treePath = '',
       values = values ?? {},
       // ignore: prefer_initializing_formals
       root = root;

  /// The tree's file.
  String treePath;

  /// Whether it runs. Switched off, what was going on is cut short.
  bool enabled;

  /// How often it is asked what to do next, near the camera; further off it
  /// is less.
  double ticksPerSecond;

  /// What this one's blackboard starts with, over what the tree says.
  Map<String, dynamic> values;

  /// Makes its chances its own; 0 takes the entity's ID.
  int seed;

  /// What it knows.
  final Blackboard blackboard = Blackboard();

  /// Its nodes; null until the file is loaded.
  BtNode? root;

  /// Chance for its nodes.
  late math.Random random = math.Random(seed);

  /// Its run; null before the first tick.
  BtRun? run;

  /// What came of the last tick.
  BtStatus? lastStatus;

  /// Starts it over with the blackboard as it is.
  void restart() {
    final now = run;
    if (now != null) root?.abort(now);
    lastStatus = null;
  }

  @override
  void shiftOrigin(Vector3 by) => blackboard.shiftOrigin(by);

  /// Seconds until the next tick, and since the last.
  @internal
  double due = -1, since = 0;

  /// The path and its version [root] was made from.
  @internal
  (String, int)? madeFrom;
}
