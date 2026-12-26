/// What a level makes as it plays, read while it loads.
library;

import '../ecs/ecs.dart';
import 'prefabs_context.dart';

/// The files a level needs once it plays that nothing in it draws yet: the
/// prefabs its traffic is made from, the people its crowd is drawn as.
final class SceneNeeds {
  /// Prefab files (`*.prefab.json`). Their models and material files are
  /// needed with them.
  final Set<String> prefabs = {};

  /// 3-D model files.
  final Set<String> models = {};

  /// 3-D material files (`*.material.json`).
  final Set<String> materials = {};

  /// Whether nothing is needed.
  bool get isEmpty => prefabs.isEmpty && models.isEmpty && materials.isEmpty;
}

/// What each kind of component goes on to make as its level plays, and
/// what reads it: `context.sceneNeeds`.
///
/// Something that spawns — a level's traffic, its crowd, a wave of enemies —
/// reads its files when it first spawns, a moment after play has begun, and
/// what it spawns turns up late. A component that says here what it will
/// need has it read as the level loads instead: `SceneLoader.loadAsset`
/// waits for it, and so does an editor opening the scene. A kit says so in
/// its extension:
///
/// ```dart
/// context.sceneNeeds.register<WaveComponent>((wave, needs) {
///   needs.prefabs.addAll(wave.enemies);
/// });
/// ```
///
/// For a level made in code, call [loadFor] once it is made. What a level
/// needs stays loaded with it when `Engine.releaseUnused` lets go of the
/// rest.
final class SceneNeedsRegistry {
  SceneNeedsRegistry._(this._context);

  final EngineContext _context;
  final Map<Type, void Function(Component component, SceneNeeds needs)> _of =
      {};
  final Map<String, Future<void> Function(SceneNeeds needs)> _readers = {};

  /// A component of type [T] needs what [tell] adds. Called for each one in
  /// a level; the last call for a type counts.
  void register<T extends Component>(
    void Function(T component, SceneNeeds needs) tell,
  ) => _of[T] = (component, needs) => tell(component as T, needs);

  /// [read] reads its share of what a level needs, once its prefabs are
  /// read: 3-D graphics its models. One for each [id].
  void addReader(String id, Future<void> Function(SceneNeeds needs) read) =>
      _readers[id] = read;

  /// Takes out the reader [id].
  void removeReader(String id) => _readers.remove(id);

  /// What [components] need.
  SceneNeeds of(Iterable<Component> components) {
    final needs = SceneNeeds();
    if (_of.isEmpty) return needs;
    for (final component in components) {
      _of[component.runtimeType]?.call(component, needs);
    }
    return needs;
  }

  /// What the level in [world] needs, switched-off entities' included.
  SceneNeeds ofWorld(World world) {
    final needs = SceneNeeds();
    for (final MapEntry(key: type, value: tell) in _of.entries) {
      for (final archetype in world.queryArchetypes([type])) {
        final column = archetype.getColumn(type)!;
        for (var row = 0; row < archetype.length; row++) {
          tell(column[row], needs);
        }
      }
    }
    return needs;
  }

  /// Reads what [needs] holds. A file that cannot be read is passed over:
  /// whoever uses it says so.
  Future<void> load(SceneNeeds needs) async {
    if (needs.isEmpty) return;
    await _context.prefabLibrary.loadAll(needs.prefabs);
    await Future.wait([
      for (final read in List.of(_readers.values)) read(needs),
    ]);
  }

  /// Reads what the level in [world] needs ([ofWorld]): for one made in
  /// code, or whose components changed since it loaded.
  Future<void> loadFor(World world) => load(ofWorld(world));
}

/// What levels need as they play, on an engine's [EngineContext].
extension ContextSceneNeeds on EngineContext {
  /// What each kind of component goes on to make, read as a level loads;
  /// see [SceneNeedsRegistry].
  SceneNeedsRegistry get sceneNeeds =>
      slot(SceneNeedsRegistry, () => SceneNeedsRegistry._(this));
}
