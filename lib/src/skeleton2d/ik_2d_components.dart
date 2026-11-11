/// IK on a 2-D skeleton from gameplay: one component a job — a limb
/// reaching an entity, a chain following one, bones looking at one, feet
/// on the ground — the twins of the 3-D `TwoBoneIK3DComponent` and kin.
/// On the entity with the `Skeleton2DComponent`, or one below it.
library;

import '../ecs/ecs.dart';

/// A limb — the bone [bone] and its parent — bending to put [bone]'s tip
/// on [target]: a hand on a lever, a foot on a pedal. On the entity with
/// the `Skeleton2DComponent`; runs after the clips and the file's own IK.
class TwoBoneIK2DComponent extends Component {
  /// The limb ending at [bone] reaching [target].
  TwoBoneIK2DComponent({
    this.bone = '',
    this.target = const EntityTarget.self(),
    this.bendPositive = true,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  });

  /// The limb's last bone, by name: its tip reaches.
  String bone;

  /// What it reaches for: that entity's place (the holder's own by
  /// default — a goal entity below the skeleton, moved by the game).
  EntityTarget target;

  /// Which way the joint bends (clockwise on screen when true).
  bool bendPositive;

  /// How much of the reach shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from each step; empty for
  /// [weight].
  String weightParam;

  /// Lower runs first among a skeleton's IK.
  int order;
}

/// A chain of bones — [rootBone] down to [tipBone] — following [target]: a
/// tail, a tentacle, a whip. Solved by turning each bone in turn (CCD).
class ChainIK2DComponent extends Component {
  /// The chain from [rootBone] down to [tipBone] reaching [target].
  ChainIK2DComponent({
    this.rootBone = '',
    this.tipBone = '',
    this.target = const EntityTarget.self(),
    this.iterations = 10,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  });

  /// The chain's first bone (it stays where it is, and turns).
  String rootBone;

  /// The chain's last bone: its tip reaches.
  String tipBone;

  /// What it reaches for.
  EntityTarget target;

  /// Passes down the chain a step, at most.
  int iterations;

  /// How much of the reach shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// Lower runs first among a skeleton's IK.
  int order;
}

/// Bones turning to look at [target]: a head following the player, a
/// spine and neck sharing the turn (the first bone least, the last most),
/// never more than [clampDegrees] in all.
class LookAt2DComponent extends Component {
  /// [bones] looking at [target].
  LookAt2DComponent({
    List<String>? bones,
    this.target = EntityTarget.none,
    this.clampDegrees = 60,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  }) : bones = bones ?? [];

  /// The bones that turn, spine first, the head last; the last one's x
  /// axis is what points at the target.
  List<String> bones;

  /// What they look at.
  EntityTarget target;

  /// The most they turn in all, degrees.
  double clampDegrees;

  /// How much of the look shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// Lower runs first among a skeleton's IK.
  int order;
}

/// Feet on uneven ground: each foot's leg (the foot bone and its parent)
/// bends so the foot rests on the ground found by a ray down past it, and
/// the [hips] drop (at most [maxDrop]) when a foot must reach lower. Needs
/// 2-D physics: the ray sees the bodies on [layerMask].
class FootPlacement2DComponent extends Component {
  /// [feet] placed on the ground.
  FootPlacement2DComponent({
    List<String>? feet,
    this.hips = '',
    this.probeUp = 20,
    this.probeDown = 40,
    this.footHeight = 0,
    this.maxDrop = 30,
    this.layerMask = 0xFFFF,
    this.bendPositive = false,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  }) : feet = feet ?? [];

  /// The foot bones, by name; each with its parent is a two-bone leg.
  List<String> feet;

  /// The bone moved down when a foot must reach lower; empty for none.
  String hips;

  /// How far above a foot its ray starts, world units.
  double probeUp;

  /// How far below a foot its ray looks, world units.
  double probeDown;

  /// How high above the ground a foot's tip rests, world units.
  double footHeight;

  /// The most the hips drop, world units.
  double maxDrop;

  /// The physics layers the ground is on (bit `n` for layer `n`).
  int layerMask;

  /// Which way the knees bend (clockwise on screen when true).
  bool bendPositive;

  /// How much of the placing shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// Lower runs first among a skeleton's IK.
  int order;
}
