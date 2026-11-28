import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:just_dart/just_dart.dart'
    show Aabb3, Frustum, Matrix4, Matrix4Transforms, Quaternion, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/gpu.dart' show GpuTexture;
import 'package:just_graphics_engine/assets.dart' show Light3DKind;
import 'package:just_graphics_engine/renderer.dart'
    show
        GpuMaterial,
        GpuPrimitive,
        InstanceBatch,
        ParticleDraw3D,
        ParticleQuadFacing,
        ParticleRibbonDraw3D,
        Punctual3DLight,
        Render3DScene,
        Render3DView,
        kBatchInstanceFloats,
        kParticleFloats,
        kRibbonVertexFloats;

import '../../../ecs/ecs.dart';
import 'particle_effects_3d.dart';
import 'particle_meshes_3d.dart';

part 'particle_trails_3d.dart';

/// How much of a particle effect is shown: what a device can afford.
///
/// Effects scale their emission by [emission], skip emitters that need a
/// higher [level] ([ParticleEmitterSpec.minQuality]), and never hold more
/// than [maxParticles] particles at once between them. Particles colliding
/// with the world share [raysPerStep] rays a step; soft particles
/// ([ParticleRenderSpec.softness]) are soft only with [softParticles].
final class ParticleQuality3D {
  /// A quality of [level].
  const ParticleQuality3D({
    required this.level,
    required this.emission,
    required this.maxParticles,
    this.raysPerStep = 32,
    this.softParticles = false,
  });

  /// Lower-end phones, and the web: about a third of the particles.
  static const low = ParticleQuality3D(
    level: ParticleQualityLevel.low,
    emission: 0.35,
    maxParticles: 1500,
    raysPerStep: 12,
  );

  /// Most phones: about two thirds of the particles.
  static const medium = ParticleQuality3D(
    level: ParticleQualityLevel.medium,
    emission: 0.65,
    maxParticles: 4000,
    raysPerStep: 24,
  );

  /// Desktops and consoles: everything, soft particles too.
  static const high = ParticleQuality3D(
    level: ParticleQualityLevel.high,
    emission: 1,
    maxParticles: 12000,
    raysPerStep: 64,
    softParticles: true,
  );

  /// [medium] on Android, iOS and the web, [high] elsewhere.
  static ParticleQuality3D forPlatform() {
    if (kIsWeb) return medium;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => medium,
      _ => high,
    };
  }

  /// The quality called [level].
  static ParticleQuality3D of(ParticleQualityLevel level) => switch (level) {
    ParticleQualityLevel.low => low,
    ParticleQualityLevel.medium => medium,
    ParticleQualityLevel.high => high,
  };

  /// Which emitters are shown: those needing this or less.
  final ParticleQualityLevel level;

  /// How many particles are let out, as a share of what effects ask for.
  final double emission;

  /// The most particles alive at once, every effect together.
  final int maxParticles;

  /// The most rays cast through physics in a step for particles colliding
  /// with the world ([ParticleCollisionMode.world]), every effect together:
  /// one a particle while there are fewer, and shared in turn beyond — each
  /// ray then looking further ahead, to last until its particle's next.
  final int raysPerStep;

  /// Whether particles with a softness fade out before what is behind
  /// them, which costs the renderer a depth pass of its own; off, they have
  /// hard edges.
  final bool softParticles;
}

/// A playing particle effect: what [Particles3D.play] gives back, and what
/// a `ParticleEffect3DComponent` plays.
///
/// Move it ([moveTo]) or have it [follow] an entity; [stop] it, or let a
/// one-shot effect end by itself.
final class ParticleEffectInstance3D {
  ParticleEffectInstance3D._(this._owner, this.path, this.oneShot, int seed)
    : _random = _Random(seed);

  final Particles3D _owner;

  /// The effect file it plays.
  final String path;

  /// Whether it was played once by [Particles3D.play] (kept for the next
  /// play when it ends), rather than kept playing by a component.
  final bool oneShot;

  /// The entity it stays on, or null: its place and turn are read every
  /// step.
  Entity? follow;

  /// How fast it runs: 1 as made, 2 twice as fast, 0 paused.
  double speed = 1;

  /// Its size: 1 as made.
  double get scale => _cur.s;
  set scale(double value) => _cur.s = value;

  ParticleEffect3DData? _data;
  final List<_EmitterRun> _runs = [];
  // Where it is now (moved between steps too), where it was a step ago,
  // and where it was when the last step ended.
  final _Pose _cur = _Pose(), _prev = _Pose(), _last = _Pose();
  final _Random _random;
  double _time = 0;
  double _waited = 0;
  bool _emitting = true;
  bool _finished = false;
  bool _culled = false;
  // The planes particles bounce off, (nx, ny, nz, d) in the world: the
  // surface it was played on, and the ground under it.
  final Float64List _surface = Float64List(4);
  final Float64List _ground = Float64List(4);
  bool _groundKnown = false;
  // Its own velocity over the last step, metres a second.
  double _vx = 0, _vy = 0, _vz = 0;

  /// Seconds it has run.
  double get time => _time;

  /// The world moved back by [by]: where it is and was, the planes its
  /// particles bounce off, and particles (and trails) kept in the world's
  /// space, all moved with it.
  void _shiftOrigin(Vector3 by) {
    for (final pose in [_cur, _prev, _last]) {
      pose
        ..x -= by.x
        ..y -= by.y
        ..z -= by.z;
    }
    void plane(List<double> p, int at) => p[at + 3] -= p[at] * by.x + p[at + 1] * by.y + p[at + 2] * by.z;
    plane(_surface, 0);
    if (_groundKnown) plane(_ground, 0);
    for (final r in _runs) {
      if (r.data.spec.space != ParticleSpace.world) continue;
      final p = r.p;
      for (var i = 0; i < r.count; i++) {
        final o = i * _stride;
        p[o + _px] -= by.x;
        p[o + _py] -= by.y;
        p[o + _pz] -= by.z;
        p[o + _qx] -= by.x;
        p[o + _qy] -= by.y;
        p[o + _qz] -= by.z;
      }
      final planes = r._planes;
      if (planes != null) {
        for (var i = 0; i < r.count; i++) {
          plane(planes, i * 4);
        }
      }
      r._trail?.shiftOrigin(by);
    }
  }

  /// Whether it has ended: stopped and its last particle gone, or a
  /// one-shot played out. An ended effect does nothing more.
  bool get isFinished => _finished;

  /// Whether it is still letting particles out.
  bool get isEmitting => _emitting && !_finished;

  /// Whether its file has been read and it runs.
  bool get isReady => _data != null;

  /// Particles it holds now.
  int get liveParticles {
    var n = 0;
    for (final r in _runs) {
      n += r.count;
    }
    return n;
  }

  /// Whether it has anything to draw: a particle, or a trail fading.
  bool get _showsAnything {
    for (final r in _runs) {
      if (r.count > 0 || (r._trail?.inUse ?? 0) > 0) return true;
    }
    return false;
  }

  /// Its bounds in the world at [pose] into [box] (empty when it has
  /// nothing): what the frustum is tested against.
  void _boundsInto(Aabb3 box, _Pose pose) {
    box.setEmpty();
    for (final r in _runs) {
      if (r._boundsEmpty) continue;
      final b = r._bounds;
      if (r.data.spec.space == ParticleSpace.world) {
        box
          ..addXYZ(b[0], b[1], b[2])
          ..addXYZ(b[3], b[4], b[5]);
        continue;
      }
      // In its own space: the ball round its box, placed.
      final s = pose.s;
      final c = pose.rotate(
        (b[0] + b[3]) * 0.5 * s,
        (b[1] + b[4]) * 0.5 * s,
        (b[2] + b[5]) * 0.5 * s,
      );
      final dx = b[3] - b[0], dy = b[4] - b[1], dz = b[5] - b[2];
      final radius = 0.5 * math.sqrt(dx * dx + dy * dy + dz * dz) * s;
      final x = pose.x + c.$1, y = pose.y + c.$2, z = pose.z + c.$3;
      box
        ..addXYZ(x - radius, y - radius, z - radius)
        ..addXYZ(x + radius, y + radius, z + radius);
    }
  }

  /// Whether the camera is too far for it to be run
  /// ([ParticleEffectFile.cullDistance]).
  bool get isCulled => _culled;

  /// Moves it to [position], turned by [rotation] when given. Particles let
  /// out in the next step start along the way from where it was.
  void moveTo(Vector3 position, [Quaternion? rotation]) {
    _cur
      ..x = position.x
      ..y = position.y
      ..z = position.z;
    if (rotation != null) _cur.setRotation(rotation);
  }

  /// Stops letting particles out; those alive play out (or go at once with
  /// [clear]).
  void stop({bool clear = false}) {
    _emitting = false;
    if (clear) {
      for (final r in _runs) {
        r.count = 0;
        r._trail?.clear();
        r._boundsEmpty = true;
      }
    }
  }

  /// Starts it again from the beginning, where it is.
  void restart() {
    _readFollow();
    _prev.setFrom(_cur);
    _last.setFrom(_cur);
    _finished = false;
    _emitting = true;
    _time = 0;
    _waited = 0;
    _groundKnown = false;
    _vx = _vy = _vz = 0;
    _surfaceFromPose();
    for (final r in _runs) {
      r.reset(_random);
    }
    _prewarm();
  }

