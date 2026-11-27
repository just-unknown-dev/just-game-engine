/// Finding entities by where they are, in 3-D.
library;

import 'package:just_dart/just_dart.dart';
import 'package:just_graphics_engine/renderer.dart' show AabbTree;

import '../../../ecs/ecs.dart';

/// A [SpatialIndex] in 3-D: a bounding volume hierarchy of every entity's
/// box ([AabbTree]), kept up to date by [sync] — an entity is put in when
/// first seen, moved only when its box leaves the slightly larger one kept
/// for it, taken out when it is no longer given — so finding what is near
/// costs about the logarithm of how many there are, not their number.
///
/// Beyond a box ([query]): what is within a sphere ([querySphere]) or a
/// frustum ([queryFrustum]), what a ray meets first ([raycast]), and the
/// nearest ([nearest]). Answers are exact to each entity's box.
class AabbTreeSpatialIndex implements SpatialIndex {
  /// An empty index keeping each box [margin] metres wider for moves.
  AabbTreeSpatialIndex({double margin = 0.25}) : tree = AabbTree<Entity>(margin: margin);

  /// The tree underneath.
  final AabbTree<Entity> tree;

  final Map<Entity, _Leaf> _leaves = Map.identity();
  int _stamp = 0;
  final Aabb3 _box = Aabb3();

  /// Entities held.
  int get length => _leaves.length;

  /// [entity]'s box as last given, or null when it is not held.
  Aabb3? boundsOf(Entity entity) => _leaves[entity]?.box;

  @override
  void sync(
    Iterable<Entity> entities,
    void Function(Entity entity, Aabb3 out) boundsOf,
  ) {
    final stamp = ++_stamp;
    for (final e in entities) {
      boundsOf(e, _box);
      final ok = !_box.isEmpty &&
          _box.min.x.isFinite &&
          _box.min.y.isFinite &&
          _box.min.z.isFinite &&
          _box.max.x.isFinite &&
          _box.max.y.isFinite &&
          _box.max.z.isFinite;
      final leaf = _leaves[e];
      if (!ok) {
        if (leaf != null) {
          tree.remove(leaf.proxy);
          _leaves.remove(e);
        }
        continue;
      }
      if (leaf == null) {
        _leaves[e] = _Leaf(tree.insert(_box, e), Aabb3.copy(_box), stamp);
      } else {
        leaf.stamp = stamp;
        if (!_same(leaf.box, _box)) {
          leaf.box.setFrom(_box);
          tree.move(leaf.proxy, _box);
        }
      }
    }
    if (_leaves.isNotEmpty) {
      _leaves.removeWhere((e, leaf) {
        if (leaf.stamp == stamp) return false;
        tree.remove(leaf.proxy);
        return true;
      });
    }
  }

  /// Puts in, moves or takes out one entity: [box] its bounds, or null to
  /// take it out. For an index kept by hand rather than by [sync].
  void update(Entity entity, Aabb3? box) {
    final leaf = _leaves[entity];
    if (box == null || box.isEmpty) {
      if (leaf != null) {
        tree.remove(leaf.proxy);
        _leaves.remove(entity);
      }
      return;
    }
    if (leaf == null) {
      _leaves[entity] = _Leaf(tree.insert(box, entity), Aabb3.copy(box), _stamp);
    } else if (!_same(leaf.box, box)) {
      leaf.box.setFrom(box);
      tree.move(leaf.proxy, box);
    }
  }

  @override
  void query(Aabb3 region, List<Entity> out) {
    if (region.isEmpty) return;
    tree.queryBox(region, (e, _) {
      final b = _leaves[e]!.box;
      if (b.min.x <= region.max.x &&
          b.max.x >= region.min.x &&
          b.min.y <= region.max.y &&
          b.max.y >= region.min.y &&
          b.min.z <= region.max.z &&
          b.max.z >= region.min.z) {
        out.add(e);
      }
    });
  }

