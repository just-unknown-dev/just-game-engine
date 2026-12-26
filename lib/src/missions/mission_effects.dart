/// What missions bring about.
library;

import '../ecs/ecs.dart';
import '../persistence/game_variables.dart';
import '../timeline/timeline.dart' show ContextTimeline;
import 'mission_params.dart';
import 'mission_system.dart';

/// Something a mission does as it begins, is done or fails, or as an
/// objective is done.
typedef MissionEffect = void Function(World world, MissionParams params);

/// The kinds of effects an engine knows, by name.
///
/// The engine's: `set` (the game's value `name` becomes `to`), `add` (`by`
/// more of `name`), `signal` (gives the signal `name`: a timeline that
/// listens for it plays), `start` (the mission at `mission` begins), `show`
/// and `hide` (the entity `target`, or those with a `tag`, are switched on
/// or off) and `destroy` (they go).
///
/// ```dart
/// context.missions.effects.add('unlockDoor', (world, params) { … });
/// ```
final class MissionEffects {
  /// With the engine's own.
  MissionEffects() {
    _effects.addAll({
      'set': (world, p) =>
          world.context.variables.set(p.text('name'), p['to'] ?? true),
      'add': (world, p) =>
          world.context.variables.add(p.text('name'), p.number('by', 1)),
      'signal': (world, p) => world.context.signals.emit(p.text('name')),
      'start': (world, p) =>
          world.getSystem<MissionSystem>()?.start(p.text('mission')).ignore(),
      'show': (world, p) => _each(world, p, (e) => e.isActive = true),
      'hide': (world, p) => _each(world, p, (e) => e.isActive = false),
      'destroy': (world, p) => _each(world, p, world.destroyEntity),
    });
  }

  final Map<String, MissionEffect> _effects = {};

  /// The names there are.
  Iterable<String> get names => _effects.keys;

  /// Whether there is one called [type].
  bool has(String type) => _effects.containsKey(type);

  /// Adds one called [type], in place of one of that name.
  void add(String type, MissionEffect effect) => _effects[type] = effect;

  /// Brings about the one called [type]; false when nobody made it.
  bool run(World world, String type, MissionParams params) {
    final effect = _effects[type];
    if (effect == null) return false;
    effect(world, params);
    return true;
  }

  static void _each(
    World world,
    MissionParams p,
    void Function(Entity entity) act,
  ) {
    final name = p.text('target'), tag = p.text('tag');
    final one = name.isEmpty ? null : world.findEntityByName(name);
    final all = [
      ?one,
      if (tag.isNotEmpty)
        for (final e in world.query(const [TagComponent]))
          if (e.getComponent<TagComponent>()!.has(tag)) e,
    ];
    all.forEach(act);
  }
}
