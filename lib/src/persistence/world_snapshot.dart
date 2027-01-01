/// A level's saved state: its entities with save IDs as they are, those
/// destroyed, and what its streamed cells keep.
library;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';
import '../ecs/serialization/entity_state.dart';
import '../scenes/scenes.dart';
import '../streaming/streaming.dart';

/// Takes and puts back what a world holds of the entities that have a
/// [SaveIdComponent].
///
/// `SaveGames` uses it; use it alone for a quick "try again" that keeps
/// nothing between sessions:
///
/// ```dart
/// final before = WorldSnapshot.take(world);
/// // … the player fails …
/// await WorldSnapshot.restore(world, before);
/// ```
abstract final class WorldSnapshot {
  /// What [world] is now, as JSON values. Entities without a save ID are
  /// not in it, nor what only runs (a handle, a cache). It stays as it is
  /// while the game goes on.
  static Map<String, dynamic> take(World world) {
    final shot = shotOf(world, streamed: false);
    final entities = shot['entities'] as List<EntityShot>;
    return {
      ...shot,
      'entities': [for (final e in entities) e.toJson()],
      'streaming': ?world.getSystem<WorldStreamingSystem>()?.save(),
    };
  }

  /// [take], with each entity an [EntityShot]: as short a stop of the game
  /// as it can be, for what is written out bit by bit after.
  @internal
  static Map<String, dynamic> shotOf(World world, {bool streamed = true}) {
    final streaming = world.getSystem<WorldStreamingSystem>();
    final ids = world.saveIds;
    final entries = <EntityShot>[];
    for (final MapEntry(key: id, value: entity) in ids.entities.entries) {
      // What a streamed cell made, the streaming keeps.
      if (streaming?.keeps(entity) ?? false) continue;
      entries.add(_entry(world, entity, id));
    }
    return {
      'version': SceneFormat.current,
      'entities': entries,
      if (ids.destroyed.isNotEmpty) 'gone': ids.destroyed.toList()..sort(),
      if (streamed) 'streaming': ?streaming?.saveShot(),
    };
  }

  static const Map<String, dynamic> _root = {'root': true};

  static EntityShot _entry(World world, Entity entity, String? id) {
    final link = entity.getComponent<ParentComponent>();
    final parent = link?.parentId == null
        ? null
        : world.getEntity(link!.parentId!);
    final parentId = parent == null ? null : world.saveIds.idOf(parent);
    final prefab = entity.getComponent<PrefabInstanceComponent>();
    final whole = entity.getComponent<SaveIdComponent>()?.whole ?? id == null;
    if (link == null && prefab == null && !whole) {
      return EntityShot.of(world, entity, id: id, also: _root);
    }
    return EntityShot.of(
      world,
      entity,
      id: id,
      also: {
        if (parent == null) 'root': true,
        'parent': ?parentId,
        if (link != null && !link.inheritTransform) 'follows': false,
        if (prefab != null && !prefab.missing)
          'prefab': EntityState.detached(prefab.block.toJson()),
        if (whole)
          'children': [
            for (final child in _childrenOf(world, entity))
              if (world.saveIds.idOf(child) == null)
                _entry(world, child, null).toJson(),
          ],
      },
    );
  }

  static Iterable<Entity> _childrenOf(World world, Entity entity) => [
    for (final id
        in entity.getComponent<ChildrenComponent>()?.childIds ?? const <int>[])
      ?world.getEntity(id),
  ];

  /// Puts [saved] ([take]'s) back into [world], which has its level loaded:
  /// what was destroyed goes, what differs is set, and what is not there is
  /// made again. Reads the prefab files it needs first; the world changes
  /// all at once, after.
  ///
  /// Throws an [UnsupportedFormatVersionException] for a state saved by a
  /// newer engine, and a [FormatException] for one that is not a state.
  static Future<void> restore(World world, Map<String, dynamic> saved) async {
    final scene = SceneFormat.migrate({
      ...saved,
      'entities': saved['entities'] ?? const <Object?>[],
    }, hooks: world.context.migrations);
    final list = scene['entities'];
    if (list is! List) {
      throw const FormatException('A saved state without its entities.');
    }
    final entries = [for (final e in list) (e as Map).cast<String, dynamic>()];
    final prefabs = <String>{
      for (final e in entries)
        if (e['prefab'] case {'path': final String path}) path,
    };
    for (final path in prefabs) {
      try {
        await world.context.prefabLibrary.load(path);
      } on Object catch (error) {
        debugPrint('WorldSnapshot: could not read the prefab $path: $error');
      }
    }
    if (world.context.isDisposed) return;
    _restore(world, entries, saved);
  }

