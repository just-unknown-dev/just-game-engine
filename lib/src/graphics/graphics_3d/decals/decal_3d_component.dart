import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Matrix4, Vector3;

import '../../../ecs/ecs.dart';
import 'decal_cutter.dart';
import 'decals_3d.dart';

/// Lays a decal (`*.decal.json`) on whatever lies ahead of its entity —
/// along the entity's forward (+Z), within [reach] — as a projector would:
/// a road arrow, a poster, a stain, a puddle. Its up is the entity's up. It
/// stays while the component does, and is laid again when the entity moves
/// or turns.
///
/// Bullet holes and other marks of the moment are better laid from game
/// code: `world.context.decals3D?.place(path, at: hit.point, normal: …)`.
class Decal3DComponent extends Component implements ShiftsWithOrigin {
  /// Lays [decal].
  Decal3DComponent({
    this.decal = '',
    this.scale = 1,
    this.reach = 0.5,
    this.visible = true,
  });

  /// The decal file it lays.
  String decal;

  /// Its size: 1 as its file says (times the entity's own scale).
  double scale;

  /// How far ahead of the entity it reaches, metres: what lies within it
  /// is laid on.
  double reach;

  /// Whether it is laid at all.
  bool visible;

  /// What it laid, while its entity is in a world with 3-D decals.
  Decal3D? get laid => _laid;
  Decal3D? _laid;
  final Matrix4 _laidAt = Matrix4.zero();

  /// The world moved back by [by]: where it was laid moved with it (its
  /// decal did too), so it is not cut again.
  @override
  void shiftOrigin(Vector3 by) {
    final m = _laidAt.storage;
    m[12] -= by.x;
    m[13] -= by.y;
    m[14] -= by.z;
  }
  String _laidPath = '';
  double _laidScale = -1;
  double _laidReach = -1;
}

/// Ages the 3-D decals each step ([Decals3D.step]) and keeps every
/// [Decal3DComponent]'s decal laid where its entity is.
///
/// `Graphics3D` adds it; it reads the world's [ContextDecals3D.decals3D].
class Decals3DSystem extends System {
  /// Runs [decals].
  Decals3DSystem(this.decals);

  /// What it runs.
  final Decals3D decals;

  final Map<Decal3DComponent, Entity> _known = Map.identity();
  final Matrix4 _matrix = Matrix4.identity();
  World? _world;

  @override
  int get priority => SystemPriorities.particles;

  @override
  List<Type> get requiredComponents => const [Decal3DComponent];

  @override
  void update(double deltaTime) {
    if (!identical(world, _world)) {
      // Another world: what the last one laid goes (not what was placed
      // before the first step).
      if (_world != null) {
        decals.clear();
        _known.clear();
      }
      _world = world;
    }
    decals.world = world;
    _follow();
    decals.step(deltaTime);
  }

  void _follow() {
    final seen = <Decal3DComponent>{};
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Decal3DComponent,
    ])) {
      final transforms = archetype.getColumn(TransformComponent)!;
      final components = archetype.getColumn(Decal3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final c = components[row] as Decal3DComponent;
        final entity = archetype.entityAt(row);
        seen.add(c);
        _known[c] = entity;
        final show =
            c.visible && c.decal.isNotEmpty && entity.isActiveInHierarchy;
        if (!show) {
          _take(c);
          continue;
        }
        final t = transforms[row] as TransformComponent;
        t.localToWorldInto(_matrix);
        final laid = c._laid;
        if (laid != null &&
            laid.isAlive &&
            c._laidPath == c.decal &&
            c._laidScale == c.scale &&
            c._laidReach == c.reach &&
            _same(c._laidAt, _matrix)) {
          continue;
        }
        _take(c);
        c._laid = _lay(c, _matrix, t.scale.x);
        c
          .._laidPath = c.decal
          .._laidScale = c.scale
          .._laidReach = c.reach
          .._laidAt.setFrom(_matrix);
      }
    }
    final gone = [
      for (final c in _known.keys)
        if (!seen.contains(c)) c,
    ];
    for (final c in gone) {
      _take(c);
      _known.remove(c);
    }
  }

  Decal3D _lay(Decal3DComponent c, Matrix4 m, double entityScale) {
    final s = m.storage;
    // Projected along its forward (+Z): it faces back against it, its box
    // reaching from the entity to [reach] ahead.
    final normal = Vector3(-s[8], -s[9], -s[10])..normalize();
    final reach = math.max(1e-3, c.reach);
    final at = Vector3(s[12], s[13], s[14]) - normal * (reach / 2);
    // Its turn: where its own right lies against a decal's unturned axes.
    final plain = DecalBox.facing(at, normal, 1, 1, 1, 0);
    final rx = s[0], ry = s[1], rz = s[2];
    final across =
        rx * plain.right.$1 + ry * plain.right.$2 + rz * plain.right.$3;
    final along = rx * plain.up.$1 + ry * plain.up.$2 + rz * plain.up.$3;
    return decals.place(
      c.decal,
      at: at,
      normal: normal,
      turn: math.atan2(along, across),
      scale: c.scale * entityScale.abs(),
      depth: reach,
      permanent: true,
    );
  }

  void _take(Decal3DComponent c) {
    final laid = c._laid;
    if (laid != null) decals.remove(laid);
    c._laid = null;
  }

  static bool _same(Matrix4 a, Matrix4 b) {
    final x = a.storage, y = b.storage;
    for (var i = 0; i < 16; i++) {
      if ((x[i] - y[i]).abs() > 1e-6) return false;
    }
    return true;
  }
}

/// An engine's 3-D decals, on its [EngineContext].
extension ContextDecals3D on EngineContext {
  /// What lays and draws 3-D decals; null without `Graphics3D`.
  Decals3D? get decals3D => slot(_key, _Decals.new).decals;

  set decals3D(Decals3D? decals) => slot(_key, _Decals.new).decals = decals;
}

final class _Decals {
  Decals3D? decals;
}

final Object _key = Object();
