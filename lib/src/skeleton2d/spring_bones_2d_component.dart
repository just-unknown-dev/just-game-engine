/// Springy bones on a 2-D skeleton.
library;

import '../ecs/ecs.dart';

/// Bones that swing, spring back and fall behind as the skeleton moves:
/// hair, ears, a belly, a tail. Each chain starts at a bone of [chains] and
/// runs down its only child to the end. Runs last, after IK.
class SpringBones2DComponent extends Component {
  /// Springs down [chains].
  SpringBones2DComponent({
    List<String>? chains,
    this.stiffness = 0.5,
    this.drag = 0.4,
    this.gravity = 0,
    this.resetDistance = 200,
    this.weight = 1,
  }) : chains = chains ?? [];

  /// Each chain's first bone, by name.
  List<String> chains;

  /// How strongly a bone springs back to where the clips put it, 0–1.
  double stiffness;

  /// How much of its swing a bone loses a step, 0–1.
  double drag;

  /// How much it hangs down, world units a second squared (down on screen).
  double gravity;

  /// A move this far in one step (a teleport, a respawn) starts the springs
  /// over where the clips put them, world units.
  double resetDistance;

  /// How much of the swing shows, 0–1.
  double weight;
}
