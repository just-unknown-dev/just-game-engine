/// Finding what a camera is told to look at.
library;

import 'package:flutter/painting.dart' show Offset;

import '../ecs/ecs.dart';

/// Resolves the [EntityTarget]s cameras name to entities, once a frame.
///
/// Targets are late-bound on purpose. A level's camera is authored long
/// before the player it follows is spawned, and a respawn makes a *new*
/// player entity; a stored entity id would be wrong in both cases, a name or
/// a tag is right in both. Tags come from the world's index; names are
/// remembered for the frame.
class CameraTargetResolver {
  final Map<String, Entity?> _byName = {};
  World? _world;

  /// What stands in for a target nothing in the world answers to, or null
  /// for nothing.
  ///
  /// An editor sets this while a level is authored: the player a camera
  /// follows is made only when play starts, and until then the spawn point
  /// it will be made at stands in for it — so the camera, its gizmos and
  /// the game preview frame the shot play opens on. A game leaves it null:
  /// a target that is gone is gone. Asked only when the world has no
  /// answer, and never for `self` or [EntityTarget.none].
  List<Entity> Function(EntityTarget target)? standIns;

  /// Forgets last frame's lookups. Called by the brain before it evaluates.
  void beginFrame(World world) {
    _world = world;
    _byName.clear();
  }

  /// The entity [target] means — the first active one by that name, or the
  /// first active one with that tag — or null. [owner] is what `self` means.
  /// When there is none, the first of its [standIns].
  Entity? resolveTarget(EntityTarget target, {Entity? owner}) {
    final world = _world;
    if (world == null) return null;
    final found = switch (target.kind) {
      EntityTargetKind.self => owner,
      EntityTargetKind.name => _named(world, target.value),
      EntityTargetKind.tag =>
        target.value.isEmpty ? null : world.findTagged(target.value),
    };
    if (found != null || target.isSelf || target.isNone) return found;
    final standIns = this.standIns?.call(target);
    return standIns == null || standIns.isEmpty ? null : standIns.first;
  }

  /// Every active entity [target] means: all of them for a tag — all the
  /// players, not just the first — at most one otherwise. When there are
  /// none, its [standIns].
  List<Entity> resolveTargetAll(EntityTarget target, {Entity? owner}) {
    final world = _world;
    if (world == null) return const [];
    if (target.isTag) {
      if (target.value.isEmpty) return const [];
      final all = world.allTagged(target.value);
      if (all.isNotEmpty) return all;
      return standIns?.call(target) ?? const [];
    }
    final one = resolveTarget(target, owner: owner);
    return one == null ? const [] : [one];
  }

  /// The active entity called [name], else the first active one tagged
  /// [tag], else null.
  Entity? resolve({String name = '', String tag = ''}) {
    final world = _world;
    if (world == null) return null;
    final named = _named(world, name);
    if (named != null || tag.isEmpty) return named;
    return world.findTagged(tag);
  }

  /// Every active entity tagged [tag].
  List<Entity> resolveAll(String tag) {
    final world = _world;
    if (world == null || tag.isEmpty) return const [];
    return world.allTagged(tag);
  }

  /// The first active entity called [name]. Looked up once a frame per name:
  /// the first entity by that name is almost always the one (and the world
  /// finds it without a scan); only when it is switched off — a pooled
  /// player waiting for reuse while its replacement plays — are the rest
  /// searched for an active one.
  Entity? _named(World world, String name) {
    if (name.isEmpty) return null;
    return _byName.putIfAbsent(name, () {
      final first = world.findEntityByName(name);
      if (first == null || first.isActiveInHierarchy) return first;
      for (final entity in world.activeEntities) {
        if (entity.name == name) return entity;
      }
      return null;
    });
  }

  /// Where [entity] is, or null without a transform.
  static Offset? positionOf(Entity entity) =>
      entity.getComponent<TransformComponent>()?.position.toOffset();

  /// How fast [entity] says it is moving, or null when it does not say.
  static Offset? velocityOf(Entity entity) =>
      entity.getComponent<VelocityComponent>()?.velocity.toOffset();
}