  void _start(
    Vector3? at,
    Quaternion? rotation,
    double scale,
    Entity? follow,
    double speed,
  ) {
    this.follow = follow;
    this.speed = speed;
    _cur.reset();
    if (at != null) {
      _cur
        ..x = at.x
        ..y = at.y
        ..z = at.z;
    }
    if (rotation != null) _cur.setRotation(rotation);
    _cur.s = scale;
    _culled = false;
    restart();
  }

  void _surfaceFromPose() {
    // The plane through its origin facing its forward (+Z).
    final f = _cur.rotate(0, 0, 1);
    _surface
      ..[0] = f.$1
      ..[1] = f.$2
      ..[2] = f.$3
      ..[3] = f.$1 * _cur.x + f.$2 * _cur.y + f.$3 * _cur.z;
  }

  void _readFollow() {
    final t = follow?.getComponent<TransformComponent>();
    if (t == null) return;
    _cur
      ..x = t.position.x
      ..y = t.position.y
      ..z = t.position.z;
    final q = _owner._scratchQ;
    t.rotationInto(q);
    _cur.setRotation(q);
  }

  /// Makes its emitters once its file is read; whether it has them.
  ///
  /// When its file changes — read again ([ParticleEffects3D.reload]), or an
  /// editor's unsaved edit ([ParticleEffects3D.preview]) — its emitters are
  /// made again from the new one, starting over; while a file is read again
  /// it keeps what it had.
  bool _ready() {
    final data = _owner.effects.dataOf(path);
    if (data == null || identical(data, _data)) return _data != null;
    _data = data;
    _runs
      ..clear()
      ..addAll([for (final e in data.emitters) _EmitterRun(e)]);
    for (final r in _runs) {
      r.reset(_random);
    }
    _prewarm();
    return true;
  }

  void _prewarm() {
    // Played between steps: the budget is what is left now.
    final owner = _owner;
    var live = 0;
    for (final i in owner._live) {
      live += i.liveParticles;
    }
    owner._budget = math.max(0, owner.quality.maxParticles - live);
    for (final r in _runs) {
      if (!r.data.spec.prewarm || !r.data.spec.loop) continue;
      final steps = (r.data.spec.duration * 30).ceil().clamp(0, 600);
      for (var i = 0; i < steps; i++) {
        r.step(this, 1 / 30);
      }
      // Prewarmed where it stands: no trail from where it isn't.
      r.settle();
    }
  }

  void _step(double dt) {
    if (_finished) return;
    if (!_ready()) {
      _waited += dt;
      // A one-shot whose file is not read in time is not played late.
      if (oneShot && _waited > 0.25) _finished = true;
      return;
    }
    _prev.setFrom(_last);
    _readFollow();
    _last.setFrom(_cur);
    if (_culled) return;
    final run = dt * speed;
    if (run <= 0) return;
    if (dt > 0) {
      _vx = (_cur.x - _prev.x) / dt;
      _vy = (_cur.y - _prev.y) / dt;
      _vz = (_cur.z - _prev.z) / dt;
    }
    _time += run;
    var busy = false;
    for (final r in _runs) {
      r.step(this, run);
      if (r.count > 0 || (!r.doneEmitting && r.shown(_owner))) busy = true;
    }
    final light = _data!.file.light;
    if (light != null && _emitting && _time < light.duration) busy = true;
    // A trail fading out keeps it going.
    final fading = _showsAnything;
    if ((!busy && !fading) || (!_emitting && !fading)) _finished = true;
  }

  /// The ground plane under it, found once.
  Float64List? _groundPlane() {
    if (_groundKnown) return _ground;
    final probe = _owner.groundProbe;
    if (probe == null) return null;
    _groundKnown = true;
    final hit = probe(Vector3(_cur.x, _cur.y - 0.5, _cur.z), 60);
    if (hit == null) {
      // No ground: a plane far below.
      _ground
        ..[0] = 0
        ..[1] = -1
        ..[2] = 0
        ..[3] = -1e9;
      return _ground;
    }
    final n = hit.normal;
    _ground
      ..[0] = n.x
      ..[1] = n.y
      ..[2] = n.z
      ..[3] = n.x * hit.point.x + n.y * hit.point.y + n.z * hit.point.z;
    return _ground;
  }
}

/// The ground under a point, for particles that bounce on it: the first hit
/// straight down (engine +Y) from [from] within [distance] metres.
typedef ParticleGroundProbe3D =
    ({Vector3 point, Vector3 normal})? Function(Vector3 from, double distance);

/// The first thing in the world a ray from [from] along the unit
/// [direction] hits within [distance] metres, on the physics [layers] (one
/// bit each): for particles colliding with the world.
typedef ParticleRaycast3D =
    ({Vector3 point, Vector3 normal})? Function(
      Vector3 from,
      Vector3 direction,
      double distance,
      int layers,
    );

/// Runs and draws 3-D particle effects (`*.particles.json`): those played
/// once from game code ([play]: a shot's flash, a hit's sparks) and those a
/// `ParticleEffect3DComponent` keeps playing ([add]).
///
/// Particles are simulated on the CPU at the fixed step, each a run of
/// floats in its emitter's store (nothing is allocated per particle or per
/// frame), and drawn between steps by the scene renderer, which asks
/// [writeDraws] for them: every particle on the built-in sprites in one
/// instanced call, back to front. A one-shot effect that ends is kept for
/// the next [play] of the same file.
///
/// [quality] scales what is shown to the device; an effect further from the
/// camera than its [ParticleEffectFile.cullDistance] is neither run nor
/// drawn.
final class Particles3D {
  /// Effects read from [effects], at [quality] (the platform's by default).
  Particles3D({required this.effects, ParticleQuality3D? quality})
    : quality = quality ?? ParticleQuality3D.forPlatform();

  /// Where effect files are read.
  final ParticleEffects3D effects;

  /// What is shown.
  ParticleQuality3D quality;

  /// Finds the ground under a point, for [ParticleCollisionMode.ground]; 3-D
  /// physics' when the engine has it (the system sets it each step).
  ParticleGroundProbe3D? groundProbe;

  /// Casts a ray through the world, for [ParticleCollisionMode.world]; 3-D
  /// physics' queries when the engine has them (the system sets it each
  /// step). Without it, such particles collide with nothing.
  ParticleRaycast3D? raycast;

  /// The parts a mesh particle is drawn as ([ParticleRenderSpec.mesh]);
  /// null until its model is loaded, or where nothing is drawn. The engine
  /// sets it ([ParticleMeshes3D.partsOf]).
  List<ParticleMeshPart3D>? Function(ParticleMeshSpec mesh)? meshOf;

  /// A project image as a particle texture ([ParticleRenderSpec.texture]);
  /// null until it is loaded, or where nothing is drawn. The engine sets
  /// it.
  GpuTexture? Function(String path)? textureOf;

  final List<ParticleEffectInstance3D> _live = [];
  final Map<String, List<ParticleEffectInstance3D>> _pool = {};
  int _seed = 0x2545F491;
  int _liveParticles = 0;
  int _budget = 0;
  // World collision: the emitters wanting rays this step (and their
  // effects), where the next step's rays start among them, and the rays the
  // last step cast.
  final List<_EmitterRun> _rayRuns = [];
  final List<ParticleEffectInstance3D> _rayEffects = [];
  int _rayCursor = 0;
  int _raysCast = 0;
  final Vector3 _rayFrom = Vector3.zero();
  final Vector3 _rayDirection = Vector3.zero();
  double _stepSeconds = 1 / 60;
  bool _cameraKnown = false;
  double _cx = 0, _cy = 0, _cz = 0;

  // Scratch the simulation reuses: a turn read from a transform, a new
  // particle's place and heading in its effect's space, the pose it is
  // born at, and a local-space surface (the effect's own z = 0).
  final Quaternion _scratchQ = Quaternion.identity();
  final Float64List _local = Float64List(6);
  final _Pose _spawnPose = _Pose();
  final Float64List _localSurface = Float64List.fromList([0, 0, 1, 0]);

  /// The most ended one-shot effects kept per file for the next [play].
  static const int poolPerEffect = 24;

  /// The world moved back by [by] (its floating origin shifted): every
  /// effect playing moved with it, its particles in the world's space too.
  void shiftOrigin(Vector3 by) {
    for (final i in _live) {
      i._shiftOrigin(by);
    }
  }

  /// Effects playing now.
  int get liveEffects => _live.length;

  /// This step's rays for particles colliding with the world, at most
  /// [ParticleQuality3D.raysPerStep] whatever the number of effects. While
  /// there are fewer such particles than that, each has a ray every step;
  /// beyond, each emitter is owed a share by how many it holds, and the
  /// emitters take what they are owed in turn, from where the last step's
  /// rays ran out. Each ray looks far enough ahead to last until its
  /// particle's next.
  void _castRays(double dt) {
    final runs = _rayRuns, effects = _rayEffects;
    final n = runs.length;
    if (n > 0 && raycast != null) {
      var total = 0;
      for (final r in runs) {
        total += r.count;
      }
      final budget = quality.raysPerStep;
      final every = total <= budget;
      // Steps between a particle's rays.
      final interval = every ? 1 : (total / budget).ceil();
      if (!every) {
        for (final r in runs) {
          final owed = budget * r.count / total;
          r._rayCredit = math.min(r._rayCredit + owed, owed + 1);
        }
      }
      var left = budget;
      final start = _rayCursor % n;
      for (var j = 0; j < n && left > 0; j++) {
        final k = (start + j) % n;
        final r = runs[k];
        if (r.count == 0) continue;
        final owed = every ? r.count : r._rayCredit.floor();
        if (owed <= 0) continue;
        final cast = math.min(owed, left);
        r._castRays(effects[k], dt, cast, interval);
        left -= cast;
        if (!every) r._rayCredit -= cast;
        if (left == 0) _rayCursor = k + 1;
      }
    }
    runs.clear();
    effects.clear();
  }

