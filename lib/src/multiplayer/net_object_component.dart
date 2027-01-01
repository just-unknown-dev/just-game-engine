/// The part of an entity that every player sees.
library;

import '../ecs/ecs.dart';

/// Marks an entity as one that is in every player's world. `NetSystem`
/// puts it on those it makes (`NetSystem.spawn`) and those the level has on
/// every device (`NetSystem.share`); a game reads it to know whose an
/// entity is.
class NetObjectComponent extends Component {
  /// For `NetSystem`, which gives each its [id].
  NetObjectComponent({
    required this.id,
    this.kind = '',
    this.owner = 0,
    this.stays = false,
  });

  /// The same on every device.
  final int id;

  /// What it was made as: the name of its spawner, or for one the level has,
  /// the name it is shared by.
  final String kind;

  /// The player it belongs to, by ID; the host's is 0, and so is that of
  /// what belongs to nobody. The owner's input moves it.
  final int owner;

  /// Whether it stays when its owner leaves.
  final bool stays;

  /// How many times it was put somewhere else at once.
  int jumps = 0;

  /// On the host: it was put somewhere else at once (a new round, a
  /// teleporter), so the others don't show it gliding there.
  void jumped() => jumps = (jumps + 1) & 255;
}
