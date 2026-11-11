/// Loads, poses and draws 2-D skeletons, and keeps sockets on their bones.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

import '../ecs/ecs.dart';
import '../rendering/render_items_component.dart';
import '../sprites/sprites_context.dart';
import 'ik_2d.dart';
import 'pose_modifiers_2d.dart';
import 'ragdolls_2d.dart';
import 'skeleton_2d_component.dart';
import 'skeleton_2d_render_item.dart';
import 'skeletons_2d.dart';
import 'socket_2d_component.dart';

/// A clip's event on a 2-D skeleton: the moment named in it, passed by
/// the heaviest clip an animator plays on [entity]'s base layer.
final class Skeleton2DEvent extends GameEvent {
  /// [name] on [entity].
  Skeleton2DEvent(this.entity, this.name);

  /// Whose skeleton.
  final Entity entity;

  /// The event's name in the clip.
  final String name;
}

/// Runs [Skeleton2DComponent]s: reads each skeleton and its atlas once
/// (`context.skeletons2D`, `context.sprites`), and each fixed step poses
/// it — its clip, when no animator plays it — and works out its bones'
/// world transforms, keeping the last step's to draw between — the file's
/// IK, then the gameplay IK and springs on it or below it
/// ([PoseModifiers2D]) over the clips, then a ragdoll's bodies when it is
/// limp ([Ragdolls2D]). Gives each a [Skeleton2DRenderItem].
/// Then moves every [Socket2DComponent] entity onto its bone, its last
/// place kept so it is drawn between too.
final class Skeleton2DSystem extends System {
  /// A system posing 2-D skeletons.
  Skeleton2DSystem() {
    priority = SystemPriorities.skeleton2D;
  }

  @override
  List<Type> get requiredComponents => const [
    Skeleton2DComponent,
    TransformComponent,
  ];

  final Map<Skeleton2DComponent, String> _loading = {};
  final Map<Skeleton2DComponent, Skeleton2DRenderItem> _items = {};
  final Set<String> _reported = {};
  int _version = -1;
  final Float64List _bone = Float64List(6);
  late final PoseModifiers2D _modifiers = PoseModifiers2D(world);

  /// The skeletons limp now, or getting up.
  late final Ragdolls2D ragdolls = Ragdolls2D(world);

  @override
  void onRemovedFromWorld() => ragdolls.dispose();

  @override
  void dispose() => ragdolls.dispose();

  @override
  void update(double deltaTime) {
    _modifiers.gather();
    final skeletons = world.context.skeletons2D;
    if (skeletons.version != _version) {
      // Something was read again: every skeleton loads afresh.
      _version = skeletons.version;
      for (final entity in entities) {
        entity.getComponent<Skeleton2DComponent>()?.instance = null;
      }
      _loading.clear();
    }
    final needItems = <Entity>[];
    for (final entity in entities) {
      final c = entity.getComponent<Skeleton2DComponent>()!;
      final instance = c.instance;
      if (instance == null || instance.path != c.skeleton) {
        c.instance = null;
        if (c.skeleton.isNotEmpty && _loading[c] != c.skeleton) _load(c);
        continue;
      }
      if (!entity.isActiveInHierarchy) continue;
      _step(entity, c, instance, deltaTime);
      final item = _items[c] ??= Skeleton2DRenderItem(c);
      final items = entity.getComponent<RenderItemsComponent>();
      if (items == null) {
        needItems.add(entity);
      } else if (!items.items.contains(item)) {
        items.items.add(item);
      }
    }
    // Archetypes change after the walk, never during it.
    for (final entity in needItems) {
      final c = entity.getComponent<Skeleton2DComponent>()!;
      entity.addComponent(RenderItemsComponent([_items[c]!]));
    }
    ragdolls.sweep();
    _placeSockets();
  }

