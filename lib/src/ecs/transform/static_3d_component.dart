import 'package:meta/meta.dart' show internal;

import '../world.dart';

/// Says that its entity stays where it is and as it is: a building, a tree,
/// a rock, a stretch of road. What a level is built of.
///
/// The engine then stops looking whether it moved or changed. A 3-D scene of
/// tens of thousands of such entities costs a frame what is in view, not
/// what there is; its bodies cost a physics step nothing while nothing is
/// near them.
///
/// Changed all the same — its transform, its shape's sizes or colour, its
/// model, a setting of another component on it — it is drawn (and collided
/// with) as it was until [touch] is called. Adding, removing or replacing
/// one of its components, switching it on or off and destroying it need no
/// call: the world sees those itself. Something that moves again and again
/// should not have this component at all; take it off, and the entity is
/// followed as any other.
///
/// Only its own entity: a child of it needs one of its own.
class Static3DComponent extends Component {
  /// The entity stays as it is.
  Static3DComponent();

  World? _world;
  Entity? _entity;

  /// Its entity changed: it is looked at again, once, before the next frame
  /// is drawn and in the next physics step.
  void touch() {
    final entity = _entity;
    if (entity != null) _world?.staticTouches.add(entity);
  }

  /// For the world: whose it is now, or no one's.
  @internal
  void bindEntity(World? world, Entity? entity) {
    _world = world;
    _entity = entity;
  }
}

/// The static entities that were touched ([Static3DComponent.touch]), in
/// order, for whatever keeps something of them: each reads on from where it
/// last got to ([mark]), whatever others read. Only the last [kept] are
/// remembered; whoever is further behind looks at every static entity.
@internal
final class StaticTouches {
  /// Whether every static entity is to be looked at all the time: an editor
  /// is showing the world, where anything may be changed and nobody says
  /// so.
  bool watched = false;

  /// How many are remembered at least.
  static const int kept = 4096;

  final List<Entity> _entities = [];
  int _first = 0;
  int _marked = 0;

  /// How many there have been: where a reader that has seen all of them has
  /// got to.
  int mark() => _marked = _first + _entities.length;

  /// [entity] was touched.
  void add(Entity entity) {
    // Touched twice running (its place, then its colour) with nobody
    // reading in between: once is enough.
    if (_entities.isNotEmpty &&
        identical(_entities.last, entity) &&
        _first + _entities.length > _marked) {
      return;
    }
    if (_entities.length >= 2 * kept) {
      _entities.removeRange(0, _entities.length - kept);
      _first += kept;
    }
    _entities.add(entity);
  }

  /// Gives [visit] every entity touched since a reader had got to [since];
  /// false when some of those are no longer remembered.
  bool forEachSince(int since, void Function(Entity entity) visit) {
    if (since < _first) return false;
    for (var i = since - _first; i < _entities.length; i++) {
      visit(_entities[i]);
    }
    return true;
  }

  /// The world was cleared: none of them is there any more.
  void clear() {
    _first += _entities.length;
    _entities.clear();
  }
}
