/// 2-D particles a scene saves: an emitter made from settings.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'particle_emitter.dart';
import 'particle_emitter_component.dart';

/// What each particle of a [Particles2DComponent] is drawn as.
enum Particle2DShape {
  /// A round dot.
  circle,

  /// A square.
  square,

  /// A triangle.
  triangle,

  /// A five-pointed star.
  star,

  /// A streak along the way it moves, as wide as its size.
  streak,
}

/// Particles on an entity, from settings a scene saves and an editor
/// edits: the [ParticleEmitter] is made from them, and made again when one
/// changes (its particles with it) — except [rate], which a running
/// emitter takes as it is.
///
/// Filed as a [ParticleEmitterComponent]: [ParticleSystem] (not a default
/// system: add it once) runs it, `RenderSystem` draws it. Particles are
/// born at the entity and move in the world; they don't follow it after.
///
/// Angles are in radians, as the emitter's are: 0 to the right (+X),
/// `pi / 2` down (+Y); an editor shows them in degrees. Sizes, speeds and
/// [gravity] are in world units.
///
/// ```dart
/// world.createEntityWithComponents([
///   TransformComponent(position: Vector3(0, 300, 0)),
///   Particles2DComponent(
///     rate: 40,
///     direction: -math.pi / 2, // up
///     spread: 0.5,
///     speed: 160,
///     gravity: const Offset(0, 240),
///     startColor: const Color(0xFFFFC94D),
///     endColor: const Color(0x00FF4D4D),
///   ),
/// ]);
/// ```
class Particles2DComponent extends ParticleEmitterComponent {
  /// Particles with these settings; the defaults are a gentle white spray
  /// upwards.
  Particles2DComponent({
    int maxParticles = 200,
    double rate = 30,
    int burst = 0,
    double duration = 0,
    double prewarm = 0,
    double lifetime = 1,
    double lifetimeVariation = 0.2,
    double direction = -math.pi / 2,
    double spread = math.pi / 4,
    double speed = 80,
    double speedVariation = 20,
    double spin = 0,
    double spinVariation = 0,
    double startSize = 8,
    double endSize = 2,
    double sizeVariation = 2,
    Color startColor = const Color(0xFFFFFFFF),
    Color endColor = const Color(0x00FFFFFF),
    Particle2DShape shape = Particle2DShape.circle,
    Offset gravity = Offset.zero,
    double drag = 0,
    double areaWidth = 0,
    double areaHeight = 0,
    super.syncPositionFromTransform,
    super.removeEntityWhenComplete,
  }) : _maxParticles = maxParticles,
       _rate = rate,
       _burst = burst,
       _duration = duration,
       _prewarm = prewarm,
       _lifetime = lifetime,
       _lifetimeVariation = lifetimeVariation,
       _direction = direction,
       _spread = spread,
       _speed = speed,
       _speedVariation = speedVariation,
       _spin = spin,
       _spinVariation = spinVariation,
       _startSize = startSize,
       _endSize = endSize,
       _sizeVariation = sizeVariation,
       _startColor = startColor,
       _endColor = endColor,
       _shape = shape,
       _gravity = gravity,
       _drag = drag,
       _areaWidth = areaWidth,
       _areaHeight = areaHeight,
       super.built();

  // ── Emission ─────────────────────────────────────────────────────────────

  /// The most particles alive at once.
  int get maxParticles => _maxParticles;
  set maxParticles(int v) => _set(_maxParticles != v, () => _maxParticles = v);
  int _maxParticles;

  /// Particles born a second. Taken by a running emitter as it is: set it
  /// to 0 to stop a stream and back to start it again.
  double get rate => _rate;
  set rate(double v) {
    _rate = v;
    final running = builtEmitter;
    if (running != null) running.emissionRate = math.max(0, v);
  }

  double _rate;

  /// Particles sent out at once when it starts (and on [play]).
  int get burst => _burst;
  set burst(int v) => _set(_burst != v, () => _burst = v);
  int _burst;

  /// Seconds it emits for; 0 for as long as it is there.
  double get duration => _duration;
  set duration(double v) => _set(_duration != v, () => _duration = v);
  double _duration;

  /// Seconds run through before its first frame, so a stream is already
  /// flowing when it appears: falling snow, drifting dust.
  double get prewarm => _prewarm;
  set prewarm(double v) => _set(_prewarm != v, () => _prewarm = v);
  double _prewarm;

  // ── Each particle ────────────────────────────────────────────────────────

  /// Seconds each particle lives.
  double get lifetime => _lifetime;
  set lifetime(double v) => _set(_lifetime != v, () => _lifetime = v);
  double _lifetime;

  /// How much longer or shorter a particle may live, either way.
  double get lifetimeVariation => _lifetimeVariation;
  set lifetimeVariation(double v) =>
      _set(_lifetimeVariation != v, () => _lifetimeVariation = v);
  double _lifetimeVariation;

  /// The way particles set off, in radians: 0 right, `pi / 2` down,
  /// `-pi / 2` up.
  double get direction => _direction;
  set direction(double v) => _set(_direction != v, () => _direction = v);
  double _direction;

  /// How wide the fan they set off in is, in radians; `2 * pi` every way.
  double get spread => _spread;
  set spread(double v) => _set(_spread != v, () => _spread = v);
  double _spread;

  /// How fast particles set off, in world units a second.
  double get speed => _speed;
  set speed(double v) => _set(_speed != v, () => _speed = v);
  double _speed;