  /// Particles alive after the last step, every effect together.
  int get liveParticles => _liveParticles;

  /// Rays the last step cast for particles colliding with the world.
  int get raysCast => _raysCast;

  /// The effects playing now.
  Iterable<ParticleEffectInstance3D> get effectsPlaying => _live;

  /// Plays the effect at [path] once, at [at], turned by [rotation] — or
  /// with its forward (+Z: the way a cone points) along [forward] — at
  /// [scale], following [follow] when given. Its file is read the first
  /// time it is played: [ParticleEffects3D.preload] it so the first play
  /// shows.
  ///
  /// Beyond the effect's cull distance from the camera nothing is played:
  /// the effect given back has already finished.
  ParticleEffectInstance3D play(
    String path, {
    Vector3? at,
    Quaternion? rotation,
    Vector3? forward,
    double scale = 1,
    Entity? follow,
    double speed = 1,
  }) {
    final pooled = _pool[path];
    final instance = pooled != null && pooled.isNotEmpty
        ? pooled.removeLast()
        : ParticleEffectInstance3D._(this, path, true, _nextSeed());
    final turn = rotation ?? (forward == null ? null : turnTowards(forward));
    instance._start(at, turn, scale, follow, speed);
    final cull = effects.dataOf(path)?.file.cullDistance ?? 0;
    if (cull > 0 && _cameraKnown && _distanceTo(instance._cur) > cull) {
      instance._finished = true;
      _release(instance);
      return instance;
    }
    instance._ready();
    _live.add(instance);
    return instance;
  }

  /// A new effect at [path], kept playing until it is [remove]d (and kept
  /// when it ends, to be [ParticleEffectInstance3D.restart]ed): what a
  /// component plays.
  ParticleEffectInstance3D add(
    String path, {
    Vector3? at,
    Quaternion? rotation,
    double scale = 1,
    Entity? follow,
  }) {
    final instance = ParticleEffectInstance3D._(this, path, false, _nextSeed())
      .._start(at, rotation, scale, follow, 1);
    instance._ready();
    _live.add(instance);
    return instance;
  }

  /// Takes [instance] away, its particles with it.
  void remove(ParticleEffectInstance3D instance) {
    if (_live.remove(instance)) {
      instance._finished = true;
      _release(instance);
    }
  }

  /// Takes every effect away.
  void clear() {
    for (final i in _live) {
      i._finished = true;
      _release(i);
    }
    _live.clear();
    _liveParticles = 0;
  }

  int _nextSeed() {
    _seed = (_seed * 1103515245 + 12345) & 0x7fffffff;
    return _seed | 1;
  }

  void _release(ParticleEffectInstance3D i) {
    for (final r in i._runs) {
      r.count = 0;
      r._trail?.clear();
      r._boundsEmpty = true;
    }
    i.follow = null;
    if (!i.oneShot) return;
    final list = _pool.putIfAbsent(i.path, () => []);
    if (list.length < poolPerEffect && !list.contains(i)) list.add(i);
  }

  double _distanceTo(_Pose p) {
    final dx = p.x - _cx, dy = p.y - _cy, dz = p.z - _cz;
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }

  /// Runs every effect [dt] seconds on: what the system does each step.
  void step(double dt) {
    _stepSeconds = dt;
    var live = 0;
    for (final i in _live) {
      live += i.liveParticles;
    }
    _budget = math.max(0, quality.maxParticles - live);
    _raysCast = 0;
    for (var k = _live.length - 1; k >= 0; k--) {
      final i = _live[k];
      final cull = i._data?.file.cullDistance ?? 0;
      i._culled = cull > 0 && _cameraKnown && _distanceTo(i._cur) > cull;
      i._step(dt);
      if (i._finished && i.oneShot) {
        _live.removeAt(k);
        _release(i);
      }
    }
    _castRays(dt);
    var after = 0;
    for (final i in _live) {
      after += i.liveParticles;
    }
    _liveParticles = after;
  }

  // ── Drawing ─────────────────────────────────────────────────────────────

  final List<ParticleDraw3D> _draws = [];
  final List<ParticleRibbonDraw3D> _ribbonDraws = [];
  final Map<(GpuPrimitive, GpuMaterial, bool), _MeshBatch> _meshBatches = {};
  final List<_MeshBatch> _meshesUsed = [];
  final List<ParticleEffectInstance3D> _order = [];
  final Map<ParticleEffectInstance3D, double> _depthOf = Map.identity();
  final List<Punctual3DLight> _lights = [];
  final _Pose _pose = _Pose();
  final Frustum _frustum = Frustum();
  final Matrix4 _viewProjection = Matrix4.identity();
  final Aabb3 _box = Aabb3();
  final Matrix4 _instanceMatrix = Matrix4.identity();
  // A trail's points as it is written: 12 floats each.
  final Float32List _trailScratch = Float32List(65 * 12);
  int _drawn = 0;
  int _frustumCulled = 0;
  int _trailSegments = 0;
  int _meshesDrawn = 0;

  /// Particles written for the last view (quads and meshes).
  int get drawn => _drawn;

  /// Effects the last view left out: outside what its camera sees.
  int get frustumCulled => _frustumCulled;

  /// Trail segments written for the last view: two triangles each.
  int get trailSegments => _trailSegments;

  /// Mesh particles written for the last view.
  int get meshesDrawn => _meshesDrawn;

  /// Writes what [view] sees into [scene] — its particles, trails and mesh
  /// particles, replacing what they hold — [alpha] of the way from the
  /// last step to the next, back to front; effects outside the view are
  /// left out.
  void writeScene(Render3DScene scene, Render3DView view, double alpha) =>
      writeDraws(
        scene.particles,
        view.view,
        view.cameraPosition,
        alpha,
        projection: view.projection,
        ribbons: scene.ribbons,
        meshes: scene.particleMeshes,
      );

  /// Writes the particles seen from a camera at [camera] with [view]
  /// (world to camera) into [draws] — replacing what it holds — [alpha] of
  /// the way from the last step to the next, back to front.
  ///
  /// With [projection], effects outside the view it makes are left out;
  /// trails go into [ribbons] and mesh particles into [meshes] when given
  /// (each replaced too), and are not drawn otherwise.
  void writeDraws(
    List<ParticleDraw3D> draws,
    Matrix4 view,
    Vector3 camera,
    double alpha, {
    Matrix4? projection,
    List<ParticleRibbonDraw3D>? ribbons,
    List<InstanceBatch>? meshes,
  }) {
    draws.clear();
    ribbons?.clear();
    meshes?.clear();
    _drawn = 0;
    _frustumCulled = 0;
    _trailSegments = 0;
    _meshesDrawn = 0;
    _cameraKnown = true;
    _cx = camera.x;
    _cy = camera.y;
    _cz = camera.z;
    if (projection != null) {
      _viewProjection.setProduct(projection, view);
      _frustum.setFromViewProjection(_viewProjection);
    }
    final v = view.storage;
    // The camera's forward in the world: the view's third row.
    final fx = v[2], fy = v[6], fz = v[10];
    _order.clear();
    _depthOf.clear();
    for (final i in _live) {
      if (i._finished || i._culled || !i._showsAnything) continue;
      if (projection != null) {
        i._boundsInto(_box, _pose..lerp(i._prev, i._cur, alpha));
        if (!_frustum.intersectsAabb(_box)) {
          _frustumCulled++;
          continue;
        }
      }
      _order.add(i);
      _depthOf[i] =
          (i._cur.x - _cx) * fx + (i._cur.y - _cy) * fy + (i._cur.z - _cz) * fz;
    }
    if (_order.isEmpty) return;
    // Back to front by where each effect is.
    _order.sort((a, b) => _depthOf[b]!.compareTo(_depthOf[a]!));
    var used = 0, usedRibbons = 0;
    ParticleDraw3D? current;
    GpuTexture? currentTexture;
    ParticleRibbonDraw3D? ribbon;
    GpuTexture? ribbonTexture;
    final soft = quality.softParticles;
    for (final i in _order) {
      final pose = _pose..lerp(i._prev, i._cur, alpha);
      for (final r in i._runs) {
        final trail = r._trail;
        // The trail first: it lies under the particle that leaves it.
        if (trail != null && ribbons != null && trail.inUse > 0) {
          GpuTexture? texture;
          final custom = trail.spec.texture;
          if (custom.isNotEmpty) texture = textureOf?.call(custom);
          if (custom.isEmpty || texture != null) {
            if (ribbon == null || !identical(texture, ribbonTexture)) {
              if (usedRibbons == _ribbonDraws.length) {
                _ribbonDraws.add(ParticleRibbonDraw3D());
              }
              ribbon = _ribbonDraws[usedRibbons++]
                ..vertexCount = 0
                ..texture = texture;
              ribbonTexture = texture;
              ribbons.add(ribbon);
            }
            _trailSegments += trail.write(
              ribbon,
              r,
              i,
              pose,
              _trailScratch,
              alpha,
              _stepSeconds,
              _cx,
              _cy,
              _cz,
            );
          }
        }
        if (r.count == 0) continue;
        final render = r.data.spec.render;
        final mesh = render.mesh;
        if (mesh != null) {
          if (meshes != null) {
            final n = r.writeMeshes(this, i, pose, alpha, _stepSeconds, mesh);
            _meshesDrawn += n;
            _drawn += n;
          }
          continue;
        }
        if (trail != null && !trail.spec.drawParticle) continue;
        GpuTexture? texture;
        final custom = render.texture;
        if (custom.isNotEmpty) {
          texture = textureOf?.call(custom);
          if (texture == null) continue; // not loaded yet
        }
        if (current == null || !identical(texture, currentTexture)) {
          if (used == _draws.length) _draws.add(ParticleDraw3D());
          current = _draws[used++]
            ..count = 0
            ..soft = false
            ..texture = texture;
          currentTexture = texture;
          draws.add(current);
        }
        _drawn += r.write(
          current,
          i,
          pose,
          alpha,
          _stepSeconds,
          _cx,
          _cy,
          _cz,
          soft,
        );
      }
    }
    if (meshes != null) {
      for (final m in _meshesUsed) {
        m.batch.setWritten(m.count);
        meshes.add(m.batch);
      }
    }
    for (final m in _meshesUsed) {
      m.inUse = false;
    }
    _meshesUsed.clear();
  }

