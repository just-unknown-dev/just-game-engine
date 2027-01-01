/// What AI characters see and hear.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart' show Offset;
import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import '../foundation/dimensions.dart';
import '../gameplay/health_component.dart';
import '../physics/physics.dart';
import 'ai_context.dart';
import 'ai_events.dart';
import 'behavior_tree_component.dart';
import 'squads.dart';

/// What a character knows of something it looks for.
final class Percept {
  Percept._(this.target);

  /// What it is about.
  final Entity target;

  /// How sure it is, from 0 to 1: at 1 it knows.
  double awareness = 0;

  /// Whether it knows of it, and has not forgotten.
  bool known = false;

  /// Whether it sees it now.
  bool seen = false;

  /// Where it last was, as far as it knows.
  final Vector3 lastAt = Vector3.zero();

  /// Seconds since it saw it, or was told of it.
  double sinceSeen = double.infinity;
}

/// Eyes and ears: notices entities with a tag it looks for, near enough, in
/// front and in plain view, and remembers them a while. Hears noises
/// ([AiNoiseEvent]).
///
/// What it notices goes on the entity's blackboard, for its behaviour tree:
/// `target` (the entity, once known), `targetSeen` (whether it sees it now),
/// `targetAt` (where it last was) and `noiseAt` (the last noise).
///
/// What has a [HealthComponent] with none left is not looked for, and is
/// forgotten.
class SensesComponent extends Component implements ShiftsWithOrigin {
  /// Eyes and ears for things tagged [looksFor].
  SensesComponent({
    this.looksFor = 'player',
    this.sightRange = 30,
    this.sightAngle = 120,
    this.closeRange = 0,
    this.eyeHeight = 1.6,
    this.targetHeight = 1.2,
    this.noticeTime = 0.6,
    this.memory = 8,
    this.hearing = 1,
  });

  /// The tag of what it looks for.
  String looksFor;

  /// How far it sees, in the world's units.
  double sightRange;

  /// How wide it sees, in degrees; 360 for all round. Once it knows of
  /// something it looks for it all round.
  double sightAngle;

  /// Within this it notices all round, in the world's units: a step right
  /// behind it. 0 for never.
  double closeRange;

  /// How far its eyes are above its position.
  double eyeHeight;

  /// How far what it looks at is above that thing's position: a chest.
  double targetHeight;

  /// Seconds until it is sure of something at the end of its sight; near, a
  /// third of that.
  double noticeTime;

  /// Seconds it knows of something it no longer sees.
  double memory;

  /// How well it hears: a noise carries this many times its reach to it. 0
  /// is deaf.
  double hearing;

  /// What it knows of each thing it looks for.
  final Map<Entity, Percept> percepts = {};

  /// Where the last noise it heard was; null for none.
  Vector3? noiseAt;

  double _due = 0;
  double _since = 0;
  bool _placed = false;

  /// What it goes after: the nearest it sees, else what it saw last. Null
  /// when it knows of nothing.
  Percept? target;

  @override
  void shiftOrigin(Vector3 by) {
    noiseAt?.sub(by);
    for (final p in percepts.values) {
      p.lastAt.sub(by);
    }
  }

  /// Makes it know of [entity], seen at [at], as if it had seen it.
  void tell(Entity entity, Vector3 at) {
    percepts.putIfAbsent(entity, () => Percept._(entity))
      ..awareness = 1
      ..known = true
      ..sinceSeen = 0
      ..lastAt.setFrom(at);
  }

  /// Forgets everything.
  void forget() {
    percepts.clear();
    target = null;
    noiseAt = null;
  }
}

/// Runs every [SensesComponent]: each looks [looksPerSecond] times a second,
/// in turn, with at most [raysPerStep] rays a step between them all, so a
/// crowd's looking costs the same each frame.
class SensesSystem extends System {
  /// Looks through the world's physics, or through [sight].
  SensesSystem({this.looksPerSecond = 5, this.raysPerStep = 48, this.sight});

  /// How often each character looks.
  double looksPerSecond;

  /// Rays all characters may cast in a step; who is left out looks in the
  /// next.
  int raysPerStep;

