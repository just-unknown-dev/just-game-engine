/// How one entity's model or shape is drawn at a distance.
library;

import '../../ecs/ecs.dart';

/// How a model changes level, for one entity.
enum LodTransitionMode {
  /// As its model says (its import settings).
  model,

  /// A short screen-door fade between levels.
  crossFade,

  /// An instant switch.
  pop,
}

/// Levels of detail for one entity's model (or shape), beside its
/// `ModelComponent` (or shape): how it changes level, when it is not drawn,
/// its shadow at a distance, and how often a far character's pose is worked
/// out.
///
/// A model whose import settings build levels of detail uses them without
/// this component; this changes how, for one entity. The levels are picked
/// by how big the model looks on screen ([screenSize], [level]).
class Lod3DComponent extends Component {
  /// Levels picked as the model says, drawn wherever it is in view, its
  /// pose worked out every frame.
  Lod3DComponent({
    this.bias = 1,
    this.forceLevel = -1,
    this.transition = LodTransitionMode.model,
    this.cullScreenSize = -1,
    this.drawDistance = 0,
    this.shadowDistance = 0,
    this.shadowLevelOffset = 1,
    this.animationLod = false,
    this.fullRateScreenSize = 0.2,
    this.halfRateScreenSize = 0.08,
    this.modifierScreenSize = 0.06,
    this.animateOffscreen = false,
    this.hlod = true,
  });

  /// Multiplies how big the model looks before its level is picked: 2 keeps
  /// detail twice as far (a hero), 0.5 halves it (a crowd).
  double bias;

  /// Draws the model at this level; -1 picks by size.
  int forceLevel;

  /// How it changes level.
  LodTransitionMode transition;

  /// Below this screen size it is not drawn; -1 as its model says, 0 never.
  double cullScreenSize;

  /// Whether HLOD may merge it into its cell's proxy (a still shape or
  /// model): off keeps it drawn as it is from any distance.
  bool hlod;

  /// Beyond this many metres from the camera it is not drawn; 0 for no
  /// limit.
  double drawDistance;

  /// Beyond this many metres it casts no shadow; 0 for no limit.
  double shadowDistance;

  /// How many levels coarser its shadow is drawn (0: as the model).
  int shadowLevelOffset;

  /// Whether its pose is worked out less often when it looks small, and not
  /// at all off screen ([animateOffscreen] keeps that): what a crowd of far
  /// characters costs. Its clips keep time; a far one moves in steps.
  bool animationLod;

  /// At this screen size and above, its pose is worked out every frame;
  /// above [halfRateScreenSize] every second frame; smaller, every fourth.
  double fullRateScreenSize;
  double halfRateScreenSize;

  /// Below this screen size its pose's modifiers (IK, look-at, foot
  /// placement, spring bones) are left out: too small to see.
  double modifierScreenSize;

  /// Whether its pose is still worked out while it is off screen (its shadow
  /// in view, a socket someone reads).
  bool animateOffscreen;

  // ── Run time: what the renderer last saw (not saved) ──

  /// The level its model was last drawn at.
  int level = 0;

  /// How big it last looked: its bounding sphere's diameter as a share of
  /// the view's height.
  double screenSize = 1;

  /// Whether any of it was in view in the last frame drawn.
  bool inView = true;

  /// Whether it was not drawn (too small or too far).
  bool culled = false;

  /// Whether its pose is worked out this time: frame (or step) [tick] of a
  /// counter that goes up by one each time; [phase] spreads entities over
  /// the frames.
  bool samplesAt(int tick, int phase) {
    if (!animationLod) return true;
    if (!inView && !animateOffscreen) return (tick + phase) % 16 == 0;
    final every = screenSize >= fullRateScreenSize
        ? 1
        : screenSize >= halfRateScreenSize
        ? 2
        : 4;
    return every == 1 || (tick + phase) % every == 0;
  }

  /// Whether its pose's modifiers run.
  bool get modifiersOn => !animationLod || screenSize >= modifierScreenSize;
}
