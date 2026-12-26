/// Runs the behaviour trees of a world.
library;

import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show BehaviorTreeFile;

import '../ecs/ecs.dart';
import '../persistence/persistence.dart';
import 'ai_context.dart';
import 'behavior_node.dart';
import 'behavior_tree_component.dart';

/// Runs every [BehaviorTreeComponent]: near [focus] as often as each asks
/// for, further off less often, down to [farTicksPerSecond]; spread over the
/// steps, so that a crowd's thinking costs about the same each frame.
///
/// Characters go on walking at full rate in between.
class BehaviorTreeSystem extends System
    implements OriginShiftListener, SavePart {
  /// Thinks most about what is near [focus]: the camera, in a game. Without
  /// one all are near.
  BehaviorTreeSystem({
    this.focus,
    this.near = 40,
    this.far = 160,
    this.farTicksPerSecond = 1,
  });

  /// Where the player looks from; null for nowhere.
  Vector3? Function()? focus;

  /// Within this of [focus] trees run at their own rate, and beyond [far]
  /// at [farTicksPerSecond]; between them in proportion. In the world's
  /// units.
  double near, far;

  /// Ticks a second beyond [far].
  double farTicksPerSecond;

  /// Trees asked in the last step.
  int get ticked => _ticked;
  int _ticked = 0;

  @override
  List<Type> get requiredComponents => const [BehaviorTreeComponent];

  @override
  int get priority => SystemPriorities.ai;

  @override
  void update(double deltaTime) {
    _ticked = 0;
    final ai = world.context.ai;
    final at = focus?.call();
    for (final entity in entities) {
      final c = entity.getComponent<BehaviorTreeComponent>()!;
      if (!entity.isActive || !c.enabled) {
        if (c.root?.isActive ?? false) c.restart();
        continue;
      }
      final root = _rootOf(entity, c);
      if (root == null) continue;
      ai.moverOf(world, entity).step(world, entity, deltaTime);
      c.since += deltaTime;
      if (c.due < 0) {
        // Spread out over the time between two ticks.
        c.due = (entity.id * 0.618034) % 1 / math.max(c.ticksPerSecond, 0.01);
      }
      c.due -= deltaTime;
      if (c.due > 0) continue;
      tick(entity, c, root);
      c.due = math.max(1e-6, c.due + 1 / _rate(entity, c, at));
    }
  }

  double _rate(Entity entity, BehaviorTreeComponent c, Vector3? focus) {
    final own = math.max(c.ticksPerSecond, 0.01);
    final at = entity.getComponent<TransformComponent>()?.position;
    if (focus == null || at == null || own <= farTicksPerSecond) return own;
    final d = at.distanceTo(focus);
    if (d <= near) return own;
    if (d >= far) return farTicksPerSecond;
    return own + (farTicksPerSecond - own) * (d - near) / (far - near);
  }

  /// Asks [entity]'s tree what to do, now. [update] does as it is due.
  void tick(Entity entity, BehaviorTreeComponent c, BtNode root) {
    final run = c.run ??= BtRun(world, entity, c);
    run
      ..deltaTime = c.since
      ..time += c.since
      ..ticks += 1;
    c.since = 0;
    _ticked++;
    c.lastStatus = root.run(run);
  }

  /// [entity]'s nodes, made from its file when that is there.
  BtNode? _rootOf(Entity entity, BehaviorTreeComponent c) {
    final trees = world.context.ai.trees;
    if (c.treePath.isEmpty) {
      if (c.madeFrom != null || c.root != null && c.run == null) {
        if (c.madeFrom != null) c.root = null;
        c.madeFrom = null;
        _begin(entity, c, null);
      }
      return c.root;
    }
    final from = (c.treePath, trees.version(c.treePath));
    if (c.madeFrom == from && c.root != null) return c.root;
    final file = trees.file(c.treePath);
    if (file == null) {
      if (!trees.hasFailed(c.treePath)) trees.load(c.treePath).ignore();
      return null;
    }
    if (c.madeFrom == from) return null;
    c.restart();
    c
      ..madeFrom = from
      ..root = trees.build(file);
    _begin(entity, c, file);
    return c.root;
  }

  /// Puts on the blackboard what is to start with, where nothing is yet.
  void _begin(Entity entity, BehaviorTreeComponent c, BehaviorTreeFile? file) {
    c.blackboard.game = world.context.variables;
    if (c.run == null) c.random = math.Random(c.seed == 0 ? entity.id : c.seed);
    final start = {
      for (final v in file?.values ?? const []) v.name: v.value,
      ...c.values,
    };
    for (final MapEntry(:key, :value) in start.entries) {
      if (c.blackboard.has(key)) continue;
      c.blackboard[key] = switch (value) {
        [final num x, final num y] => Vector3(x.toDouble(), y.toDouble(), 0),
        [final num x, final num y, final num z] => Vector3(
          x.toDouble(),
          y.toDouble(),
          z.toDouble(),
        )..sub(world.floatingOrigin.offset),
        num() || bool() || String() => value,
        _ => null,
      };
    }
  }

  @override
  void onOriginShift(Vector3 by) {
    final ai = world.context.ai;
    for (final entity in entities) {
      ai.moverOf(world, entity).shiftOrigin(entity, by);
    }
  }

  // ── Saved games ──

  @override
  String get saveName => 'ai';

  @override
  Object? saveState() {
    final boards = {
      for (final entity in entities)
        if (world.saveIds.idOf(entity) case final id?)
          id: entity.getComponent<BehaviorTreeComponent>()!.blackboard.save(
            world,
          ),
    }..removeWhere((_, board) => board.isEmpty);
    return boards.isEmpty ? null : boards;
  }

  @override
  void restoreState(Object? state) {
    final boards = state is Map ? state : const {};
    for (final entity in entities) {
      final c = entity.getComponent<BehaviorTreeComponent>()!;
      final saved = boards[world.saveIds.idOf(entity)];
      if (saved is! Map) continue;
      c
        ..restart()
        ..blackboard.restore(world, saved.cast<String, dynamic>());
    }
  }
}