  static void _restore(
    World world,
    List<Map<String, dynamic>> entries,
    Map<String, dynamic> saved,
  ) {
    final ids = world.saveIds;
    final here = {...ids.entities};
    final streaming = world.getSystem<WorldStreamingSystem>();
    for (final id in (saved['gone'] as List? ?? const [])) {
      final entity = here.remove(id);
      if (entity != null && !(streaming?.keeps(entity) ?? false)) {
        world.destroyEntity(entity);
      }
      // Destroyed still, when it is saved again.
      ids.markDestroyed('$id');
    }

    final top = <(Map<String, dynamic>, Entity)>[];
    for (final entry in entries) {
      final id = '${entry['id']}';
      var entity = here[id];
      if (entity != null && !entity.isAlive) entity = null;
      if (entity != null && entry['children'] is List) {
        final old = entity;
        ids.unloading(() => world.destroyEntity(old));
        entity = null;
      }
      final made = entity ?? _make(world, entry);
      here[id] = made;
      top.add((entry, made));
    }
    // Links first, then places: a parent's before its children's, which
    // follow it until they are put in their own.
    final moved = _link(world, top, here);
    final done = <Entity>{};
    final entryOf = {for (final (entry, entity) in top) entity: entry};
    void put(Entity entity) {
      if (!done.add(entity)) return;
      final parent = entity.getComponent<ParentComponent>()?.parentId;
      final above = parent == null ? null : world.getEntity(parent);
      if (above != null && entryOf.containsKey(above)) put(above);
      EntityState.restore(world, entity, entryOf[entity]!);
      if (moved.contains(entity)) world.transformHierarchy.adopt(entity);
    }

    for (final (_, entity) in top) {
      if (entity.isAlive) put(entity);
    }
    streaming?.restore((saved['streaming'] as Map?)?.cast<String, dynamic>());
  }

  static Entity _make(World world, Map<String, dynamic> entry) {
    final name = entry['name'] as String?;
    if (entry['prefab'] case final Map prefab) {
      final made = SceneLoader.load(world, {
        'version': SceneFormat.current,
        'entities': [
          {'name': name ?? '${entry['id']}', 'prefab': prefab},
        ],
      });
      if (made.isNotEmpty) return made.first;
    }
    final entity = world.createEntity(name: name);
    for (final raw in (entry['children'] as List? ?? const [])) {
      final child = (raw as Map).cast<String, dynamic>();
      final made = _make(world, child);
      EntityState.restore(world, made, child);
      _under(made, entity, follows: child['follows'] != false);
    }
    return entity;
  }

  /// Puts each under the parent it was saved under, and returns those that
  /// were not there already.
  static Set<Entity> _link(
    World world,
    List<(Map<String, dynamic>, Entity)> top,
    Map<String, Entity> here,
  ) {
    final under = <(Entity, Entity, Map<String, dynamic>)>[];
    // All of them off first: two that changed places would make a loop.
    for (final (entry, entity) in top) {
      final link = entity.getComponent<ParentComponent>();
      if (entry['parent'] case final String id) {
        final parent = here[id];
        if (parent == null || !parent.isAlive || parent == entity) continue;
        link?.inheritTransform = entry['follows'] != false;
        if (link?.parentId == parent.id) continue;
        link?.parentId = null;
        under.add((entity, parent, entry));
      } else if (entry['root'] == true) {
        link?.parentId = null;
      }
    }
    for (final (entity, parent, entry) in under) {
      _under(entity, parent, follows: entry['follows'] != false);
    }
    return {for (final (entity, _, _) in under) entity};
  }

  static void _under(Entity child, Entity parent, {required bool follows}) {
    final link = child.getComponent<ParentComponent>();
    if (link == null) {
      child.addComponent(
        ParentComponent(parentId: parent.id, inheritTransform: follows),
      );
    } else {
      link
        ..parentId = parent.id
        ..inheritTransform = follows;
    }
    if (!parent.hasComponent<ChildrenComponent>()) {
      parent.addComponent(ChildrenComponent());
    }
    parent.getComponent<ChildrenComponent>()!.addChild(child.id);
  }
}
