/// Well-known system execution priorities.
///
/// Systems with **higher** priority values run **earlier** in the frame.
/// Use these constants when constructing or registering systems so the
/// update order is explicit and discoverable in one place.
///
/// The order per frame, from the constants below: the floating origin (120), streaming (112), level maps (110), map
/// collision (108), parallax (105), input (100), the senses (97) and
/// behaviour trees (96) of characters, player control (95),
/// moving platforms (92), physics (90), movement (80), animation (70),
/// effects (65), gameplay (60, then genre rules 59, dialogue 59 and
/// checkpoints 58), the hierarchy (50), particles (48), the camera (45),
/// rendering (40), post-processing (35), boundaries (30), debug drawing (10)
/// and audio (−10). Systems with equal priorities run in the order they
/// were added.
library;

/// Named priority constants for [System.priority].
abstract final class SystemPriorities {
  /// The floating origin — the world shifted back near (0, 0, 0) first, so
  /// the whole frame sees it there.
  static const int floatingOrigin = 120;

  /// Streaming — a streamed level's cells made and removed around its
  /// sources, before anything simulates what they hold.
  static const int streaming = 112;

  /// Level maps — loaded, and their layers kept current for drawing.
  static const int levelMap = 110;

  /// Map collision — bodies built from map layers' tiles, after
  /// [levelMap] has
  /// loaded the map and before [physics] steps.
  static const int mapCollision = 108;

  /// Parallax backgrounds — rendered just after level maps, before input.
  static const int parallax = 105;

  /// Input processing — must run before any simulation systems.
  static const int input = 100;

  /// Multiplayer — what the others did, and the player's own character moved
  /// by the input just read, before the simulation goes on from there.
  static const int multiplayer = 99;

  /// The world outdoors — the time of day, the weather and the water moved
  /// on, before anything floats or is lit by them.
  static const int outdoors = 98;

  /// Senses — what each character sees and hears, for [ai] to go by.
  static const int senses = 97;

  /// Behaviour trees — characters decide, before their movement reads where
  /// they want to go.
  static const int ai = 96;

  /// Character control — reads input, writes velocity.
  ///
  /// Sits between [input] and [physics] deliberately: a jump pressed this
  /// frame must reach this frame's simulation step, not the next one, or the
  /// controls feel a frame behind at every press.
  static const int playerControl = 95;

  /// Root motion — moves 3-D characters by how far their clips' root bone
  /// travelled in the last animation update.
  ///
  /// After [playerControl], so a character moved by its clips is moved by
  /// them rather than by its controller's velocity, and before [physics],
  /// so this frame's step carries it.
  static const int rootMotion = 94;

  /// Physics (broad-phase + narrow-phase + resolution).
  static const int physics = 90;

  /// Moving platforms — steers kinematic bodies along their paths.
  ///
  /// Just above [physics] so the platform's velocity for this frame is set
  /// before the step that carries its riders along.
  static const int movingPlatform = 92;

  /// Movement — applies velocity to transform.
  static const int movement = 80;

  /// Animation state advance.
  static const int animation = 70;

  /// What changes 3-D models' poses after their clips — IK, spring bones:
  /// after [animation], so a step's goals, weights, ground and swings are
  /// taken for the clocks it moved.
  static const int poseModifiers = 69;

  /// 2-D skeletons posed (their clips, or what the animator says) and
  /// their sockets placed: after [animation], before what draws.
  static const int skeleton2D = 67;

  /// Deterministic property effects (Move, Scale, Shake, …).
  ///
  /// Runs after animation so sprite-driven positions are settled before
  /// effects apply their deltas, and before gameplay so logic sees the
  /// final positions for this frame.
  static const int effects = 65;

  /// Gameplay logic (health, lifetime, scoring, …).
  static const int gameplay = 60;

  /// Genre rules layered on top of [gameplay] — hazards, pickups, goals,
  /// destructible geometry, kill planes. Just below [gameplay] so health
  /// changes it causes are seen by [checkpoint] in the same frame.
  ///
  /// This is the slot a genre package (`just_platformer_kit` and friends)
  /// runs its rule system in.
  static const int genreRules = 59;

  /// Checkpoint / respawn — runs just after gameplay so the checkpoint can
  /// react to player state (e.g. health reaching zero) within the same frame.
  static const int checkpoint = 58;

  /// Missions: whether what there is to do was done — just after
  /// [checkpoint], so a player put back by one has not died.
  static const int missions = 57;

  /// The way the map shows, after [missions] said where to.
  static const int worldMap = 56;

  /// Parent–child hierarchy propagation.
  static const int hierarchy = 50;

  /// Particle emitter update — advances [ParticleEmitter.update] for all
  /// [ParticleEmitterComponent] entities.
  ///
  /// Runs after [hierarchy] (50) so parent-propagated positions are settled,
  /// and before [render] (40) so particles are current when drawn.
  static const int particles = 48;

  /// Rendering ECS entities.
  static const int render = 40;

  /// The camera brain — picks and blends virtual cameras once everything
  /// has moved for the frame, so a shot frames where its target *is*.
  static const int camera = 45;

  /// Fullscreen post-process shader passes — runs after [render] to apply
  /// screen-space effects (bloom, chromatic aberration, vignette, …).
  /// Lower priority value = later execution in the ECS update loop means
  /// [PostProcessSystem.update] runs after [RenderSystem.render], which is
  /// the correct order: passes are synced with [RenderingEngine] after the
  /// scene is queued for rendering.
  static const int postProcess = 35;

  /// Boundary enforcement (wrap / clamp / bounce / destroy).
  static const int boundary = 30;

  /// Debug / diagnostics / engine-stats overlays.
  static const int debug = 10;

  /// Audio — runs late so world transforms are up to date.
  static const int audio = -10;

  /// Narrative / Dialogue — updates NPC interactability and auto-advance
  /// timers.  Runs just after [gameplay] so quest/inventory state is settled
  /// before proximity is checked.
  static const int dialogue = gameplay - 1;
}
