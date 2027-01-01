/// IK on a 3-D model's skeleton, one job per component (Unity's Animation
/// Rigging): a limb reaching a goal, a chain following one, a head looking
/// at something, feet on uneven ground.
library;

import '../../../ecs/ecs.dart';

/// How a [ChainIK3DComponent] solves.
enum ChainIK3DSolver {
  /// FABRIK: positions pulled to the target and back; smooth and quick.
  fabrik,

  /// Cyclic coordinate descent: each joint turned in turn, tip first.
  ccd,
}

/// A limb of two bones reaching a goal: an arm's hand to a ledge, a leg's
/// foot to a step. On the model's entity, or a child of it (whose own
/// place can be the goal).
///
/// [bone] is the limb's tip — a humanoid bone (`leftHand`), found through
/// the model's rig, or a node's name — and the two above it bend. [target]
/// is where it reaches, [pole] where its middle joint points (a knee
/// forward, an elbow back).
class TwoBoneIK3DComponent extends Component {
  /// A limb ending at [bone] reaching [target].
  TwoBoneIK3DComponent({
    this.bone = '',
    this.target = const EntityTarget.self(),
    this.pole = EntityTarget.none,
    this.weight = 1,
    this.weightParam = '',
    this.rotationWeight = 0,
    this.order = 0,
  });

  /// The limb's tip: a humanoid bone or a node's name.
  String bone;

  /// What it reaches for: the entity's place.
  EntityTarget target;

  /// What its middle joint points toward; none for the way it bends now.
  EntityTarget pole;

  /// How much of the reach shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from each step; empty for
  /// [weight].
  String weightParam;

  /// How much the tip turns as the target does, 0–1: a hand on a handle.
  ///
  /// At 1 the tip's bone takes the frame a model hung on the target is
  /// drawn with: the target's turn in the world, in the model's own (glTF)
  /// axes. A target that is not turned, on a model that is not, leaves the
  /// bone's axes square with the model's. A target with a
  /// `Socket3DComponent` on a node takes that node's frame: author a node
  /// where the hand goes, turned as the hand's bone should be, and the
  /// hand matches it.
  double rotationWeight;

  /// Lower runs first among a model's IK.
  int order;
}

/// A chain of bones following a goal: a tail, a tentacle, a spine.
class ChainIK3DComponent extends Component {
  /// The chain from [rootBone] down to [tipBone] reaching [target].
  ChainIK3DComponent({
    this.rootBone = '',
    this.tipBone = '',
    this.target = const EntityTarget.self(),
    this.solver = ChainIK3DSolver.fabrik,
    this.iterations = 10,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  });

  /// The chain's first bone (it stays where it is).
  String rootBone;

  /// The chain's last bone: what reaches.
  String tipBone;

  /// What it reaches for.
  EntityTarget target;

  /// How it is solved.
  ChainIK3DSolver solver;

  /// Passes at most.
  int iterations;

  /// How much of the reach shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// Lower runs first among a model's IK.
  int order;
}

/// The head — and the spine and neck, a share each — turned to look at a
/// target, as far as [clampDegrees] from where the clips have it look.
class LookAt3DComponent extends Component {
  /// A look at [target].
  LookAt3DComponent({
    this.target = EntityTarget.none,
    this.bones = const [],
    this.clampDegrees = 70,
    this.maxAngleDegrees = 110,
    this.maxDistance = 0,
    this.smoothing = 0.15,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  });

  /// What it looks at.
  EntityTarget target;

  /// The bones that turn, spine first, head last — humanoid bones or
  /// nodes' names; empty for the humanoid spine, chest, neck and head.
  List<String> bones;

  /// How far from the clips' look it turns at most, in degrees.
  double clampDegrees;

  /// How far round from where the body faces a target may be, in degrees.
  /// Further round (behind it), the look fades out over [smoothing] rather
  /// than turning the head as far as [clampDegrees] lets it over its
  /// shoulder.
  double maxAngleDegrees;

  /// How near a target must be to be looked at, metres; 0 for any
  /// distance. Further away, the look fades out over [smoothing].
  double maxDistance;

  /// Seconds it takes to turn to a new target (0: at once).
  double smoothing;

  /// How much of the look shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// Lower runs first among a model's IK.
  int order;
}

/// Feet on uneven ground: each foot lowered or raised to what is under it
/// (a step, a slope), the hips lowered so the lower foot still reaches,
/// each foot tilted to the ground. Probes the physics world (3-D physics
/// must be in the game); the model's humanoid legs are found through its
/// rig.
class FootPlacement3DComponent extends Component {
  /// Feet placed on the ground.
  FootPlacement3DComponent({
    this.probeUp = 0.5,
    this.probeDown = 0.75,
    this.maxPelvisDrop = 0.4,
    this.alignToGround = true,
    this.maxTilt = 30,
    this.smoothing = 0.08,
    this.weight = 1,
    this.weightParam = '',
    this.order = 0,
  });

  /// How far above a foot the ground is looked for, metres.
  double probeUp;

  /// How far below a foot it is looked for, metres.
  double probeDown;

  /// How far the hips go down at most, metres.
  double maxPelvisDrop;

  /// Whether a foot tilts to the ground under it.
  bool alignToGround;

  /// How far a foot tilts at most, degrees.
  double maxTilt;

  /// Seconds a foot takes to settle on new ground.
  double smoothing;

  /// How much of it shows, 0–1.
  double weight;

  /// An animator parameter (0–1) to read [weight] from; empty for [weight].
  String weightParam;

  /// Lower runs first among a model's IK.
  int order;
}