  /// The batch mesh particles of [primitive] in [material] are written
  /// into this view, emptied the first time asked.
  _MeshBatch _meshBatch(
    GpuPrimitive primitive,
    GpuMaterial material,
    bool shadows,
  ) {
    final m = _meshBatches[(primitive, material, shadows)] ??= _MeshBatch(
      InstanceBatch(primitive, material)
        ..streamed = true
        ..castShadows = shadows,
    );
    if (!m.inUse) {
      m
        ..inUse = true
        ..count = 0;
      m.batch.bounds.setEmpty();
      _meshesUsed.add(m);
    }
    return m;
  }

  /// Adds to [into] the lights playing effects give off
  /// ([ParticleEffectFile.light]), [alpha] of the way between steps: from a
  /// pool, changed by the next call.
  void writeLights(List<Punctual3DLight> into, double alpha) {
    var used = 0;
    for (final i in _live) {
      final light = i._data?.file.light;
      if (light == null || i._finished || i._culled || light.duration <= 0) {
        continue;
      }
      final t =
          (i._time - (1 - alpha) * _stepSeconds * i.speed) / light.duration;
      if (t < 0 || t > 1) continue;
      final strength = light.intensity * light.curve.at(t);
      if (strength <= 0) continue;
      if (used == _lights.length) {
        _lights.add(Punctual3DLight(kind: Light3DKind.point));
      }
      final p = _lights[used++];
      final pose = _pose..lerp(i._prev, i._cur, alpha);
      final (ox, oy, oz) = light.offset;
      final o = pose.rotate(ox * pose.s, oy * pose.s, oz * pose.s);
      p.position.setValues(pose.x + o.$1, pose.y + o.$2, pose.z + o.$3);
      final c = light.color;
      p
        ..kind = Light3DKind.point
        ..color = (
          srgbToLinear(((c >> 16) & 0xFF) / 255),
          srgbToLinear(((c >> 8) & 0xFF) / 255),
          srgbToLinear((c & 0xFF) / 255),
        )
        ..intensity = strength
        ..range = light.range * pose.s;
      into.add(p);
    }
  }

  /// The turn taking +Z (an effect's forward) to [forward].
  static Quaternion turnTowards(Vector3 forward) {
    final q = Quaternion.identity();
    final l = forward.length;
    if (l < 1e-9) return q;
    final dx = forward.x / l, dy = forward.y / l, dz = forward.z / l;
    // About +Z × d, by the angle between them.
    var ax = -dy, ay = dx;
    final s = math.sqrt(ax * ax + ay * ay);
    if (s < 1e-9) {
      if (dz < 0) q.setAxisAngle(0, 1, 0, math.pi);
      return q;
    }
    ax /= s;
    ay /= s;
    q.setAxisAngle(ax, ay, 0, math.acos(dz.clamp(-1.0, 1.0)));
    return q;
  }

  @override
  String toString() =>
      'Particles3D(effects ${_live.length}, particles $_liveParticles, '
      'quality ${quality.level.name})';
}

// ── One emitter's particles ───────────────────────────────────────────────

// Floats per particle in an emitter's store, and where each value is.
const int _stride = 20;
const int _px = 0, _py = 1, _pz = 2; // where it is (its space)
const int _qx = 3, _qy = 4, _qz = 5; // where it was a step ago
const int _vx = 6, _vy = 7, _vz = 8; // velocity (its space)
const int _age = 9, _life = 10;
const int _size = 11, _aspect = 12;
const int _rot = 13, _spin = 14; // radians, radians a second
const int _r = 15, _g = 16, _b = 17, _a = 18; // linear, intensity folded in
const int _seedAt = 19; // 0..1, for frames, gravity and noise

const double _gravity = 9.81;

/// A batch mesh particles of one mesh are written into for a view.
final class _MeshBatch {
  _MeshBatch(this.batch);

  final InstanceBatch batch;
  int count = 0;
  bool inUse = false;
}

final class _EmitterRun {
  _EmitterRun(this.data)
    : p = Float32List(data.spec.maxParticles * _stride),
      _fired = List.filled(data.spec.bursts.length, 0),
      _shapeTurn = _turnOf(data.spec.shape.rotation),
      _planes = data.spec.collision.mode == ParticleCollisionMode.world
          ? Float32List(data.spec.maxParticles * 4)
          : null,
      _trail = data.spec.trail == null
          ? null
          : _Trails(data.spec.trail!, data.spec.maxParticles);

  final ParticleEmitter3DData data;
  final Float32List p;
  int count = 0;

  // World collision: the plane each particle last found ahead of it
  // (nx, ny, nz, d; a zero normal for none), and where the next round of
  // rays starts.
  final Float32List? _planes;
  int _rayCursor = 0;
  // Particles it held after this step's moves (those beyond were born in
  // it), and the rays it is owed while there are too few for every
  // particle.
  int _settled = 0;
  double _rayCredit = 1;

  // Its particles' trails, or null.
  final _Trails? _trail;

  // Where its particles (and trails) are, in their space, as the last step
  // left them: x0, y0, z0, x1, y1, z1, then how far a particle reaches
  // beyond its centre.
  final Float64List _bounds = Float64List(7);
  bool _boundsEmpty = true;

  // The shape's own turn in the effect, or null for none.
  final _Pose? _shapeTurn;

  double _delay = 0;
  double _cycleTime = 0;
  bool _done = false;
  double _rate = 0;
  double _carry = 0;
  double _distanceCarry = 0;
  final List<int> _fired;

  // Back-to-front order for smoke, and each particle's depth.
  Int32List _order = Int32List(0);
  Float32List _depth = Float32List(0);

  static _Pose? _turnOf((double, double, double) degrees) {
    final (rx, ry, rz) = degrees;
    if (rx == 0 && ry == 0 && rz == 0) return null;
    final q = Quaternion.identity()
      ..setEuler(rx * math.pi / 180, ry * math.pi / 180, rz * math.pi / 180);
    return _Pose()..setRotation(q);
  }

  int get capacity => data.spec.maxParticles;

  bool get doneEmitting => _done || data.spec.triggeredOnly;

  bool shown(Particles3D owner) =>
      data.spec.minQuality.index <= owner.quality.level.index;

  void reset(_Random random) {
    count = 0;
    _trail?.clear();
    _boundsEmpty = true;
    _rayCursor = 0;
    _rayCredit = 1;
    final spec = data.spec;
    _delay = spec.delay.at(random.next());
    _cycleTime = 0;
    _done = !spec.enabled;
    _rate = spec.rate.at(random.next());
    _carry = 0;
    _distanceCarry = 0;
    _fired.fillRange(0, _fired.length, 0);
  }

  /// Every particle's last place made where it is now.
  void settle() {
    for (var i = 0; i < count; i++) {
      final o = i * _stride;
      p[o + _qx] = p[o + _px];
      p[o + _qy] = p[o + _py];
      p[o + _qz] = p[o + _pz];
    }
  }

  void step(ParticleEffectInstance3D fx, double dt) {
    if (!shown(fx._owner)) {
      count = 0;
      _trail?.clear();
      _boundsEmpty = true;
      return;
    }
    _integrate(fx, dt);
    _settled = count;
    if (!data.spec.triggeredOnly && !_done && fx._emitting) _emit(fx, dt);
    if (_planes != null &&
        count > 0 &&
        data.spec.space == ParticleSpace.world) {
      // Its rays are cast once every effect has stepped (Particles3D's
      // _castRays), within the budget they share.
      fx._owner._rayRuns.add(this);
      fx._owner._rayEffects.add(fx);
    }
    _trail?.update(this, fx);
    _measure();
  }

  // ── Bounds

