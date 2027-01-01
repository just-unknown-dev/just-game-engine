import 'package:just_dart/just_dart.dart' show Aabb3, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show AnimatorRootMotionMode, BoneMaskFile, RigFile;
import 'package:meta/meta.dart' show internal;

import '../../ecs/ecs.dart';
import 'skeleton/pose_modifier_3d.dart' show PoseModifierStack3D;

// The 3-D model components: models, their animations and sockets. Plain
// data with no GPU imports, so scenes that hold them load everywhere, the
// web included (where they simply draw nothing). Lights are in lighting/,
// material overrides in materials/, shapes in shapes/.

/// Which of a frame's passes draws a [ModelComponent].
enum Model3DLayer {
  /// The world, through the camera's lens.
  world,

  /// First-person hands and what they hold: drawn over the world, through
  /// a lens of their own (`Graphics3DSceneRenderer.viewmodelFieldOfView`),
  /// so they never sink into a wall and keep their shape whatever the
  /// camera's field of view. Lit and shadowed by the world where they are;
  /// they cast no shadows.
  viewmodel,
}

/// Draws a 3-D model (glTF 2.0, `.glb` or `.gltf`) at its entity's
/// transform. The model's own +Y-up axes are turned into the engine's.
class ModelComponent extends Component {
  /// A model loaded from the asset at [model].
  ModelComponent({
    this.model = '',
    Map<String, String>? materials,
    this.castShadows = true,
    this.visible = true,
    this.layer = Model3DLayer.world,
    this.shadowOnly = false,
  }) : materials = materials ?? {};

  /// Asset path, for example `assets/models/crate.glb`. Empty draws nothing.
  String model;

  /// Material files (`*.material.json`) drawn instead of the model's own
  /// materials: by a material's name, by `#` and its index (`#0`), or `*`
  /// for every one. Empty draws the model as it is.
  Map<String, String> materials;

  /// Whether it casts shadows (where shadows are on).
  bool castShadows;

  /// Whether it is drawn.
  bool visible;

  /// Which pass draws it: the world's, or first-person hands' over it.
  Model3DLayer layer;

  /// Whether only its shadow is drawn (when it [castShadows]): a
  /// first-person body seen by its shadow alone.
  bool shadowOnly;

  /// The loaded model's bounds in the entity's own space (engine axes), or
  /// empty until it has loaded. Runtime only, never saved.
  final Aabb3 bounds = Aabb3();
}

/// Plays the animations (glTF clips) of the entity's [ModelComponent].
///
/// Saved, as authored: which [clip] plays, how fast, whether it loops,
/// whether it plays, and how long a change of clip fades. What plays at run
/// time is kept apart from that and never saved — [playingClip],
/// [playingSpeed], [playingLoop], [isPlaying], with the playback position —
/// so an editor that runs the game's systems while a scene is edited saves
/// the scene as it was authored. Call [play] to change clip, or [playBlend]
/// for several clips at once (a blend tree's motions, kept in step); the old
/// one fades out over [crossfade] seconds. [release] goes back to what was
/// authored. An animator graph drives it through `SkeletalAnimationTarget`.
class AnimationPlayerComponent extends Component {
  /// A player starting [clip].
  AnimationPlayerComponent({
    this.clip = '',
    this.speed = 1.0,
    this.loop = true,
    this.playing = true,
    this.crossfade = 0.2,
  });

  /// The clip's name in the model, as authored: what plays until [play] or
  /// [playBlend] says otherwise; empty shows the rest pose. What plays now
  /// is [playingClip].
  String clip;

  /// Playback rate as authored: 1 is as made, negative plays backwards.
  /// The rate now is [playingSpeed].
  double speed;

  /// Whether the clip starts again at its end (else it holds the last
  /// pose), as authored. Whether it does now is [playingLoop].
  bool loop;

  /// Whether time moves, as authored. Whether it moves now is [isPlaying].
  bool playing;

  /// Seconds a change of clip blends over.
  double crossfade;

  String? _clipNow;
  double? _speedNow;
  bool? _loopNow;
  bool? _playingNow;

  /// The clip playing (runtime): what [play] or [playBlend] chose — while a
  /// blend plays ([blendClips]), the first of them — else [clip].
  String get playingClip => _clipNow ?? clip;

  /// The rate playing (runtime): what was set here at run time, else
  /// [speed].
  double get playingSpeed => _speedNow ?? speed;
  set playingSpeed(double value) => _speedNow = value;

  /// Whether what plays loops (runtime): what was set here at run time,
  /// else [loop].
  bool get playingLoop => _loopNow ?? loop;
  set playingLoop(bool value) => _loopNow = value;

  /// Whether time moves (runtime): [play] and [playBlend] start it; else
  /// [playing].
  bool get isPlaying => _playingNow ?? playing;
  set isPlaying(bool value) => _playingNow = value;

