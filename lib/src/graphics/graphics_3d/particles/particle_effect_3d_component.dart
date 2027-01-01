import 'package:just_dart/just_dart.dart' show Vector3;

import '../../../ecs/ecs.dart';
import 'particles_3d.dart';

/// Plays a particle effect (`*.particles.json`) on its entity: a torch's
/// flame, a chimney's smoke, a fountain. The effect follows the entity,
/// turned and placed as it is (its forward, +Z, the way a cone points).
///
/// One-off effects (a shot's flash, a hit's sparks) are better played from
/// game code: `world.context.particles3D?.play(path, at: …)`.
class ParticleEffect3DComponent extends Component {
  /// Plays [effect].
  ParticleEffect3DComponent({
    this.effect = '',
    this.playing = true,
    this.scale = 1,
    this.speed = 1,
    this.destroyWhenDone = false,
  });

  /// The effect file it plays.
  String effect;

  /// Whether it lets particles out; false stops it (those alive play out),
  /// true starts it again once it has ended.
  bool playing;

  /// Its size: 1 as made.
  double scale;

  /// How fast it runs: 1 as made.
  double speed;

  /// Whether its entity is destroyed once an effect that does not loop
  /// has played out.
  bool destroyWhenDone;

  int _restarts = 0;

  /// Starts it again from the beginning.
  void restart() => _restarts++;

  /// What plays it, while its entity is in a world with 3-D particles.
  ParticleEffectInstance3D? get instance => _instance;
  ParticleEffectInstance3D? _instance;
  String _playingPath = '';
  int _seenRestarts = 0;
  bool _wasPlaying = true;
}

/// Runs the 3-D particles each step ([Particles3D.step]): the effects game
/// code played, and those [ParticleEffect3DComponent]s keep playing — made
/// when one appears, moved with its entity, taken away when it goes.
///
/// `Graphics3D` adds it; it reads the world's [ContextParticles3D.particles3D],
/// and casts rays for particles through the world's ground probe (3-D
/// physics' queries, [ContextGroundProbe3D.groundProbe3D]).
class Particles3DSystem extends System {
  /// Runs [particles].
  Particles3DSystem(this.particles);

  /// What it runs.
  final Particles3D particles;

  final Map<ParticleEffect3DComponent, Entity> _known = Map.identity();
  final List<ParticleEffect3DComponent> _gone = [];
  World? _world;
  GroundProbe3D? _probe;
  final Vector3 _down = Vector3(0, 1, 0);

  @override
  int get priority => SystemPriorities.particles;

  @override
  List<Type> get requiredComponents => const [ParticleEffect3DComponent];

  @override
  void update(double deltaTime) {
    if (!identical(world, _world)) {
      // Another world: what the last one played goes.
      _world = world;
      particles.clear();
      _known.clear();
    }
    final probe = world.context.groundProbe3D;
    if (!identical(probe, _probe)) {
      // Through 3-D physics' rays when the engine has them: the ground
      // under an effect, and the world particles collide with.
      _probe = probe;
      if (probe == null) {
        particles
          ..groundProbe = null
          ..raycast = null;
      } else {
        particles
          ..groundProbe = ((from, distance) =>
              probe.cast(from, _down, distance))
          ..raycast = ((from, direction, distance, layers) =>
              probe.cast(from, direction, distance, layerMask: layers));
      }
    }
    _follow();
    particles.step(deltaTime);
    _finish();
  }

  void _follow() {
    final seen = <ParticleEffect3DComponent>{};
    for (final archetype in world.queryArchetypes(const [
      ParticleEffect3DComponent,
    ])) {
      final column = archetype.getColumn(ParticleEffect3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final c = column[row] as ParticleEffect3DComponent;
        final entity = archetype.entityAt(row);
        seen.add(c);
        _known[c] = entity;
        final active = entity.isActiveInHierarchy;
        var instance = c._instance;
        if (instance != null && c.effect != c._playingPath) {
          particles.remove(instance);
          instance = c._instance = null;
        }
        if (c.effect.isEmpty) continue;
        if (instance == null) {
          instance = c._instance = particles.add(
            c.effect,
            scale: c.scale,
            follow: entity,
          );
          c
            .._playingPath = c.effect
            .._seenRestarts = c._restarts
            .._wasPlaying = true;
          if (!c.playing || !active) instance.stop();
        }
        instance
          ..scale = c.scale
          ..speed = c.speed
          ..follow = entity;
        final playing = c.playing && active;
        if (c._restarts != c._seenRestarts ||
            (playing && !c._wasPlaying && instance.isFinished)) {
          c._seenRestarts = c._restarts;
          instance.restart();
          if (!playing) instance.stop();
        } else if (!playing && c._wasPlaying) {
          instance.stop();
        } else if (playing && !c._wasPlaying && !instance.isFinished) {
          instance.restart();
        }
        c._wasPlaying = playing;
      }
    }
    _gone.clear();
    for (final c in _known.keys) {
      if (!seen.contains(c)) _gone.add(c);
    }
    for (final c in _gone) {
      final i = c._instance;
      if (i != null) particles.remove(i);
      c._instance = null;
      _known.remove(c);
    }
  }

  void _finish() {
    for (final e in _known.entries) {
      final c = e.key;
      final i = c._instance;
      if (!c.destroyWhenDone || i == null || !i.isFinished || !i.isReady) {
        continue;
      }
      if (e.value.isAlive) world.commands.destroy(e.value);
    }
  }
}

/// An engine's 3-D particles, on its [EngineContext].
extension ContextParticles3D on EngineContext {
  /// What runs and draws 3-D particle effects; null without `Graphics3D`.
  Particles3D? get particles3D => slot(_key, _Particles.new).particles;

  set particles3D(Particles3D? particles) =>
      slot(_key, _Particles.new).particles = particles;
}

final class _Particles {
  Particles3D? particles;
}

final Object _key = Object();