  /// [_bounds] made to hold every particle (where it is and where it was a
  /// step ago, as far as it reaches) and every trail point.
  void _measure() {
    final b = _bounds;
    b
      ..[0] = double.infinity
      ..[1] = double.infinity
      ..[2] = double.infinity
      ..[3] = -double.infinity
      ..[4] = -double.infinity
      ..[5] = -double.infinity
      ..[6] = 0;
    final render = data.spec.render;
    final stretched =
        render.mesh == null && render.facing == ParticleFacing.stretched;
    final grow =
        data.sizeOverLifeMax *
        (render.mesh != null
            ? 0.87
            : 0.5 * (stretched ? math.max(1.0, render.lengthScale) : 1.0));
    var reach = 0.0;
    for (var i = 0; i < count; i++) {
      final o = i * _stride;
      // Where it is, and where it was a step ago.
      for (var k = _px; k <= _qx; k += _qx - _px) {
        final x = p[o + k], y = p[o + k + 1], z = p[o + k + 2];
        if (x < b[0]) b[0] = x;
        if (y < b[1]) b[1] = y;
        if (z < b[2]) b[2] = z;
        if (x > b[3]) b[3] = x;
        if (y > b[4]) b[4] = y;
        if (z > b[5]) b[5] = z;
      }
      var r = p[o + _size] * math.max(1.0, p[o + _aspect]) * grow;
      if (stretched) {
        final vx = p[o + _vx], vy = p[o + _vy], vz = p[o + _vz];
        r += math.sqrt(vx * vx + vy * vy + vz * vz) * render.speedScale;
      }
      if (r > reach) reach = r;
    }
    b[6] = reach;
    _trail?.measure(b);
    _boundsEmpty = b[0] > b[3];
    if (_boundsEmpty) return;
    final pad = b[6];
    b
      ..[0] -= pad
      ..[1] -= pad
      ..[2] -= pad
      ..[3] += pad
      ..[4] += pad
      ..[5] += pad;
  }

  // ── World collision

  /// Casts [rays] rays: for particles born this step first (they know no
  /// plane yet), then the rest in turn. Each finds the plane ahead of its
  /// particle, far enough to last [interval] steps, until its next ray.
  void _castRays(
    ParticleEffectInstance3D fx,
    double dt,
    int rays,
    int interval,
  ) {
    final n = count;
    var left = rays;
    for (var i = math.min(_settled, n); i < n && left > 0; i++, left--) {
      _ray(fx, i, dt, interval);
    }
    final old = math.min(_settled, n);
    if (old == 0) return;
    if (_rayCursor >= old) _rayCursor = 0;
    for (var k = 0; k < left && k < old; k++) {
      _ray(fx, _rayCursor, dt, interval);
      _rayCursor = (_rayCursor + 1) % old;
    }
  }

  void _ray(ParticleEffectInstance3D fx, int i, double dt, int interval) {
    final owner = fx._owner;
    final o = i * _stride;
    final vx = p[o + _vx], vy = p[o + _vy], vz = p[o + _vz];
    final speed = math.sqrt(vx * vx + vy * vy + vz * vz);
    final direction = owner._rayDirection;
    if (speed > 1e-3) {
      direction.setValues(vx / speed, vy / speed, vz / speed);
    } else {
      direction.setValues(0, 1, 0); // resting: what is under it
    }
    // From a little behind it: one resting on a surface, or pushed a hair
    // into it, still finds it.
    const back = 0.05;
    final from = owner._rayFrom
      ..setValues(
        p[o + _px] - direction.x * back,
        p[o + _py] - direction.y * back,
        p[o + _pz] - direction.z * back,
      );
    final reach = math.min(150.0, speed * dt * (interval + 1) + 0.05) + back;
    owner._raysCast++;
    final hit = owner.raycast!(
      from,
      direction,
      reach,
      data.spec.collision.layers,
    );
    final planes = _planes!;
    final q = i * 4;
    if (hit == null) {
      planes
        ..[q] = 0
        ..[q + 1] = 0
        ..[q + 2] = 0
        ..[q + 3] = 0;
      return;
    }
    final n = hit.normal, at = hit.point;
    planes
      ..[q] = n.x
      ..[q + 1] = n.y
      ..[q + 2] = n.z
      ..[q + 3] = n.x * at.x + n.y * at.y + n.z * at.z;
  }

  // ── Emission

  void _emit(ParticleEffectInstance3D fx, double dt) {
    final spec = data.spec;
    final owner = fx._owner;
    // Where in the step this stretch of the cycle starts, as a share of it.
    var base = 0.0;
    if (_delay > 0) {
      _delay -= dt;
      if (_delay > 0) return;
      base = (dt + _delay) / dt;
      _delay = 0;
    }
    final scale = owner.quality.emission;
    final duration = math.max(spec.duration, 1e-3);
    var remaining = dt * (1 - base);
    while (remaining > 1e-12) {
      final t0 = _cycleTime;
      final stretch = math.min(remaining, duration - t0);
      final t1 = t0 + stretch;
      // Over time, spread evenly over the stretch.
      if (_rate > 0) {
        _carry += _rate * scale * stretch;
        final n = _carry.floor();
        _carry -= n;
        for (var k = 0; k < n; k++) {
          _spawn(fx, base + stretch / dt * ((k + 0.5) / n), dt);
        }
      }
      // Bursts due in the stretch.
      for (var b = 0; b < spec.bursts.length; b++) {
        final burst = spec.bursts[b];
        final repeats = burst.cycles <= 0 && burst.interval <= 0
            ? 1
            : burst.cycles;
        while (repeats <= 0 || _fired[b] < repeats) {
          final at = burst.time + _fired[b] * burst.interval;
          if (at >= t1) break;
          _fired[b]++;
          if (fx._random.next() > burst.probability) continue;
          final n = (burst.count.at(fx._random.next()) * scale).round();
          final f = base + (math.max(at, t0) - t0) / dt;
          for (var k = 0; k < n; k++) {
            _spawn(fx, f, dt);
          }
        }
      }
      _cycleTime = t1;
      remaining -= stretch;
      base += stretch / dt;
      if (_cycleTime < duration - 1e-9) break;
      // A cycle ended within the step.
      if (!spec.loop) {
        _done = true;
        break;
      }
      _cycleTime = 0;
      _fired.fillRange(0, _fired.length, 0);
      _rate = spec.rate.at(fx._random.next());
    }
    // Over distance.
    if (spec.rateOverDistance > 0) {
      final dx = fx._cur.x - fx._prev.x,
          dy = fx._cur.y - fx._prev.y,
          dz = fx._cur.z - fx._prev.z;
      _distanceCarry +=
          math.sqrt(dx * dx + dy * dy + dz * dz) *
          spec.rateOverDistance *
          scale;
      final n = _distanceCarry.floor();
      _distanceCarry -= n;
      for (var k = 0; k < n; k++) {
        _spawn(fx, (k + 0.5) / n, dt);
      }
    }
  }

  /// One particle born [fraction] of the way through a step of [dt].
  void _spawn(ParticleEffectInstance3D fx, double fraction, double dt) {
    final owner = fx._owner;
    if (count >= capacity || owner._budget <= 0) return;
    owner._budget--;
    final spec = data.spec;
    final rnd = fx._random;
    final sample = owner._local;
    _shapeSample(spec.shape, rnd, sample, _shapeTurn);
    final speed = spec.speed.at(rnd.next());
    final lx = sample[0], ly = sample[1], lz = sample[2];
    final dx = sample[3], dy = sample[4], dz = sample[5];
    final i = count++;
    final o = i * _stride;
    final pose = owner._spawnPose..lerp(fx._prev, fx._cur, fraction);
    double px, py, pz, vx, vy, vz;
    final local = spec.space == ParticleSpace.local;
    // World particles are made at the effect's scale; local ones are
    // scaled as they are drawn.
    final s = local ? 1.0 : pose.s;
    if (local) {
      px = lx;
      py = ly;
      pz = lz;
      vx = dx * speed;
      vy = dy * speed;
      vz = dz * speed;
      if (spec.inheritVelocity != 0) {
        final iv = pose.rotateInverse(fx._vx, fx._vy, fx._vz);
        vx += iv.$1 * spec.inheritVelocity / pose.s;
        vy += iv.$2 * spec.inheritVelocity / pose.s;
        vz += iv.$3 * spec.inheritVelocity / pose.s;
      }
    } else {
      final w = pose.rotate(lx * s, ly * s, lz * s);
      px = pose.x + w.$1;
      py = pose.y + w.$2;
      pz = pose.z + w.$3;
      final d = pose.rotate(dx, dy, dz);
      vx = d.$1 * speed * s + fx._vx * spec.inheritVelocity;
      vy = d.$2 * speed * s + fx._vy * spec.inheritVelocity;
      vz = d.$3 * speed * s + fx._vz * spec.inheritVelocity;
    }
    final colorAt = (rnd.next() * (particleTableSize - 1)).round() * 4;
    final intensity = spec.intensity.at(rnd.next());
    final c = data.startColors;
    p
      ..[o + _px] = px
      ..[o + _py] = py
      ..[o + _pz] = pz
      ..[o + _qx] = px
      ..[o + _qy] = py
      ..[o + _qz] = pz
      ..[o + _vx] = vx
      ..[o + _vy] = vy
      ..[o + _vz] = vz
      ..[o + _age] = 0
      ..[o + _life] = math.max(1e-3, spec.lifetime.at(rnd.next()))
      ..[o + _size] = spec.size.at(rnd.next()) * s
      ..[o + _aspect] = spec.aspect.at(rnd.next())
      ..[o + _rot] = spec.rotation.at(rnd.next()) * math.pi / 180
      ..[o + _spin] = spec.spin.at(rnd.next()) * math.pi / 180
      ..[o + _r] = c[colorAt] * intensity
      ..[o + _g] = c[colorAt + 1] * intensity
      ..[o + _b] = c[colorAt + 2] * intensity
      ..[o + _a] = c[colorAt + 3]
      ..[o + _seedAt] = rnd.next();
    final planes = _planes;
    if (planes != null) planes.fillRange(i * 4, i * 4 + 4, 0);
    _trail?.attach(i);
    // The rest of the step it was born in.
    final rest = dt * (1 - fraction);
    if (rest > 0) _move(fx, i, rest, spawnStep: true);
    if (data.subEmitters.isNotEmpty) {
      _fire(fx, i, ParticleSubEmitterTrigger.birth);
    }
  }