  /// Whether something at run time has taken over from what was authored:
  /// a clip or a blend played, a speed, a looping or a pause set.
  bool get isDriven =>
      _clipNow != null ||
      _speedNow != null ||
      _loopNow != null ||
      _playingNow != null ||
      isBlending;

  double _time = 0;
  double _phase = 0;

  // Started (made, or by [play], [playBlend] or [release]) and not yet
  // placed: one played backwards starts at its end, which the animation
  // system knows only once the model has loaded.
  bool _startPending = true;

  /// Seconds into [playingClip] (runtime). Setting it puts what plays
  /// there, even a clip just started backwards.
  double get time => _time;
  set time(double value) {
    _time = value;
    _startPending = false;
  }

  /// [time] at the previous update, for drawing between updates (runtime).
  double previousTime = 0;

  /// How many times [playingClip] (or the blend) has looped since it
  /// started, in the way it plays: a clip played backwards counts up too
  /// (runtime).
  int cycles = 0;

  /// [playingClip]'s length in seconds, once its model has loaded
  /// (runtime).
  double duration = 0;

  /// The clips of the blend playing, or empty for [playingClip] alone
  /// (runtime).
  List<String> blendClips = const [];

  /// Each of [blendClips]' weight; they sum to 1 (runtime).
  List<double> blendWeights = const [];

  /// Each of [blendClips]' own speed (runtime).
  List<double> blendSpeeds = const [];

  /// How far through one cycle the blend is, 0–1: every clip of a blend is
  /// played at the same point of its own length, so a walk and a run keep
  /// their feet in step (runtime). Setting it puts the blend there, even
  /// one just started backwards.
  double get phase => _phase;
  set phase(double value) {
    _phase = value;
    _startPending = false;
  }

  /// [phase] at the previous update (runtime).
  double previousPhase = 0;

  /// The bone whose travel moves the entity — empty for the skeleton's
  /// root — or null when the clips don't move it (runtime): an animator
  /// whose graph has root motion, told to apply it, sets it.
  String? rootMotionBone;

  /// How much of [rootMotionBone]'s travel moves the entity (runtime).
  AnimatorRootMotionMode rootMotionMode = AnimatorRootMotionMode.horizontal;

  /// How far [rootMotionBone] travelled in the last update, in the model's
  /// space (glTF's axes, +Y up) — along the ground only, unless
  /// [rootMotionMode] is full — and so out of the pose drawn (runtime).
  /// What root motion moves the entity by; zeroed as it does.
  final Vector3 rootDelta = Vector3.zero();

  /// Seconds the update [rootDelta] covers; 0 once it is used (runtime).
  double rootDeltaSeconds = 0;

  /// Steps that change the pose after its clips and layers — IK, a
  /// look-at, foot placement — run every time it is sampled; null for none
  /// (runtime: what sets them up keeps them, a scene saves none).
  PoseModifierStack3D? modifiers;

  /// The model's rig: which of its nodes are which humanoid bones, for
  /// masks by body part (runtime: an animator sets it from the rig file
  /// beside the model). Null for none.
  RigFile? rig;

  /// The bone mask file at a path, once read — and null while it is not,
  /// after asking for it (runtime: an animator sets it). What a layer
  /// naming a mask file (`AnimatorMask.asset`) is masked by.
  BoneMaskFile? Function(String path)? boneMaskOf;

  /// The clip fading out, or empty (runtime).
  String fadingFrom = '';

  /// Seconds into [fadingFrom] (runtime).
  double fadingFromTime = 0;

  /// The blend fading out, when a blend was playing (runtime).
  List<String> fadingFromBlend = const [];

  /// Its weights (runtime).
  List<double> fadingFromWeights = const [];

  /// Its phase (runtime).
  double fadingFromPhase = 0;

  /// Its clips' own speeds (runtime).
  List<double> fadingFromSpeeds = const [];

  /// The rate what fades out plays at: [playingSpeed] as it began to fade,
  /// or 0 when it was paused (runtime).
  double fadingFromSpeed = 1;

  /// Whether what fades out loops, as [playingLoop] said when it began to
  /// fade; otherwise it holds at its end (runtime).
  bool fadingFromLoop = true;

  /// How far the fade has gone: 1 when only what plays now shows (runtime).
  double fade = 1;

  /// Whether a blend is playing.
  bool get isBlending => blendClips.isNotEmpty;

