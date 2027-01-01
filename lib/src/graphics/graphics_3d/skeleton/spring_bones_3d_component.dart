/// Spring bones on a 3-D model: hair, tails and cloth that swing.
library;

import '../../../ecs/ecs.dart';

/// Runs a model's spring bones — the runs of bones its rig names
/// (`RigFile.springs`: hair, a tail, a cape's edge) — so they swing as the
/// model moves: pulled back toward where the clips put them, by gravity,
/// and kept out of the rig's colliders (VRM's spring bones).
///
/// Goes on the model's entity. The swing steps with the game's fixed step
/// and is drawn between steps, so it moves the same at any frame rate.
class SpringBones3DComponent extends Component {
  /// The model's springs swinging.
  SpringBones3DComponent({
    this.springs = const [],
    this.weight = 1,
    this.weightParam = '',
    this.gravityScale = 1,
    this.resetDistance = 1,
  });

  /// The rig's springs that swing, by name; empty for all of them.
  List<String> springs;

  /// How much of the swing shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// How hard gravity pulls, times each spring's own.
  double gravityScale;

  /// How far the model may move in one step, metres, before the springs
  /// start again from where the clips put them — a teleport, not a swing.
  double resetDistance;
}