  /// A point and heading of [shape], in the effect's space, into [out]
  /// (x, y, z, then the heading), turned by [turn].
  static void _shapeSample(
    ParticleShapeSpec shape,
    _Random rnd,
    Float64List out,
    _Pose? turn,
  ) {
    double x = 0, y = 0, z = 0, dx = 0, dy = 0, dz = 1;
    final arc = shape.arc.clamp(0.0, 360.0) * math.pi / 180;
    switch (shape.kind) {
      case ParticleShapeKind.point:
        break;
      case ParticleShapeKind.sphere:
      case ParticleShapeKind.hemisphere:
        final u = rnd.next(), v = rnd.next();
        final cosT = shape.kind == ParticleShapeKind.hemisphere ? u : 1 - 2 * u;
        final sinT = math.sqrt(math.max(0.0, 1 - cosT * cosT));
        final phi = arc * v;
        dx = sinT * math.cos(phi);
        dy = sinT * math.sin(phi);
        dz = cosT;
        final r = shape.radius * _shell(shape.thickness, rnd.next(), 3);
        x = dx * r;
        y = dy * r;
        z = dz * r;
      case ParticleShapeKind.cone:
        final phi = arc * rnd.next();
        final spread = shape.angle.clamp(0.0, 90.0) * math.pi / 180;
        if (shape.radius <= 1e-6) {
          // From a point: evenly over the cone's solid angle.
          final cosMax = math.cos(spread);
          final cosT = 1 - rnd.next() * (1 - cosMax);
          final sinT = math.sqrt(math.max(0.0, 1 - cosT * cosT));
          dx = sinT * math.cos(phi);
          dy = sinT * math.sin(phi);
          dz = cosT;
        } else {
          final reach = _shell(shape.thickness, rnd.next(), 2);
          x = math.cos(phi) * shape.radius * reach;
          y = math.sin(phi) * shape.radius * reach;
          // Tilted out by the angle, as far as the point is out.
          final tilt = spread * reach;
          final st = math.sin(tilt);
          dx = math.cos(phi) * st;
          dy = math.sin(phi) * st;
          dz = math.cos(tilt);
        }
      case ParticleShapeKind.box:
        x = (rnd.next() - 0.5) * shape.size.$1;
        y = (rnd.next() - 0.5) * shape.size.$2;
        z = (rnd.next() - 0.5) * shape.size.$3;
      case ParticleShapeKind.circle:
        final phi = arc * rnd.next();
        final r = shape.radius * _shell(shape.thickness, rnd.next(), 2);
        dx = math.cos(phi);
        dy = math.sin(phi);
        dz = 0;
        x = dx * r;
        y = dy * r;
      case ParticleShapeKind.edge:
        x = (rnd.next() - 0.5) * shape.length;
    }
    final rd = shape.randomDirection;
    if (rd > 0) {
      // Toward a heading chosen evenly at random.
      final u = rnd.next(), v = rnd.next();
      final cosT = 1 - 2 * u;
      final sinT = math.sqrt(math.max(0.0, 1 - cosT * cosT));
      final phi = 2 * math.pi * v;
      dx += (sinT * math.cos(phi) - dx) * rd;
      dy += (sinT * math.sin(phi) - dy) * rd;
      dz += (cosT - dz) * rd;
      final l = math.sqrt(dx * dx + dy * dy + dz * dz);
      if (l > 1e-9) {
        dx /= l;
        dy /= l;
        dz /= l;
      } else {
        dx = dy = 0;
        dz = 1;
      }
    }
    if (turn != null) {
      final pr = turn.rotate(x, y, z);
      final dr = turn.rotate(dx, dy, dz);
      x = pr.$1;
      y = pr.$2;
      z = pr.$3;
      dx = dr.$1;
      dy = dr.$2;
      dz = dr.$3;
    }
    final (ox, oy, oz) = shape.offset;
    out
      ..[0] = x + ox
      ..[1] = y + oy
      ..[2] = z + oz
      ..[3] = dx
      ..[4] = dy
      ..[5] = dz;
  }

  /// How far out, 0–1, a point in a shell of [thickness] is, spread evenly
  /// over [dimensions] (2 a disc, 3 a ball).
  static double _shell(double thickness, double u, int dimensions) {
    final inner = 1 - thickness.clamp(0.0, 1.0);
    if (inner >= 1) return 1;
    final lo = math.pow(inner, dimensions).toDouble();
    return math.pow(lo + (1 - lo) * u, 1 / dimensions).toDouble();
  }

  // ── Moving

  void _integrate(ParticleEffectInstance3D fx, double dt) {
    // Back to front through the store: one that dies takes the last's
    // place, which has been moved already.
    for (var i = count - 1; i >= 0; i--) {
      final o = i * _stride;
      p[o + _qx] = p[o + _px];
      p[o + _qy] = p[o + _py];
      p[o + _qz] = p[o + _pz];
      if (p[o + _age] + dt >= p[o + _life]) {
        if (data.subEmitters.isNotEmpty) {
          _fire(fx, i, ParticleSubEmitterTrigger.death);
        }
        _kill(i, fx);
        continue;
      }
      _move(fx, i, dt);
    }
  }

  /// Moves particle [i] by [dt]: forces, drag, speed over life, bounces.
  void _move(
    ParticleEffectInstance3D fx,
    int i,
    double dt, {
    bool spawnStep = false,
  }) {
    final spec = data.spec;
    final o = i * _stride;
    final age = p[o + _age] + dt;
    p[o + _age] = age;
    final life = p[o + _life];
    final t = (age / life).clamp(0.0, 1.0);
    final seed = p[o + _seedAt];
    final local = spec.space == ParticleSpace.local;
    // Gravity and the steady push, in the particle's space.
    var ax = spec.force.$1, ay = spec.force.$2, az = spec.force.$3;
    ay += spec.gravity.at((seed * 7.31) % 1.0) * _gravity;
    if (local && (ax != 0 || ay != 0 || az != 0)) {
      final a = fx._cur.rotateInverse(ax, ay, az);
      final inv = 1 / fx._cur.s;
      ax = a.$1 * inv;
      ay = a.$2 * inv;
      az = a.$3 * inv;
    }
    final noise = spec.noise;
    if (noise.strength != 0) {
      final f = noise.frequency;
      final sc = fx._time * noise.scroll;
      final x = p[o + _px] * f, y = p[o + _py] * f, z = p[o + _pz] * f;
      final h = seed * 6.2831;
      final k = 0.5 * noise.strength;
      ax += (math.sin(y * 1.7 + sc + h) + math.sin(z * 2.3 - sc * 1.3)) * k;
      ay +=
          (math.sin(z * 1.9 + sc * 0.7 + h * 1.3) + math.sin(x * 2.9 + sc)) * k;
      az +=
          (math.sin(x * 1.3 - sc + h * 0.7) + math.sin(y * 2.1 + sc * 1.1)) * k;
    }
    var vx = p[o + _vx] + ax * dt;
    var vy = p[o + _vy] + ay * dt;
    var vz = p[o + _vz] + az * dt;
    if (spec.drag > 0) {
      final keep = math.exp(-spec.drag * dt);
      vx *= keep;
      vy *= keep;
      vz *= keep;
    }
    final m = spec.speedOverLife.isOne
        ? 1.0
        : data.speedOverLife[(t * (particleTableSize - 1)).round()];
    var px = p[o + _px] + vx * m * dt;
    var py = p[o + _py] + vy * m * dt;
    var pz = p[o + _pz] + vz * m * dt;
    final collision = spec.collision;
    if (collision.mode != ParticleCollisionMode.none) {
      List<double>? plane;
      var at = 0;
      switch (collision.mode) {
        case ParticleCollisionMode.none:
          break;
        case ParticleCollisionMode.surface:
          plane = local ? fx._owner._localSurface : fx._surface;
        case ParticleCollisionMode.ground:
          if (!local) plane = fx._groundPlane();
        case ParticleCollisionMode.world:
          final planes = _planes;
          at = i * 4;
          if (!local &&
              planes != null &&
              (planes[at] != 0 || planes[at + 1] != 0 || planes[at + 2] != 0)) {
            plane = planes;
          }
      }
      if (plane != null) {
        final nx = plane[at], ny = plane[at + 1], nz = plane[at + 2];
        final d = nx * px + ny * py + nz * pz - plane[at + 3];
        if (d < 0) {
          final vn = nx * vx + ny * vy + nz * vz;
          if (vn < 0) {
            // Along the plane, less friction; into it, turned round.
            final tx = vx - nx * vn, ty = vy - ny * vn, tz = vz - nz * vn;
            final keep = 1 - collision.friction;
            vx = tx * keep - nx * vn * collision.bounce;
            vy = ty * keep - ny * vn * collision.bounce;
            vz = tz * keep - nz * vn * collision.bounce;
          }
          px -= nx * d;
          py -= ny * d;
          pz -= nz * d;
          if (collision.lifeLoss > 0) {
            p[o + _life] = math.max(age, life * (1 - collision.lifeLoss));
          }
          if (!spawnStep && data.subEmitters.isNotEmpty) {
            p[o + _px] = px;
            p[o + _py] = py;
            p[o + _pz] = pz;
            _fire(fx, i, ParticleSubEmitterTrigger.collision);
          }
        }
      }
    }
    p
      ..[o + _px] = px
      ..[o + _py] = py
      ..[o + _pz] = pz
      ..[o + _vx] = vx
      ..[o + _vy] = vy
      ..[o + _vz] = vz;
  }