  /// Poses [instance] for this step: what the animator plays on it, else
  /// its own clip.
  void _step(
    Entity entity,
    Skeleton2DComponent c,
    Skeleton2DInstance instance,
    double dt,
  ) {
    instance
      ..beginStep()
      ..elapsed += dt;
    final player = instance.player;
    if (instance.animated && player != null) {
      player.step(dt, instance.pose);
      for (final name in player.events) {
        world.events.fire(Skeleton2DEvent(entity, name));
      }
    } else if (!instance.animated) {
      final pose = instance.pose..setSetup();
      final clip = instance.data.clipNamed(c.clip);
      if (clip != null) {
        if (c.playing) instance.time += dt * c.speed;
        final d = clip.duration;
        final t = d <= 0
            ? 0.0
            : clip.clip.loop
            ? instance.time % d
            : instance.time.clamp(0.0, d);
        pose.sample(clip, t);
      }
    }
    // Parts the game set, then the skeleton's IK, over what the clips did.
    instance.applyAttachmentOverrides();
    solveIk2D(instance.pose, instance.world);
    _modifiers.apply(entity, c, instance, dt);
    ragdolls.apply(entity, c, instance, dt);
    instance.endStep();
  }

  Future<void> _load(Skeleton2DComponent c) async {
    final path = c.skeleton;
    _loading[c] = path;
    try {
      final data = await world.context.skeletons2D.load(path);
      final atlasPath = data.file.atlas;
      final atlas = atlasPath.isEmpty
          ? null
          : await world.context.sprites.acquireAtlas(atlasPath);
      // Asked for another meanwhile: that one wins.
      if (_loading[c] != path || c.skeleton != path) return;
      c.instance = Skeleton2DInstance(path, data, atlas);
    } catch (error) {
      if (_reported.add(path)) {
        debugPrint('Skeleton2DSystem: $path can\'t be read: $error');
      }
    }
  }

  void _placeSockets() {
    for (final archetype in world.queryArchetypes(const [
      Socket2DComponent,
      ParentComponent,
      TransformComponent,
    ])) {
      final sockets = archetype.getColumn(Socket2DComponent)!;
      final links = archetype.getColumn(ParentComponent)!;
      final transforms = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        if (!archetype.entityAt(row).isActiveInHierarchy) continue;
        final parentId = (links[row] as ParentComponent).parentId;
        final parent = parentId == null ? null : world.getEntity(parentId);
        final skeleton = parent?.getComponent<Skeleton2DComponent>();
        final at = parent?.getComponent<TransformComponent>();
        final instance = skeleton?.instance;
        if (skeleton == null || at == null || instance == null) continue;
        final bone = instance.data.boneIndex(
          (sockets[row] as Socket2DComponent).bone,
        );
        if (bone < 0) continue;
        final t = transforms[row] as TransformComponent;
        // Where the step began, kept as its last place; then where it is.
        _place(t, skeleton, at, instance, bone, 0);
        t.capturePrevious();
        _place(t, skeleton, at, instance, bone, 1);
      }
    }
  }

  /// Puts [t] on [bone] of [skeleton] (on the entity at [at]) [alpha] of
  /// the way from the last step: the bone's place, and its turn.
  void _place(
    TransformComponent t,
    Skeleton2DComponent skeleton,
    TransformComponent at,
    Skeleton2DInstance instance,
    int bone,
    double alpha,
  ) {
    instance.boneAt(bone, alpha, _bone);
    final flip = skeleton.facesLeft ? -1.0 : 1.0;
    final scale = skeleton.scale == 0 ? 1.0 : 1 / skeleton.scale;
    final lx = _bone[4] * flip * scale, ly = _bone[5] * scale;
    final turn = at.angle, cos = math.cos(turn), sin = math.sin(turn);
    final sx = at.scale.x, sy = at.scale.y;
    t.position.setValues(
      at.position.x + (lx * sx) * cos - (ly * sy) * sin,
      at.position.y + (lx * sx) * sin + (ly * sy) * cos,
      t.position.z,
    );
    // The bone's x axis, turned by the entity (mirrored when it faces left).
    final angle = math.atan2(_bone[2], _bone[0] * flip);
    t.angle = turn + angle;
  }
}
