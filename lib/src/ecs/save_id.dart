part of 'world.dart';

/// Names its entity for good, so a saved game finds it again: an entity's
/// own [Entity.id] is another number each time a level loads.
///
/// An entity with one is part of the level's saved state: what its
/// components hold is kept when the game is saved and put back when it is
/// loaded, a destroyed one stays destroyed, and one made while the game ran
/// is made again. Everything else comes back as the level's file has it.
///
/// Give things the player changes one (a door, a crate, a picked-up key,
/// the player), and leave walls and trees without.
class SaveIdComponent extends Component {
  /// Names its entity [id]; the entity's own name when that is empty.
  SaveIdComponent({this.id = '', this.whole = false});

  /// A new ID nothing else has, for an entity made while the game runs.
  SaveIdComponent.unique({this.whole = true}) : id = _unique();

  /// The name, one of a kind in the level. Empty: the entity's name.
  String id;

  /// Whether what is under the entity is saved with it, though it has no
  /// IDs of its own: it is made anew, children and all, when the game is
  /// loaded. For something built while the game runs, which no level file
  /// has.
  bool whole;

  static String _unique() {
    final random = Random();
    const signs = '0123456789abcdefghijklmnopqrstuvwxyz';
    return [
      for (var i = 0; i < 16; i++) signs[random.nextInt(signs.length)],
    ].join();
  }

  @override
  String toString() => 'SaveId($id${whole ? ', whole' : ''})';
}

/// A component with something to keep in a saved game that its definition
/// does not save with a scene: how much of a lifetime is left, that a
/// checkpoint was reached.
abstract interface class SavesState {
  /// What to keep, as JSON values; null for nothing.
  Map<String, dynamic>? saveState();

  /// Puts back what [saveState] gave.
  void restoreState(Map<String, dynamic> state);
}

/// Something with a part of its own in a saved game: an inventory, a
/// quest log. A system of the engine's world that implements it is saved
/// without being asked; add anything else to `SaveGames.parts`.
abstract interface class SavePart {
  /// What its part is called, one of a kind.
  String get saveName;

  /// What to keep, as JSON values; null for nothing.
  Object? saveState();

  /// Puts back what [saveState] gave; null when the saved game has none.
  void restoreState(Object? state);
}

/// A world's entities by their save IDs ([SaveIdComponent]), and those that
/// were destroyed: `World.saveIds`.
final class SaveIds {
  SaveIds._(this._world);

  final World _world;
  final Set<String> _destroyed = {};
  Map<String, Entity> _byId = const {};
  int _version = -1;
  bool _unloading = false;

  /// The IDs of what was in the world and was destroyed since it was last
  /// cleared.
  late final Set<String> destroyed = UnmodifiableSetView(_destroyed);

  /// [entity]'s ID, or null when it has none: no [SaveIdComponent], or an
  /// empty one on an entity without a name.
  String? idOf(Entity entity) =>
      _idOf(entity, entity.getComponent<SaveIdComponent>());

  static String? _idOf(Entity entity, SaveIdComponent? component) {
    if (component == null) return null;
    if (component.id.isNotEmpty) return component.id;
    final name = entity.name;
    return name == null || name.isEmpty ? null : name;
  }

  /// The entity whose ID is [id], switched off or not, or null.
  Entity? find(String id) {
    final found = _index()[id];
    // Renamed since the index was made.
    if (found == null || idOf(found) != id) {
      _version = -1;
      return _index()[id];
    }
    return found;
  }

  /// Every entity with an ID, by it. Of two with one ID the older counts,
  /// and a message says so.
  Map<String, Entity> get entities {
    _version = -1;
    return UnmodifiableMapView(_index(tell: true));
  }

  Map<String, Entity> _index({bool tell = false}) {
    final version = _world.structureVersion;
    if (_version == version) return _byId;
    _version = version;
    final byId = <String, Entity>{};
    for (final archetype in _world.queryArchetypes(const [SaveIdComponent])) {
      final ids = archetype.getColumn(SaveIdComponent)!;
      for (var row = 0; row < ids.length; row++) {
        final entity = archetype.entityAt(row);
        final id = _idOf(entity, ids[row] as SaveIdComponent);
        if (id == null) continue;
        final other = byId[id];
        if (other == null) {
          byId[id] = entity;
          continue;
        }
        if (tell) {
          debugPrint(
            'SaveIds: two entities have the save ID "$id"; only the first is '
            'saved. Give each its own.',
          );
        }
        if (entity.id < other.id) byId[id] = entity;
      }
    }
    return _byId = byId;
  }

  /// Counts [id] as destroyed: a saved game being put back says so.
  @internal
  void markDestroyed(String id) => _destroyed.add(id);

  /// Runs [body], which takes entities out of the world without destroying
  /// what they stand for: a streamed cell going, a level put back as saved.
  T unloading<T>(T Function() body) {
    final before = _unloading;
    _unloading = true;
    try {
      return body();
    } finally {
      _unloading = before;
    }
  }

  void _added(Entity entity, SaveIdComponent component) {
    if (_destroyed.isEmpty) return;
    final id = _idOf(entity, component);
    if (id != null) _destroyed.remove(id);
  }

  void _gone(Entity entity, SaveIdComponent component) {
    if (_unloading) return;
    final id = _idOf(entity, component);
    if (id != null) _destroyed.add(id);
  }

  void _clear() {
    _destroyed.clear();
    _version = -1;
  }
}