  void _kill(int i, ParticleEffectInstance3D fx) {
    final last = --count;
    _trail?.release(i, last, p, fx._time);
    if (i == last) return;
    final o = i * _stride, l = last * _stride;
    for (var k = 0; k < _stride; k++) {
      p[o + k] = p[l + k];
    }
    final planes = _planes;
    if (planes != null) {
      for (var k = 0; k < 4; k++) {
        planes[i * 4 + k] = planes[last * 4 + k];
      }
    }
  }

  /// Fires the sub-emitters on [trigger] at particle [i].
  void _fire(
    ParticleEffectInstance3D fx,
    int i,
    ParticleSubEmitterTrigger trigger,
  ) {
    final o = i * _stride;
    final pose = fx._cur;
    for (final (sub, target) in data.subEmitters) {
      if (sub.trigger != trigger || target < 0 || target >= fx._runs.length) {
        continue;
      }
      final run = fx._runs[target];
      if (identical(run, this) || !run.shown(fx._owner)) continue;
      if (fx._random.next() > sub.probability) continue;
      final n = (sub.count.at(fx._random.next()) * fx._owner.quality.emission)
          .round();
      if (n <= 0) continue;
      // Where it is and how it moves, in the world.
      var wx = p[o + _px], wy = p[o + _py], wz = p[o + _pz];
      var vx = p[o + _vx], vy = p[o + _vy], vz = p[o + _vz];
      if (data.spec.space == ParticleSpace.local) {
        final w = pose.rotate(wx * pose.s, wy * pose.s, wz * pose.s);
        wx = pose.x + w.$1;
        wy = pose.y + w.$2;
        wz = pose.z + w.$3;
        final v = pose.rotate(vx * pose.s, vy * pose.s, vz * pose.s);
        vx = v.$1;
        vy = v.$2;
        vz = v.$3;
      }
      for (var k = 0; k < n; k++) {
        run._spawnAt(
          fx,
          wx,
          wy,
          wz,
          vx * sub.inheritVelocity,
          vy * sub.inheritVelocity,
          vz * sub.inheritVelocity,
          sub.inheritColor ? p : null,
          o,
        );
      }
    }
  }

  /// A particle fired by another emitter at world (x, y, z): its shape
  /// laid round that point, with (vx, vy, vz) added — and [colors]' colour
  /// at [from] when given.
  void _spawnAt(
    ParticleEffectInstance3D fx,
    double x,
    double y,
    double z,
    double vx,
    double vy,
    double vz,
    Float32List? colors,
    int from,
  ) {
    final before = count;
    // Born where the effect is, then moved to where it was fired from.
    _spawn(fx, 1, 0);
    if (count == before) return;
    final o = before * _stride;
    final pose = fx._cur;
    if (data.spec.space == ParticleSpace.local) {
      final lp = pose.rotateInverse(x - pose.x, y - pose.y, z - pose.z);
      final lv = pose.rotateInverse(vx, vy, vz);
      final inv = 1 / pose.s;
      p[o + _px] += lp.$1 * inv;
      p[o + _py] += lp.$2 * inv;
      p[o + _pz] += lp.$3 * inv;
      p[o + _vx] += lv.$1 * inv;
      p[o + _vy] += lv.$2 * inv;
      p[o + _vz] += lv.$3 * inv;
    } else {
      p[o + _px] += x - pose.x;
      p[o + _py] += y - pose.y;
      p[o + _pz] += z - pose.z;
      p[o + _vx] += vx;
      p[o + _vy] += vy;
      p[o + _vz] += vz;
    }
    p[o + _qx] = p[o + _px];
    p[o + _qy] = p[o + _py];
    p[o + _qz] = p[o + _pz];
    if (colors != null) {
      p[o + _r] = colors[from + _r];
      p[o + _g] = colors[from + _g];
      p[o + _b] = colors[from + _b];
      p[o + _a] = colors[from + _a];
    }
  }

  // ── Drawing

  /// Writes its particles into [draw], seen from (cx, cy, cz), [alpha] of
  /// the way into a step of [step] seconds; how many it wrote.
  int write(
    ParticleDraw3D draw,
    ParticleEffectInstance3D fx,
    _Pose pose,
    double alpha,
    double step,
    double cx,
    double cy,
    double cz,
    bool soft,
  ) {
    final n = count;
    if (n == 0) return 0;
    final spec = data.spec;
    final render = spec.render;
    final local = spec.space == ParticleSpace.local;
    final additive = render.blend == ParticleBlend.additive;
    final facing = switch (render.facing) {
      ParticleFacing.billboard => ParticleQuadFacing.billboard,
      ParticleFacing.stretched => ParticleQuadFacing.stretched,
      ParticleFacing.flat => ParticleQuadFacing.flat,
    };
    final facingCode = facing.index.toDouble();
    // How far behind the last step the frame is drawn.
    final behind = (1 - alpha) * step * fx.speed;
    final s = local ? pose.s : 1.0;
    final softness = soft ? render.softness * s : 0.0;
    if (softness > 0) draw.soft = true;
    // Smoke goes back to front; light added needs no order.
    if (!additive) _sort(pose, cx, cy, cz);
    final start = draw.count;
    draw.reserve(start + n);
    final out = draw.data;
    final cells = data.cells;
    final frames = data.frames;
    final sheet = render.sheet;
    final sizes = data.sizeOverLife;
    final colors = data.colorOverLife;
    final plain = data.plainColor;
    final last = particleTableSize - 1;
    // The flat facing's normal: the effect's forward.
    final fwd = pose.rotate(0, 0, 1);
    var w = start * kParticleFloats;
    for (var k = 0; k < n; k++) {
      final i = additive ? k : _order[k];
      final o = i * _stride;
      final life = p[o + _life];
      final age = math.max(0.0, p[o + _age] - behind);
      final t = (age / life).clamp(0.0, 1.0);
      final ti = (t * last).round();
      var x = p[o + _qx] + (p[o + _px] - p[o + _qx]) * alpha;
      var y = p[o + _qy] + (p[o + _py] - p[o + _qy]) * alpha;
      var z = p[o + _qz] + (p[o + _pz] - p[o + _qz]) * alpha;
      var vx = p[o + _vx], vy = p[o + _vy], vz = p[o + _vz];
      if (local) {
        final wp = pose.rotate(x * s, y * s, z * s);
        x = pose.x + wp.$1;
        y = pose.y + wp.$2;
        z = pose.z + wp.$3;
        if (facing == ParticleQuadFacing.stretched) {
          final wv = pose.rotate(vx * s, vy * s, vz * s);
          vx = wv.$1;
          vy = wv.$2;
          vz = wv.$3;
        }
      }
      final width = p[o + _size] * s * sizes[ti];
      var height = width * p[o + _aspect];
      var r = p[o + _r], g = p[o + _g], b = p[o + _b], a = p[o + _a];
      if (!plain) {
        r *= colors[ti * 4];
        g *= colors[ti * 4 + 1];
        b *= colors[ti * 4 + 2];
        a *= colors[ti * 4 + 3];
      }
      // Premultiplied; light added keeps no alpha.
      r *= a;
      g *= a;
      b *= a;
      if (additive) a = 0;
      double axx = 0, axy = 0, axz = 0;
      if (facing == ParticleQuadFacing.stretched) {
        // Along the way it moves (its effect's forward when still), its tail
        // as long as the speed says: the axis keeps its way, however short.
        final speed = math.sqrt(vx * vx + vy * vy + vz * vz);
        final tail = math.max(speed * render.speedScale, 1e-5);
        if (speed > 1e-6) {
          axx = vx / speed * tail;
          axy = vy / speed * tail;
          axz = vz / speed * tail;
        } else {
          axx = fwd.$1 * tail;
          axy = fwd.$2 * tail;
          axz = fwd.$3 * tail;
        }
        height *= render.lengthScale;
      } else if (facing == ParticleQuadFacing.flat) {
        axx = fwd.$1;
        axy = fwd.$2;
        axz = fwd.$3;
      }
      var frame = 0;
      if (frames > 1) {
        final seed = p[o + _seedAt];
        if (render.texture.isEmpty) {
          // Built-in variants (smoke): one each, at random.
          frame = (seed * frames).floor() % frames;
        } else {
          final offset = sheet.randomStart ? (seed * frames).floor() : 0;
          frame =
              switch (sheet.mode) {
                ParticleSheetMode.overLifetime =>
                  (t * sheet.cycles * frames).floor() + offset,
                ParticleSheetMode.fps => (age * sheet.fps).floor() + offset,
                ParticleSheetMode.random => (seed * frames).floor(),
              } %
              frames;
        }
      }
      final c = frame * 4;
      out
        ..[w] = x
        ..[w + 1] = y
        ..[w + 2] = z
        ..[w + 3] = width
        ..[w + 4] = axx
        ..[w + 5] = axy
        ..[w + 6] = axz
        ..[w + 7] = height
        ..[w + 8] = r
        ..[w + 9] = g
        ..[w + 10] = b
        ..[w + 11] = a
        ..[w + 12] = cells[c]
        ..[w + 13] = cells[c + 1]
        ..[w + 14] = cells[c + 2]
        ..[w + 15] = cells[c + 3]
        ..[w + 16] = p[o + _rot] + p[o + _spin] * age
        ..[w + 17] = facingCode
        ..[w + 18] = softness
        ..[w + 19] = 0;
      w += kParticleFloats;
    }
    draw.count = start + n;
    return n;
  }

