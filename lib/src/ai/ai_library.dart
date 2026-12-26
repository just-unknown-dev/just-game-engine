/// What an engine's AI characters share.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show BehaviorNodeData, BehaviorPartData, BehaviorTreeFile;

import '../ecs/ecs.dart';
import 'ai_mover.dart';
import 'behavior_node.dart';
import 'behavior_node_types.dart';
import 'squads.dart';

/// Reads a behaviour tree by path.
typedef BehaviorTreeLoader = Future<BehaviorTreeFile> Function(String path);

/// What the AI characters of one engine share: the kinds of nodes their
/// trees are made of, the trees that are loaded, how they move, and their
/// squads. `world.context.ai`.
final class AiLibrary {
  /// For [context].
  AiLibrary(EngineContext context) {
    trees = BehaviorTrees(
      nodes,
      (path) async =>
          BehaviorTreeFile.parse(await context.bundle.loadString(path)),
    );
  }

  /// The kinds of nodes, decorators and services.
  final BtNodeTypes nodes = BtNodeTypes();

  /// The trees.
  late final BehaviorTrees trees;

  /// What moves characters; the last added that moves one is asked first.
  final List<AiMover> movers = [];

  /// What moves a character none of [movers] does.
  StraightMover straight = StraightMover();

  /// The squads and their tokens.
  final AiSquads squads = AiSquads();

  /// What moves [entity].
  AiMover moverOf(World world, Entity entity) {
    for (var i = movers.length - 1; i >= 0; i--) {
      if (movers[i].moves(world, entity)) return movers[i];
    }
    return straight;
  }
}

/// The behaviour trees that are loaded, by their paths.
final class BehaviorTrees {
  /// Trees of [_types]' nodes, read by [load].
  BehaviorTrees(this._types, this.loader);

  final BtNodeTypes _types;

  /// Reads a tree; from the game's assets unless replaced.
  BehaviorTreeLoader loader;

  final Map<String, BehaviorTreeFile> _files = {};
  final Map<String, Future<void>> _loading = {};
  final Set<String> _failed = {};
  final Map<String, int> _versions = {};

  /// The tree at [path], when it is loaded.
  BehaviorTreeFile? file(String path) => _files[path];

  /// Goes up by one each time another tree is put at [path].
  int version(String path) => _versions[path] ?? 0;

  /// Whether [path] could not be read.
  bool hasFailed(String path) => _failed.contains(path);

  /// Reads the tree at [path], once.
  Future<void> load(String path) => _loading[path] ??= () async {
    try {
      final file = await loader(path);
      // One put there meanwhile stays.
      if (!_files.containsKey(path)) put(path, file);
    } catch (e) {
      _failed.add(path);
      debugPrint('Behaviour tree $path cannot be read: $e');
    }
  }();

  /// Has [file] be the tree at [path]; what runs it starts over.
  void put(String path, BehaviorTreeFile file) {
    _files[path] = file;
    _failed.remove(path);
    _versions[path] = version(path) + 1;
  }

  /// Forgets the tree at [path], so that it is read again.
  void drop(String path) {
    _files.remove(path);
    _loading.remove(path);
    _failed.remove(path);
    _versions[path] = version(path) + 1;
  }

  /// New nodes of the tree at [path]; null while it is not loaded, or when
  /// it has none.
  BtNode? make(String path) {
    final file = _files[path];
    return file == null ? null : build(file);
  }

  /// New nodes of [file]; null when it has no root. A node of a kind that
  /// is not registered always fails, and says so once.
  BtNode? build(BehaviorTreeFile file) {
    final seen = <String>{};
    BtNode? make(String id) {
      final data = file.node(id);
      if (data == null || !seen.add(id)) return null;
      final node = _types.makeNode(data);
      if (node is BtComposite) {
        node.children = [for (final c in data.children) ?make(c)];
      }
      return node;
    }

    return make(file.root);
  }

  /// What is wrong with [file], for a person: its own faults, and kinds
  /// that are not registered.
  List<String> validate(BehaviorTreeFile file) => [
    ...file.validate(),
    for (final n in file.nodes) ..._wrong(n),
  ];

  Iterable<String> _wrong(BehaviorNodeData n) sync* {
    final type = _types.find(n.type);
    if (type == null) {
      if (n.type.isNotEmpty)
        yield 'Node "${n.id}" is a "${n.type}", which no one made.';
    } else if (type.kind != BtKind.composite && n.children.isNotEmpty) {
      yield 'Node "${n.id}" is a task: it cannot have children.';
    } else if (type.kind != BtKind.composite && type.kind != BtKind.task) {
      yield 'Node "${n.id}" is a ${type.kind.name}, which goes on a node.';
    }
    for (final (BehaviorPartData part, BtKind kind) in [
      for (final d in n.decorators) (d, BtKind.decorator),
      for (final s in n.services) (s, BtKind.service),
    ]) {
      final type = _types.find(part.type);
      if (type?.kind != kind) {
        yield 'Node "${n.id}" has a ${kind.name} "${part.type}", which no one made.';
      }
    }
  }
}