  /// How much faster or slower a particle may set off, either way.
  double get speedVariation => _speedVariation;
  set speedVariation(double v) =>
      _set(_speedVariation != v, () => _speedVariation = v);
  double _speedVariation;

  /// How fast particles turn, in radians a second.
  double get spin => _spin;
  set spin(double v) => _set(_spin != v, () => _spin = v);
  double _spin;

  /// How much faster or slower a particle may turn, either way.
  double get spinVariation => _spinVariation;
  set spinVariation(double v) =>
      _set(_spinVariation != v, () => _spinVariation = v);
  double _spinVariation;

  /// A particle's size when born, in world units.
  double get startSize => _startSize;
  set startSize(double v) => _set(_startSize != v, () => _startSize = v);
  double _startSize;

  /// A particle's size when it dies.
  double get endSize => _endSize;
  set endSize(double v) => _set(_endSize != v, () => _endSize = v);
  double _endSize;

  /// How much bigger or smaller a particle may be born, either way.
  double get sizeVariation => _sizeVariation;
  set sizeVariation(double v) =>
      _set(_sizeVariation != v, () => _sizeVariation = v);
  double _sizeVariation;

  /// A particle's colour when born; it turns into [endColor] as it lives.
  Color get startColor => _startColor;
  set startColor(Color v) => _set(_startColor != v, () => _startColor = v);
  Color _startColor;

  /// A particle's colour when it dies: see-through to fade it out.
  Color get endColor => _endColor;
  set endColor(Color v) => _set(_endColor != v, () => _endColor = v);
  Color _endColor;

  /// What each particle is drawn as.
  Particle2DShape get shape => _shape;
  set shape(Particle2DShape v) => _set(_shape != v, () => _shape = v);
  Particle2DShape _shape;

  // ── Forces and area ──────────────────────────────────────────────────────

  /// A pull on every particle, in world units a second per second; +Y is
  /// down.
  Offset get gravity => _gravity;
  set gravity(Offset v) => _set(_gravity != v, () => _gravity = v);
  Offset _gravity;

  /// How quickly particles slow down: at 1 one keeps about a third of its
  /// speed after a second, at 4 a fiftieth; 0 for not at all.
  double get drag => _drag;
  set drag(double v) => _set(_drag != v, () => _drag = v);
  double _drag;

  /// How wide the area particles are born in is, centred on the entity;
  /// 0 for its position itself.
  double get areaWidth => _areaWidth;
  set areaWidth(double v) => _set(_areaWidth != v, () => _areaWidth = v);
  double _areaWidth;

  /// How high the area particles are born in is.
  double get areaHeight => _areaHeight;
  set areaHeight(double v) => _set(_areaHeight != v, () => _areaHeight = v);
  double _areaHeight;

  // ── Running ──────────────────────────────────────────────────────────────

  ParticleEmitter? _built;
  bool _starting = true;

  /// The emitter, if it has been made since the settings last changed;
  /// reading [emitter] makes it.
  ParticleEmitter? get builtEmitter => _built;

  /// Starts it again: its particles cleared, [burst] sent out, and it
  /// emits for [duration] once more. For a one-shot effect kept on an
  /// entity and set off when something happens.
  void play() {
    emitter.reset();
    _starting = true;
  }

  /// Sends [count] particles out at once.
  void emit(int count) => emitter.burst(count);

  void _set(bool changed, void Function() write) {
    if (!changed) return;
    write();
    _built = null;
    _starting = true;
    rebuildEmitter();
  }

  @override
  ParticleEmitter buildEmitter() {
    final size = math.max(0.5, _startSize);
    final at = Size(math.max(0, _areaWidth), math.max(0, _areaHeight));
    final made = ParticleEmitter(
      maxParticles: math.max(1, _maxParticles),
      emissionRate: math.max(0, _rate),
      particleLifetime: math.max(0.01, _lifetime),
      lifetimeVariation: math.max(0, _lifetimeVariation),
      startSize: size,
      endSize: math.max(0, _endSize),
      sizeVariation: math.max(0, _sizeVariation),
      startColor: _startColor,
      endColor: _endColor,
      emissionAngle: _direction,
      emissionSpread: _spread.clamp(0, math.pi * 2),
      speed: _speed,
      speedVariation: math.max(0, _speedVariation),
      angularVelocity: _spin,
      angularVelocityVariation: math.max(0, _spinVariation),
      duration: _duration > 0 ? _duration : null,
      spawnArea: at,
      renderer: switch (_shape) {
        Particle2DShape.circle => CircleParticleRenderer(),
        Particle2DShape.square => SquareParticleRenderer(),
        Particle2DShape.triangle => TriangleParticleRenderer(),
        Particle2DShape.star => StarParticleRenderer(),
        Particle2DShape.streak => LineParticleRenderer(strokeWidth: size),
      },
      forces: [
        if (_gravity != Offset.zero) GravityForce(_gravity),
        if (_drag > 0) DragForce(coefficient: _drag),
      ],
    );
    _built = made;
    return made;
  }

  @override
  void advance(double deltaTime) {
    final e = emitter;
    if (_starting) {
      _starting = false;
      if (_burst > 0) e.burst(_burst);
      // Run through the warm-up in thirtieths of a second: what a stream
      // would have done had it been there all along.
      var left = math.min(_prewarm, 30.0);
      while (left > 0) {
        final step = math.min(left, 1 / 30);
        e.update(step);
        left -= step;
      }
    }
    e.update(deltaTime);
  }
}