  /// Writes its particles as [mesh]es into [owner]'s batches, [alpha] of
  /// the way into a step of [step] seconds; how many it wrote (none while
  /// the mesh is not ready).
  int writeMeshes(
    Particles3D owner,
    ParticleEffectInstance3D fx,
    _Pose pose,
    double alpha,
    double step,
    ParticleMeshSpec mesh,
  ) {
    final parts = owner.meshOf?.call(mesh);
    final n = count;
    if (parts == null || parts.isEmpty || n == 0) return 0;
    final local = data.spec.space == ParticleSpace.local;
    final s = local ? pose.s : 1.0;
    final behind = (1 - alpha) * step * fx.speed;
    final sizes = data.sizeOverLife;
    final last = particleTableSize - 1;
    // A fixed axis, in the effect's space; or one of each particle's own.
    var ax = mesh.axis.$1, ay = mesh.axis.$2, az = mesh.axis.$3;
    final al = math.sqrt(ax * ax + ay * ay + az * az);
    final fixed = al > 1e-9;
    if (fixed) {
      ax /= al;
      ay /= al;
      az /= al;
      if (!local) {
        final w = pose.rotate(ax, ay, az);
        ax = w.$1;
        ay = w.$2;
        az = w.$3;
      }
    }
    final m = owner._instanceMatrix.storage;
    for (final part in parts) {
      final batch = owner._meshBatch(
        part.primitive,
        part.material,
        mesh.castShadows,
      );
      final start = batch.count;
      final out = batch.batch.reserve(start + n);
      final bounds = batch.batch.bounds;
      final unit = 1 / part.across;
      for (var k = 0; k < n; k++) {
        final o = k * _stride;
        final age = math.max(0.0, p[o + _age] - behind);
        final t = (age / p[o + _life]).clamp(0.0, 1.0);
        var x = p[o + _qx] + (p[o + _px] - p[o + _qx]) * alpha;
        var y = p[o + _qy] + (p[o + _py] - p[o + _qy]) * alpha;
        var z = p[o + _qz] + (p[o + _pz] - p[o + _qz]) * alpha;
        if (local) {
          final wp = pose.rotate(x * s, y * s, z * s);
          x = pose.x + wp.$1;
          y = pose.y + wp.$2;
          z = pose.z + wp.$3;
        }
        final across = p[o + _size] * s * sizes[(t * last).round()];
        final sx = across * unit, sy = sx * p[o + _aspect];
        // Turned about its axis by its turn and spin so far.
        var ux = ax, uy = ay, uz = az;
        if (!fixed) {
          final seed = p[o + _seedAt];
          final phi = (seed * 7.13 % 1.0) * 2 * math.pi;
          final cosT = (seed * 13.7 % 1.0) * 2 - 1;
          final sinT = math.sqrt(math.max(0.0, 1 - cosT * cosT));
          ux = sinT * math.cos(phi);
          uy = sinT * math.sin(phi);
          uz = cosT;
        }
        final angle = p[o + _rot] + p[o + _spin] * age;
        final c = math.cos(angle), sn = math.sin(angle), tc = 1 - c;
        var c0x = tc * ux * ux + c,
            c0y = tc * ux * uy + sn * uz,
            c0z = tc * ux * uz - sn * uy;
        var c1x = tc * ux * uy - sn * uz,
            c1y = tc * uy * uy + c,
            c1z = tc * uy * uz + sn * ux;
        var c2x = tc * ux * uz + sn * uy,
            c2y = tc * uy * uz - sn * ux,
            c2z = tc * uz * uz + c;
        if (local && fixed) {
          // Turned in the effect's space, then with the effect.
          final a = pose.rotate(c0x, c0y, c0z);
          final b = pose.rotate(c1x, c1y, c1z);
          final d = pose.rotate(c2x, c2y, c2z);
          c0x = a.$1;
          c0y = a.$2;
          c0z = a.$3;
          c1x = b.$1;
          c1y = b.$2;
          c1z = b.$3;
          c2x = d.$1;
          c2y = d.$2;
          c2z = d.$3;
        }
        m
          ..[0] = c0x * sx
          ..[1] = c0y * sx
          ..[2] = c0z * sx
          ..[3] = 0
          ..[4] = c1x * sy
          ..[5] = c1y * sy
          ..[6] = c1z * sy
          ..[7] = 0
          ..[8] = c2x * sx
          ..[9] = c2y * sx
          ..[10] = c2z * sx
          ..[11] = 0
          ..[12] = x
          ..[13] = y
          ..[14] = z
          ..[15] = 1;
        InstanceBatch.writeInstance(
          out,
          (start + k) * kBatchInstanceFloats,
          owner._instanceMatrix,
        );
        final r = 0.87 * math.max(sx, sy) * part.across;
        bounds
          ..addXYZ(x - r, y - r, z - r)
          ..addXYZ(x + r, y + r, z + r);
      }
      batch.count = start + n;
    }
    return n;
  }

  /// [_order] made back to front for a camera at (cx, cy, cz).
  void _sort(_Pose pose, double cx, double cy, double cz) {
    final n = count;
    if (_order.length < n) {
      _order = Int32List(capacity);
      _depth = Float32List(capacity);
    }
    // Distances in the particles' own space: the camera taken into it.
    var ex = cx, ey = cy, ez = cz;
    if (data.spec.space == ParticleSpace.local) {
      final e = pose.rotateInverse(cx - pose.x, cy - pose.y, cz - pose.z);
      ex = e.$1 / pose.s;
      ey = e.$2 / pose.s;
      ez = e.$3 / pose.s;
    }
    for (var i = 0; i < n; i++) {
      final o = i * _stride;
      final dx = p[o + _px] - ex, dy = p[o + _py] - ey, dz = p[o + _pz] - ez;
      _depth[i] = dx * dx + dy * dy + dz * dz;
      _order[i] = i;
    }
    // Furthest first. Insertion sort: smoke emitters hold few particles.
    for (var i = 1; i < n; i++) {
      final v = _order[i];
      final d = _depth[v];
      var j = i - 1;
      while (j >= 0 && _depth[_order[j]] < d) {
        _order[j + 1] = _order[j];
        j--;
      }
      _order[j + 1] = v;
    }
  }
}

// ── A place, a turn and a size ────────────────────────────────────────────

final class _Pose {
  double x = 0, y = 0, z = 0;
  double qx = 0, qy = 0, qz = 0, qw = 1;
  double s = 1;

  void reset() {
    x = y = z = 0;
    qx = qy = qz = 0;
    qw = 1;
    s = 1;
  }

  void setFrom(_Pose o) {
    x = o.x;
    y = o.y;
    z = o.z;
    qx = o.qx;
    qy = o.qy;
    qz = o.qz;
    qw = o.qw;
    s = o.s;
  }

  void setRotation(Quaternion q) {
    final l = math.sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
    if (l < 1e-12) {
      qx = qy = qz = 0;
      qw = 1;
      return;
    }
    qx = q.x / l;
    qy = q.y / l;
    qz = q.z / l;
    qw = q.w / l;
  }

  /// [t] of the way from [a] to [b] (the turn the short way).
  void lerp(_Pose a, _Pose b, double t) {
    x = a.x + (b.x - a.x) * t;
    y = a.y + (b.y - a.y) * t;
    z = a.z + (b.z - a.z) * t;
    s = a.s + (b.s - a.s) * t;
    final dot = a.qx * b.qx + a.qy * b.qy + a.qz * b.qz + a.qw * b.qw;
    final sign = dot < 0 ? -1.0 : 1.0;
    var nx = a.qx + (b.qx * sign - a.qx) * t;
    var ny = a.qy + (b.qy * sign - a.qy) * t;
    var nz = a.qz + (b.qz * sign - a.qz) * t;
    var nw = a.qw + (b.qw * sign - a.qw) * t;
    final l = math.sqrt(nx * nx + ny * ny + nz * nz + nw * nw);
    if (l < 1e-12) {
      nx = ny = nz = 0;
      nw = 1;
    } else {
      nx /= l;
      ny /= l;
      nz /= l;
      nw /= l;
    }
    qx = nx;
    qy = ny;
    qz = nz;
    qw = nw;
  }

  /// (vx, vy, vz) turned by its rotation.
  (double, double, double) rotate(double vx, double vy, double vz) {
    final tx = 2 * (qy * vz - qz * vy);
    final ty = 2 * (qz * vx - qx * vz);
    final tz = 2 * (qx * vy - qy * vx);
    return (
      vx + qw * tx + (qy * tz - qz * ty),
      vy + qw * ty + (qz * tx - qx * tz),
      vz + qw * tz + (qx * ty - qy * tx),
    );
  }

  /// (vx, vy, vz) turned back by its rotation.
  (double, double, double) rotateInverse(double vx, double vy, double vz) {
    final ix = -qx, iy = -qy, iz = -qz;
    final tx = 2 * (iy * vz - iz * vy);
    final ty = 2 * (iz * vx - ix * vz);
    final tz = 2 * (ix * vy - iy * vx);
    return (
      vx + qw * tx + (iy * tz - iz * ty),
      vy + qw * ty + (iz * tx - ix * tz),
      vz + qw * tz + (ix * ty - iy * tx),
    );
  }
}

/// A small, fast random sequence (xorshift), one per effect, so an effect
/// plays the same from the same seed.
final class _Random {
  _Random(int seed) : _state = (seed == 0 ? 0x9E3779B9 : seed) & 0xFFFFFFFF;

  int _state;

  /// A number in [0, 1).
  double next() {
    var x = _state;
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    _state = x & 0xFFFFFFFF;
    return (_state & 0xFFFFFF) / 0x1000000;
  }
}