  /// Plays [name] from its start — its end when [playingSpeed] is negative
  /// — fading from what played over [fade] seconds ([crossfade] when null;
  /// 0 cuts). Asking for the clip already playing does nothing unless
  /// [restart]. The authored [clip] stays as it is.
  ///
  /// What fades out goes on as it played — at its [playingSpeed], looping
  /// or holding at its end as [playingLoop] said — so set those for the new
  /// clip after this call, not before.
  void play(String name, {double? fade, bool restart = false}) {
    if (name == playingClip && !isBlending && !restart) {
      _playingNow = true;
      return;
    }
    _fadeFromNow(fade ?? crossfade);
    _clipNow = name;
    blendClips = const [];
    blendWeights = const [];
    blendSpeeds = const [];
    _restart();
    _playingNow = true;
  }

  // From the start: placed for its direction before it first moves.
  void _restart() {
    _phase = 0;
    previousPhase = 0;
    _time = 0;
    previousTime = 0;
    cycles = 0;
    _startPending = true;
  }

  /// Whether what plays was started ([play], [playBlend], [release]) and
  /// has not been placed at its start yet ([placeStart]).
  @internal
  bool get startPending => _startPending;

  /// Puts what was just started at its start for the way it plays, now
  /// that its [length] (seconds; a blend's cycle) is known: its end when
  /// [playingSpeed] is negative, so a clip played backwards plays from its
  /// end to its start. Does nothing when nothing waits to be placed, or
  /// [length] is not known yet. The animation system calls it before it
  /// moves time on.
  @internal
  void placeStart(double length) {
    if (!_startPending || length <= 0) return;
    _startPending = false;
    final at = startAt;
    startAt = 0;
    if (playingSpeed >= 0) {
      if (at <= 0) return;
      if (isBlending) _phase = previousPhase = at;
      _time = previousTime = at * length;
      return;
    }
    // Backwards: from its end, or from the same share short of it.
    final from = at > 0 ? 1 - at : 1.0;
    if (isBlending) _phase = previousPhase = from;
    _time = previousTime = from * length;
  }

  /// Where what was just started starts, 0–1 of the way through (from its
  /// end, played backwards): an animator transition's offset. Used once,
  /// when it is placed (runtime).
  double startAt = 0;

  /// Layers over what plays, bottom first: what an animator graph's upper
  /// layers play (runtime). Each moves the bones its mask lets it, by its
  /// weight, replacing or adding to what is under it.
  final List<AnimationLayerPlayback> layers = [];

  /// Plays [clips] together, weighted by [weights] (see [setBlendWeights])
  /// and kept in step, fading from what played over [fade] seconds.
  ///
  /// [speeds] are each clip's own rate (1 when null). One cycle lasts the
  /// clips' lengths over their speeds, weighted; a clip listed twice, at
  /// two speeds, plays at their speeds' weighted mean.
  void playBlend(
    List<String> clips,
    List<double> weights, {
    List<double>? speeds,
    double? fade,
  }) {
    assert(clips.length == weights.length, 'one weight per clip');
    _fadeFromNow(fade ?? crossfade);
    _clipNow = clips.isEmpty ? '' : clips.first;
    blendClips = List.of(clips);
    blendWeights = List.of(weights);
    blendSpeeds = speeds == null
        ? List.filled(clips.length, 1.0)
        : List.of(speeds);
    _restart();
    _playingNow = true;
  }

  /// Lets go of everything set at run time — the clip or blend played, the
  /// speed, the looping, a pause — and plays what was authored from its
  /// start, fading from what played over [fade] seconds ([crossfade] when
  /// null; 0 cuts). What an animator or a timeline does when it lets go of
  /// the model.
  void release({double? fade}) {
    if (!isDriven) return;
    _fadeFromNow(fade ?? crossfade);
    _clipNow = null;
    _speedNow = null;
    _loopNow = null;
    _playingNow = null;
    blendClips = const [];
    blendWeights = const [];
    blendSpeeds = const [];
    rootMotionBone = null;
    rootDelta.setZero();
    rootDeltaSeconds = 0;
    _restart();
  }

  /// Changes the playing blend's weights, every update as its parameters
  /// move; ignored when no blend plays or the count differs.
  void setBlendWeights(List<double> weights) {
    if (weights.length != blendClips.length) return;
    blendWeights = List.of(weights);
  }