  /// Adds to [out] every entity whose box comes within [radius] of
  /// [centre].
  void querySphere(Vector3 centre, double radius, List<Entity> out) {
    final r2 = radius * radius;
    tree.querySphere(centre, radius, (e, _) {
      if (_distance2(_leaves[e]!.box, centre) <= r2) out.add(e);
    });
  }

  /// Adds to [out] every entity whose box may be inside [frustum].
  void queryFrustum(Frustum frustum, List<Entity> out) {
    tree.queryFrustum(frustum, (e, _, inside) {
      if (inside || frustum.intersectsAabb(_leaves[e]!.box)) out.add(e);
    });
  }

  /// The first entity along [ray] within [maxDistance] and how far: by
  /// its box, or, with [hit], as [hit] says (its distance along the ray, or
  /// null for a miss) for each entity whose box the ray enters, nearest box
  /// first. [where] skips entities it says no to.
  (Entity, double)? raycast(
    Ray3D ray, {
    double maxDistance = double.infinity,
    double? Function(Entity entity, double enter)? hit,
    bool Function(Entity entity)? where,
  }) => tree.raycast(ray, (e, _) {
    if (where != null && !where(e)) return null;
    final enter = _enter(_leaves[e]!.box, ray);
    if (enter == null || enter > maxDistance) return null;
    return hit == null ? enter : hit(e, enter);
  }, maxDistance: maxDistance);

  /// The [count] entities whose boxes are nearest [point], nearest first,
  /// into [out] (cleared); none further than [maxDistance].
  void nearest(Vector3 point, int count, List<Entity> out, {double maxDistance = double.infinity}) {
    out.clear();
    if (count <= 0 || _leaves.isEmpty) return;
    // the tree's kept boxes are a little larger: ask for a few more, then
    // order by the true boxes
    final candidates = <Entity>[];
    tree.nearest(point, count + 8, candidates, maxDistance: maxDistance + tree.margin);
    candidates.sort((a, b) => _distance2(_leaves[a]!.box, point).compareTo(_distance2(_leaves[b]!.box, point)));
    final limit = maxDistance * maxDistance;
    for (final e in candidates) {
      if (out.length == count) break;
      if (_distance2(_leaves[e]!.box, point) > limit) break;
      out.add(e);
    }
  }

  /// Takes every entity out.
  void clear() {
    tree.clear();
    _leaves.clear();
  }

  static bool _same(Aabb3 a, Aabb3 b) =>
      a.min.x == b.min.x &&
      a.min.y == b.min.y &&
      a.min.z == b.min.z &&
      a.max.x == b.max.x &&
      a.max.y == b.max.y &&
      a.max.z == b.max.z;

  static double _distance2(Aabb3 b, Vector3 p) {
    double gap(double v, double lo, double hi) => v < lo ? lo - v : (v > hi ? v - hi : 0);
    final x = gap(p.x, b.min.x, b.max.x), y = gap(p.y, b.min.y, b.max.y), z = gap(p.z, b.min.z, b.max.z);
    return x * x + y * y + z * z;
  }

  /// Where [ray] enters [b] (0 when it starts inside), or null.
  static double? _enter(Aabb3 b, Ray3D ray) {
    var t0 = 0.0, t1 = double.infinity;
    for (var k = 0; k < 3; k++) {
      final o = k == 0 ? ray.origin.x : (k == 1 ? ray.origin.y : ray.origin.z);
      final d = k == 0 ? ray.direction.x : (k == 1 ? ray.direction.y : ray.direction.z);
      final lo = k == 0 ? b.min.x : (k == 1 ? b.min.y : b.min.z);
      final hi = k == 0 ? b.max.x : (k == 1 ? b.max.y : b.max.z);
      if (d.abs() < 1e-12) {
        if (o < lo || o > hi) return null;
        continue;
      }
      var a = (lo - o) / d, c = (hi - o) / d;
      if (a > c) (a, c) = (c, a);
      if (a > t0) t0 = a;
      if (c < t1) t1 = c;
      if (t0 > t1) return null;
    }
    return t0;
  }
}

final class _Leaf {
  _Leaf(this.proxy, this.box, this.stamp);

  final int proxy;
  final Aabb3 box;
  int stamp;
}