  /// Whether nothing stands between two places; null asks the world's 3-D
  /// or 2-D physics.
  bool Function(
    World world,
    Entity looker,
    Vector3 eye,
    Vector3 at,
    Entity target,
  )?
  sight;

  /// Rays cast in the last step.
  int get raysUsed => _rays;

  int _rays = 0;
  int _from = 0;
  final List<AiNoiseEvent> _noises = [];
  EventSubscription? _listening;
  final Vector3 _eye = Vector3.zero(), _to = Vector3.zero();
  final Vector3 _faces = Vector3.zero();

  @override
  List<Type> get requiredComponents => const [
    SensesComponent,
    TransformComponent,
  ];

  @override
  int get priority => SystemPriorities.senses;

  @override
  void onRemovedFromWorld() {
    _listening?.cancel();
    _listening = null;
  }

  @override
  void update(double deltaTime) {
    // Events are cleared with a level: listen again after each.
    if (_listening == null || !world.events.hasListeners<AiNoiseEvent>()) {
      _listening = world.events.on<AiNoiseEvent>(_noises.add);
    }
    final all = [
      for (final e in entities)
        if (e.isActive) e,
    ];
    _rays = 0;
    if (all.isEmpty) {
      _noises.clear();
      return;
    }
    if (_noises.isNotEmpty) {
      _hear(all);
      _noises.clear();
    }
    final every = 1 / looksPerSecond;
    if (_from >= all.length) _from = 0;
    var next = -1;
    for (var k = 0; k < all.length; k++) {
      final i = (_from + k) % all.length;
      final entity = all[i];
      final s = entity.getComponent<SensesComponent>()!;
      if (!s._placed) {
        // Spread out over the time between two looks.
        s
          .._placed = true
          .._due = every * ((entity.id * 0.618034) % 1);
      }
      s
        .._due -= deltaTime
        .._since += deltaTime;
      if (s._due > 0) continue;
      if (_rays >= raysPerStep) {
        if (next < 0) next = i;
        continue;
      }
      _look(entity, s, s._since);
      s
        .._due = math.max(s._due + every, 0)
        .._since = 0;
    }
    if (next >= 0) _from = next;
  }

  void _hear(List<Entity> all) {
    for (final entity in all) {
      final s = entity.getComponent<SensesComponent>()!;
      if (s.hearing <= 0) continue;
      final at = entity.getComponent<TransformComponent>()!.position;
      for (final n in _noises) {
        if (identical(n.by, entity)) continue;
        final reach = n.reach * s.hearing;
        if (at.distanceToSquared(n.at) > reach * reach) continue;
        final known = s.percepts[n.by];
        if (known != null && known.known) {
          // No news, but where that is now.
          if (!known.seen) known.lastAt.setFrom(n.at);
          continue;
        }
        (s.noiseAt ??= Vector3.zero()).setFrom(n.at);
        entity.getComponent<BehaviorTreeComponent>()?.blackboard['noiseAt'] =
            n.at;
      }
    }
  }

