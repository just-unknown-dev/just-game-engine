/// Characters that act together: who takes turns, who tells whom.
library;

import '../ecs/ecs.dart';

/// Puts an AI character in a squad: its members share what they notice and
/// take turns attacking ([AiSquads]).
class SquadComponent extends Component {
  /// A member of [squad].
  SquadComponent({this.squad = 'squad', this.shareRange = 30});

  /// The squad's name.
  String squad;

  /// How far off its mates may be to learn what it notices, in the world's
  /// units; 0 for not at all.
  double shareRange;
}

final class _Tokens {
  /// Who holds one.
  final Set<Entity> held = {};

  /// Who asks: since when, and when it last did, in the world's updates.
  final Map<Entity, (int, int)> asking = {};

  /// Who may not have one before this update.
  final Map<Entity, int> resting = {};
}

/// Tokens a squad shares, so that only so many of it do something at once:
/// two shoot while the rest move, one speaks while the rest are quiet.
///
/// Whoever has waited longest is next. Behaviour trees use them with the
/// Token decorator; game code can too.
final class AiSquads {
  static const int _stepsPerSecond = 60;

  /// How long an asker counts without asking again: a tree far away ticks
  /// about once a second.
  static const int _patience = 2 * _stepsPerSecond;

  final Expando<Map<(String, String), _Tokens>> _worlds = Expando();

  /// The squad [entity] is in; empty for none.
  String squadOf(Entity entity) =>
      entity.getComponent<SquadComponent>()?.squad ?? '';

  /// The active members of [squad].
  Iterable<Entity> membersOf(World world, String squad) => world
      .query(const [SquadComponent])
      .where((e) => e.isActive && squadOf(e) == squad);

  _Tokens _of(World world, Entity entity, String name) =>
      (_worlds[world] ??= {}).putIfAbsent((squadOf(entity), name), _Tokens.new);

  /// Whether [entity] may have the token [name] of its squad now, [most] of
  /// which are out at once. Asking puts it in the queue.
  bool mayTake(World world, Entity entity, String name, {int most = 1}) {
    final tokens = _of(world, entity, name);
    final now = world.updateCount;
    tokens.held.removeWhere((e) => !e.isAlive);
    if (tokens.held.contains(entity)) return true;
    if (now < (tokens.resting[entity] ?? 0)) return false;
    tokens.asking.removeWhere(
      (e, asked) => !e.isAlive || now - asked.$2 > _patience,
    );
    final since = tokens.asking[entity]?.$1 ?? now;
    tokens.asking[entity] = (since, now);
    final free = most - tokens.held.length;
    if (free <= 0) return false;
    var before = 0;
    for (final MapEntry(key: other, value: (from, _))
        in tokens.asking.entries) {
      if (identical(other, entity)) continue;
      if (from < since || (from == since && other.id < entity.id)) before++;
    }
    return before < free;
  }

  /// Gives [entity] the token [name].
  void take(World world, Entity entity, String name) {
    final tokens = _of(world, entity, name);
    tokens.asking.remove(entity);
    tokens.resting.remove(entity);
    tokens.held.add(entity);
  }

  /// Takes it back; [entity] may not have it again for [rest] seconds.
  void giveBack(World world, Entity entity, String name, {double rest = 0}) {
    final tokens = _of(world, entity, name);
    if (!tokens.held.remove(entity) || rest <= 0) return;
    tokens.resting[entity] =
        world.updateCount + (rest * _stepsPerSecond).round();
  }

  /// Whether [entity] holds the token [name].
  bool holds(World world, Entity entity, String name) =>
      _of(world, entity, name).held.contains(entity);

  /// Who holds the token [name] of [squad].
  Set<Entity> holders(World world, String squad, String name) => {
    ...?_worlds[world]?[(squad, name)]?.held,
  };

  /// Forgets every token of [world].
  void clear(World world) => _worlds[world] = null;
}