  void _fadeFromNow(double seconds) {
    final showing = isBlending || playingClip.isNotEmpty;
    // A fade cut short: what showed was the old fade's mix, so that is what
    // fades out — what faded out then, held where it was, under what was
    // fading in, by how far that had come.
    if (showing && seconds > 0 && isFading) {
      fadingUnder = fadingFrom;
      fadingUnderTime = fadingFromTime;
      fadingUnderBlend = fadingFromBlend;
      fadingUnderWeights = fadingFromWeights;
      fadingUnderSpeeds = fadingFromSpeeds;
      fadingUnderPhase = fadingFromPhase;
      fadingUnderFade = fade;
    } else {
      fadingUnder = '';
      fadingUnderBlend = const [];
      fadingUnderFade = 1;
    }
    if (showing && seconds > 0) {
      fadingFrom = isBlending ? '' : playingClip;
      fadingFromTime = time;
      fadingFromBlend = isBlending ? blendClips : const [];
      fadingFromWeights = isBlending ? blendWeights : const [];
      fadingFromSpeeds = isBlending ? blendSpeeds : const [];
      fadingFromPhase = phase;
      fadingFromSpeed = isPlaying ? playingSpeed : 0;
      fadingFromLoop = playingLoop;
      fade = 0;
    } else {
      fadingFrom = '';
      fadingFromBlend = const [];
      fade = 1;
    }
    _fadeSeconds = seconds;
  }

  double _fadeSeconds = 0.2;

  /// The length of the fade under way, seconds (runtime).
  double get fadeSeconds => _fadeSeconds;

  /// Whether something is fading out.
  bool get isFading =>
      fade < 1 && (fadingFrom.isNotEmpty || fadingFromBlend.isNotEmpty);

  /// When a fade was cut short: the clip that fade faded out, held where it
  /// was, under [fadingFrom] (runtime). Empty for none, or a blend.
  String fadingUnder = '';

  /// Seconds into [fadingUnder] where it is held (runtime).
  double fadingUnderTime = 0;

  /// The blend held under [fadingFrom], when what faded out then was one
  /// (runtime).
  List<String> fadingUnderBlend = const [];

  /// [fadingUnderBlend]'s weights (runtime).
  List<double> fadingUnderWeights = const [];

  /// [fadingUnderBlend]'s speeds (runtime).
  List<double> fadingUnderSpeeds = const [];

  /// [fadingUnderBlend]'s phase, where it is held (runtime).
  double fadingUnderPhase = 0;

  /// How much of [fadingFrom] shows over what is held under it: the cut
  /// fade's progress; 1 when nothing is held (runtime).
  double fadingUnderFade = 1;

  /// Whether something is held under what fades out.
  bool get hasFadingUnder =>
      fadingUnderFade < 1 &&
      (fadingUnder.isNotEmpty || fadingUnderBlend.isNotEmpty);
}

/// One layer of an [AnimationPlayerComponent] over what it plays: its own
/// clip or blend ([player], never on an entity), how much of it shows, and
/// how. All runtime: an animator graph's upper layer, played.
final class AnimationLayerPlayback {
  /// A layer called [name], showing nothing yet.
  AnimationLayerPlayback(this.name);

  /// The graph layer's name.
  final String name;

  /// What it plays, clocked as a player on an entity is.
  final AnimationPlayerComponent player = AnimationPlayerComponent(
    crossfade: 0,
  );

  /// How much of it shows, 0–1: the graph layer's weight.
  double weight = 0;

  /// Whether its pose is added to what is under it (less its clips' first
  /// frames) rather than replacing it.
  bool additive = false;

  /// The bones it moves, by node name; empty for all.
  List<String> bones = const [];

  /// Whether each of [bones] brings every bone under it.
  bool recursive = true;

  /// The bone mask file it moves through, in place of [bones]; null for
  /// none.
  BoneMaskFile? maskFile;

  /// Whether the mask file it names is still being read: until it is, the
  /// layer shows nothing (rather than every bone).
  bool maskPending = false;

  /// Whether it blends rotations in the model's space (its mask says so):
  /// what it moves keeps the way its clip faces it in the model, whatever
  /// the bones under it do.
  bool meshSpace = false;

  /// How present it is, 0–1, rising and falling over [presenceSeconds] as
  /// its state plays something or nothing; shown as [weight] times this.
  double presence = 0;

  /// Where [presence] goes: 1 while it plays something, 0 while not.
  double presenceTarget = 0;

  /// How long [presence] takes to get there.
  double presenceSeconds = 0;

  /// How much of it shows now.
  double get shown => weight * presence;

  /// Moves [presence] on by [dt].
  void advancePresence(double dt) {
    if (presence == presenceTarget) return;
    if (presenceSeconds <= 0) {
      presence = presenceTarget;
      return;
    }
    final step = dt / presenceSeconds;
    presence = presence < presenceTarget
        ? (presence + step).clamp(0.0, presenceTarget)
        : (presence - step).clamp(presenceTarget, 1.0);
  }
}

/// Pins its entity to a node of its parent's model — a joint, for a sword
/// in a hand or a hat on a head. The entity must be a child (it has a
/// `ParentComponent`) of an entity with a [ModelComponent]; each update it
/// is moved to that node, keeping its own scale.
class Socket3DComponent extends Component {
  /// A socket on the node called [node].
  Socket3DComponent({this.node = ''});

  /// The node's name in the parent's model.
  String node;
}