  void _look(Entity entity, SensesComponent s, double dt) {
    final t = entity.getComponent<TransformComponent>()!;
    final deep = world.sceneMode == SceneMode.threeD;
    _eye.setValues(t.position.x, t.position.y - s.eyeHeight, t.position.z);
    world.context.ai.moverOf(world, entity).directionOf(world, entity, _faces);
    for (final p in s.percepts.values) {
      p
        ..seen = false
        ..sinceSeen += dt;
    }
    for (final target in world.allTagged(s.looksFor)) {
      if (identical(target, entity) || _isDead(target)) continue;
      final at = target.getComponent<TransformComponent>()?.position;
      if (at == null) continue;
      final dx = at.x - t.position.x;
      final dy = at.y - t.position.y;
      final dz = at.z - t.position.z;
      final far = math.sqrt(dx * dx + dy * dy + dz * dz);
      var p = s.percepts[target];
      if (far > s.sightRange) continue;
      if (!(p?.known ?? false) && s.sightAngle < 360) {
        final along = deep
            ? dx * _faces.x + dz * _faces.z
            : dx * _faces.x + dy * _faces.y;
        final flat = deep ? math.sqrt(dx * dx + dz * dz) : far;
        if (flat > math.max(s.closeRange, 1e-3) &&
            along / flat < math.cos(s.sightAngle / 2 * math.pi / 180)) {
          continue;
        }
      }
      _to.setValues(at.x, at.y - s.targetHeight, at.z);
      if (!_clear(entity, target)) continue;
      p ??= s.percepts[target] = Percept._(target);
      final near = far / math.max(s.sightRange, 1e-6);
      final time = s.noticeTime * (1 / 3 + near * 2 / 3);
      p
        ..seen = true
        ..awareness = time <= 0 ? 1 : math.min(1, p.awareness + dt / time);
      if (p.awareness >= 1) {
        p
          ..sinceSeen = 0
          ..lastAt.setFrom(at);
        final news = !p.known;
        p.known = true;
        if (news) world.events.fire(AiNoticedEvent(entity, target));
        _share(entity, target, at);
      }
    }
    s.percepts.removeWhere((target, p) {
      if (!target.isAlive || _isDead(target)) return true;
      if (p.known) {
        if (p.sinceSeen <= s.memory) return false;
        // It was there: still wary for a while.
        p
          ..known = false
          ..awareness = 0.5;
        world.events.fire(AiNoticedEvent(entity, target, lost: true));
      } else if (!p.seen) {
        p.awareness -= dt * 0.15;
      }
      return p.awareness <= 0;
    });
    _choose(entity, s, t.position);
  }

  static bool _isDead(Entity target) =>
      target.getComponent<HealthComponent>()?.isDead ?? false;

  /// Puts what [entity] goes after on its blackboard.
  void _choose(Entity entity, SensesComponent s, Vector3 at) {
    Percept? best;
    var worth = double.infinity;
    for (final p in s.percepts.values) {
      if (!p.known) continue;
      // What it sees comes first, the nearest of it; then what it saw last.
      final own = p.seen ? at.distanceTo(p.lastAt) : 1e6 + p.sinceSeen;
      if (own < worth) {
        worth = own;
        best = p;
      }
    }
    s.target = best;
    final board = entity.getComponent<BehaviorTreeComponent>()?.blackboard;
    if (board == null) return;
    board['target'] = best?.target;
    board['targetSeen'] = best?.seen;
    if (best != null) board['targetAt'] = best.lastAt;
  }

  /// Tells [entity]'s squad where [target] is.
  void _share(Entity entity, Entity target, Vector3 at) {
    final own = entity.getComponent<SquadComponent>();
    if (own == null || own.shareRange <= 0) return;
    final from = entity.getComponent<TransformComponent>()!.position;
    for (final mate in world.context.ai.squads.membersOf(world, own.squad)) {
      if (identical(mate, entity) || identical(mate, target)) continue;
      final senses = mate.getComponent<SensesComponent>();
      final place = mate.getComponent<TransformComponent>()?.position;
      if (senses == null || place == null) continue;
      if (place.distanceTo(from) > own.shareRange) continue;
      senses.tell(target, at);
    }
  }

  bool _clear(Entity entity, Entity target) {
    _rays++;
    final own = sight;
    if (own != null) return own(world, entity, _eye, _to, target);
    if (world.sceneMode == SceneMode.threeD) {
      final met = world.context.physics3DAccess?.firstBetween(
        world,
        _eye,
        _to,
        ignore: entity,
      );
      return met == null || _partOf(met, target);
    }
    final physics = world.getSystem<Physics2DSystem>();
    if (physics == null) return true;
    final way = Offset(_to.x - _eye.x, _to.y - _eye.y);
    if (way.distance < 1e-3) return true;
    final hit = physics.queries.raycast(
      Offset(_eye.x, _eye.y),
      way,
      maxDistance: way.distance,
      ignore: entity,
    );
    return hit == null || _partOf(hit.entity, target);
  }

  /// Whether [entity] is [target] or below it: a hand, a held gun.
  bool _partOf(Entity? entity, Entity target) {
    var at = entity;
    while (at != null) {
      if (identical(at, target)) return true;
      final parent = at.getComponent<ParentComponent>()?.parentId;
      at = parent == null ? null : world.getEntity(parent);
    }
    return false;
  }
}
