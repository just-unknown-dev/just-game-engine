// The 3-D particle extras: effects outside the view are not written (but
// still light it); trails take points as their particles move, face the
// camera, taper and fade along their length, and fade out after their
// particles are gone; particles colliding with the world bounce off what a
// ray finds, within a budget of rays a step that every such particle shares
// in turn, and a tracer ends where it hits; soft particles carry their
// softness at high quality only; and mesh particles are written into one
// streamed batch per mesh, as large across as their size, sharing it
// between effects — the built-in meshes and a model's.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show
        NullGpuDevice,
        ParticleDraw3D,
        rendererNullShaders,
        kBatchInstanceFloats,
        kParticleFloats,
        kRibbonVertexFloats;

import 'fixtures.dart';

ParticleEffects3D _library(Map<String, ParticleEffectFile> files) =>
    ParticleEffects3D((path) async {
      final f = files[path];
      if (f == null) throw StateError('no $path');
      return Uint8List.fromList(utf8.encode(f.encode()));
    });

ParticleEffectFile _one(ParticleEmitterSpec e) =>
    ParticleEffectFile(emitters: [e]);

const _step = 1 / 60;

/// A view from [eye] looking at [target], 60° high, square.
Render3DView _view(Vector3 eye, Vector3 target) {
  final v = Render3DView()
    ..width = 100
    ..height = 100;
  v.lookAt(eye, target);
  v.projection.setPerspectiveYDown(math.pi / 3, 1, 0.1, 500);
  return v;
}

/// A wall across +Z at [z], facing back down -Z: what a ray going +Z
/// from in front of it hits.
ParticleRaycast3D _wallAt(double z, {List<int>? casts}) =>
    (from, direction, distance, layers) {
      casts?.add(layers);
      if (direction.z <= 1e-9) return null;
      final t = (z - from.z) / direction.z;
      if (t < 0 || t > distance) return null;
      return (
        point: Vector3(from.x + direction.x * t, from.y + direction.y * t, z),
        normal: Vector3(0, 0, -1),
      );
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Particles3D particles;

  Future<void> setUpWith(
    Map<String, ParticleEffectFile> files, {
    ParticleQuality3D quality = ParticleQuality3D.high,
  }) async {
    particles = Particles3D(effects: _library(files), quality: quality);
    await particles.effects.preload(files.keys);
  }

  void run(double seconds) {
    for (var t = 0.0; t < seconds - 1e-9; t += _step) {
      particles.step(_step);
    }
  }

  group('frustum culling', () {
    const still = ParticleEmitterSpec(
      loop: true,
      rate: ParticleRange(60),
      lifetime: ParticleRange(1),
      speed: ParticleRange(0),
    );

    test('an effect out of view is not written; one in view is', () async {
      await setUpWith({
        'fx': ParticleEffectFile(
          emitters: const [still],
          light: const ParticleLightSpec(duration: 100),
        ),
      });
      particles
        ..play('fx', at: Vector3(0, 0, 10)) // ahead
        ..play('fx', at: Vector3(0, 0, -10)) // behind
        ..play('fx', at: Vector3(40, 0, 10)); // far off to the side
      run(0.5);
      final scene = Render3DScene();
      particles.writeScene(scene, _view(Vector3.zero(), Vector3(0, 0, 1)), 1);
      expect(particles.frustumCulled, 2);
      expect(scene.particles.single.count, particles.liveParticles ~/ 3);
      // Their lights still light what is in view.
      final lights = <Punctual3DLight>[];
      particles.writeLights(lights, 1);
      expect(lights, hasLength(3));
      // Turned round, the camera sees the one behind it.
      particles.writeScene(scene, _view(Vector3.zero(), Vector3(0, 0, -1)), 1);
      expect(particles.frustumCulled, 2);
      expect(scene.particles.single.data[2], lessThan(0));
    });

    test('without a projection nothing is culled', () async {
      await setUpWith({'fx': _one(still)});
      particles.play('fx', at: Vector3(0, 0, -10));
      run(0.5);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3.zero(), 1);
      expect(particles.frustumCulled, 0);
      expect(draws.single.count, particles.liveParticles);
    });

    test("an effect's own space is placed with it; a fast particle's last "
        'place counts', () async {
      await setUpWith({
        'local': _one(still.copyWith(space: ParticleSpace.local)),
        'fast': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(1))],
            lifetime: ParticleRange(1),
            speed: ParticleRange(600), // 10 m a step, along +Z
          ),
        ),
      });
      final local = particles.play('local', at: Vector3(0, 0, 10));
      run(0.2);
      final view = _view(Vector3.zero(), Vector3(0, 0, 1));
      final scene = Render3DScene();
      particles.writeScene(scene, view, 1);
      expect(particles.frustumCulled, 0);
      local.moveTo(Vector3(0, 0, -10));
      run(0.1);
      particles.writeScene(scene, view, 1);
      expect(particles.frustumCulled, 1);
      particles.clear();
      // Born behind the camera, a step later 10 m in front: drawn between.
      particles.play('fast', at: Vector3(0, 0, -6));
      particles.step(_step);
      particles.writeScene(scene, view, 0.5);
      expect(particles.frustumCulled, 0);
    });
  });

  group('trails', () {
    const streak = ParticleEmitterSpec(
      name: 'streak',
      bursts: [ParticleBurst(count: ParticleRange(1))],
      lifetime: ParticleRange(0.5),
      speed: ParticleRange(6), // along +Z
      size: ParticleRange(0.2),
      intensity: ParticleRange(2),
      trail: ParticleTrailSpec(
        lifetime: 0.25,
        minDistance: 0.1,
        maxPoints: 32,
        drawParticle: false,
      ),
    );

    test('a trail takes points as its particle moves, and faces the '
        'camera', () async {
      await setUpWith({'fx': _one(streak)});
      particles.play('fx');
      run(0.2);
      final scene = Render3DScene();
      // Seen from the side: the trail runs along Z, so it is wide in Y.
      particles.writeScene(
        scene,
        _view(Vector3(10, 0, 0.6), Vector3(0, 0, 0.6)),
        1,
      );
      expect(scene.particles, isEmpty, reason: 'only the trail is drawn');
      final ribbon = scene.ribbons.single;
      expect(particles.trailSegments, greaterThan(5));
      expect(ribbon.vertexCount, particles.trailSegments * 6);
      final d = ribbon.data;
      // The head's first two vertices: across in ±Y, at the particle.
      final y0 = d[1], y1 = d[kRibbonVertexFloats + 1];
      expect(y0, closeTo(-y1, 1e-6));
      expect((y0 - y1).abs(), closeTo(0.2, 1e-3), reason: 'full width');
      expect(d[0], closeTo(0, 1e-6));
      expect(d[2], closeTo(6 * 0.2, 0.11));
      // Light added: alpha 0, colour twice as bright at the head.
      expect(d[8], 0);
      expect(d[5], closeTo(2, 1e-6));
      // Along it: narrower and dimmer toward the end.
      final last = (ribbon.vertexCount - 1) * kRibbonVertexFloats;
      expect((d[last + 1]).abs(), lessThan(0.1));
      expect(d[last + 5], lessThan(1));
    });

    test('a trail fades out after its particle is gone; then the effect '
        'ends', () async {
      await setUpWith({
        'fx': _one(
          streak.copyWith(duration: 0.05, lifetime: const ParticleRange(0.1)),
        ),
      });
      final fx = particles.play('fx');
      run(0.15);
      expect(particles.liveParticles, 0);
      expect(fx.isFinished, isFalse, reason: 'its trail still shows');
      final scene = Render3DScene();
      particles.writeScene(
        scene,
        _view(Vector3(10, 0, 0.3), Vector3(0, 0, 0.3)),
        1,
      );
      expect(scene.ribbons.single.vertexCount, greaterThan(0));
      run(0.3);
      expect(fx.isFinished, isTrue);
      particles.writeScene(
        scene,
        _view(Vector3(10, 0, 0.3), Vector3(0, 0, 0.3)),
        1,
      );
      expect(scene.ribbons, isEmpty);
    });

    test('a trail in the effect\'s own space moves with it; the draws are '
        'reused', () async {
      await setUpWith({
        'fx': _one(
          streak.copyWith(
            space: ParticleSpace.local,
            lifetime: const ParticleRange(5),
            trail: const ParticleTrailSpec(lifetime: 5, minDistance: 0.05),
          ),
        ),
      });
      final fx = particles.play('fx');
      run(0.2);
      final view = _view(Vector3(10, 0, 0.6), Vector3(0, 0, 0.6));
      final scene = Render3DScene();
      particles.writeScene(scene, view, 1);
      final first = scene.ribbons.single;
      final before = first.data[2];
      fx.moveTo(Vector3(0, 3, 0));
      run(_step);
      particles.writeScene(scene, view, 1);
      expect(identical(scene.ribbons.single, first), isTrue);
      expect(first.data[1], closeTo(3, 0.15), reason: 'moved with it');
      expect(first.data[2], greaterThan(before));
      // With its particle drawn too.
      expect(scene.particles.single.count, 1);
    });
  });

  group('world collision', () {
    const spray = ParticleEmitterSpec(
      maxParticles: 400,
      bursts: [ParticleBurst(count: ParticleRange(200))],
      shape: ParticleShapeSpec(kind: ParticleShapeKind.box, size: (2, 2, 1)),
      lifetime: ParticleRange(3),
      speed: ParticleRange(10), // along +Z
      collision: ParticleCollisionSpec(
        mode: ParticleCollisionMode.world,
        bounce: 0.5,
        friction: 0,
        layers: 0x0003,
      ),
    );

    test(
      'particles bounce off what a ray finds, within the ray budget',
      () async {
        await setUpWith(
          {'fx': _one(spray)},
          quality: const ParticleQuality3D(
            level: ParticleQualityLevel.high,
            emission: 1,
            maxParticles: 1000,
            raysPerStep: 16,
          ),
        );
        final casts = <int>[];
        particles.raycast = _wallAt(5, casts: casts);
        particles.play('fx');
        var most = 0;
        var deepest = -double.infinity;
        for (var s = 0; s < 90; s++) {
          casts.clear();
          particles.step(_step);
          most = math.max(most, particles.raysCast);
          final draws = <ParticleDraw3D>[];
          particles.writeDraws(draws, Matrix4.identity(), Vector3.zero(), 1);
          for (var i = 0; i < draws.single.count; i++) {
            deepest = math.max(
              deepest,
              draws.single.data[i * kParticleFloats + 2],
            );
          }
        }
        expect(most, lessThanOrEqualTo(16));
        expect(casts.toSet(), {0x0003}, reason: 'its layers');
        expect(deepest, lessThanOrEqualTo(5.0 + 1e-3));
        // Bounced: on their way back, at half the speed.
        final draws = <ParticleDraw3D>[];
        particles.writeDraws(draws, Matrix4.identity(), Vector3.zero(), 1);
        expect(draws.single.count, 200);
        var back = 0;
        for (var i = 0; i < 200; i++) {
          if (draws.single.data[i * kParticleFloats + 2] < 4.9) back++;
        }
        expect(back, 200);
      },
    );

    test('a tracer ends where it hits, its trail fading there', () async {
      await setUpWith({
        'tracer': _one(
          const ParticleEmitterSpec(
            duration: 0.01,
            bursts: [ParticleBurst(count: ParticleRange(1))],
            lifetime: ParticleRange(1),
            speed: ParticleRange(300),
            collision: ParticleCollisionSpec(
              mode: ParticleCollisionMode.world,
              bounce: 0,
              lifeLoss: 1,
            ),
            trail: ParticleTrailSpec(lifetime: 0.1, minDistance: 0.5),
          ),
        ),
      });
      particles.raycast = _wallAt(20);
      final fx = particles.play('tracer');
      var steps = 0;
      do {
        particles.step(_step);
        steps++;
        final draws = <ParticleDraw3D>[];
        particles.writeDraws(draws, Matrix4.identity(), Vector3.zero(), 1);
        if (draws.isNotEmpty) {
          expect(draws.single.data[2], lessThanOrEqualTo(20 + 1e-3));
        }
      } while (particles.liveParticles > 0 && steps < 60);
      // 20 m at 300 m/s is four steps, and a step to die.
      expect(steps, inInclusiveRange(4, 6));
      expect(fx.isFinished, isFalse, reason: 'the trail fades');
      run(0.12);
      expect(fx.isFinished, isTrue);
    });

    test('the budget holds however many effects play, and each takes its '
        'turn', () async {
      const one = ParticleEmitterSpec(
        duration: 0.01,
        bursts: [ParticleBurst(count: ParticleRange(1))],
        lifetime: ParticleRange(5),
        speed: ParticleRange(2),
        collision: ParticleCollisionSpec(mode: ParticleCollisionMode.world),
      );
      await setUpWith(
        {'one': _one(one)},
        quality: const ParticleQuality3D(
          level: ParticleQualityLevel.high,
          emission: 1,
          maxParticles: 1000,
          raysPerStep: 4,
        ),
      );
      final seen = <int, int>{};
      var reach = 0.0;
      particles.raycast = (from, direction, distance, layers) {
        seen.update(from.x.round(), (n) => n + 1, ifAbsent: () => 1);
        reach = math.max(reach, distance);
        return null;
      };
      // Three: fewer than the budget, a ray each every step.
      for (var k = 0; k < 3; k++) {
        particles.play('one', at: Vector3(k.toDouble(), 0, 0));
      }
      run(10 * _step);
      expect(particles.raysCast, 3);
      expect(seen.values.toSet(), {10});
      // Twenty more: never more than 4 a step, and every one has its turn
      // — each ray looking as many steps ahead as it lasts.
      particles.clear();
      seen.clear();
      reach = 0;
      for (var k = 0; k < 20; k++) {
        particles.play('one', at: Vector3(k * 10.0, 0, 0));
      }
      for (var step = 0; step < 30; step++) {
        particles.step(_step);
        expect(particles.raysCast, lessThanOrEqualTo(4));
      }
      expect(seen.keys.toSet(), {for (var k = 0; k < 20; k++) k * 10});
      expect(reach, greaterThan(2 * _step * 5), reason: '5 steps ahead');
    });

    test('without a raycast they pass through', () async {
      await setUpWith({'fx': _one(spray)});
      particles.play('fx');
      run(1);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3.zero(), 1);
      expect(draws.single.data[2], greaterThan(5));
      expect(particles.raysCast, 0);
    });
  });

  group('soft particles', () {
    test('a softness is written at high quality only', () async {
      await setUpWith({
        'smoke': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(3))],
            lifetime: ParticleRange(1),
            render: ParticleRenderSpec(
              blend: ParticleBlend.alpha,
              softness: 0.4,
            ),
          ),
        ),
      });
      particles.play('smoke', scale: 2);
      particles.step(_step);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -5), 1);
      expect(draws.single.soft, isTrue);
      expect(draws.single.data[18], closeTo(0.4, 1e-6), reason: 'world space');
      particles.quality = ParticleQuality3D.medium;
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -5), 1);
      expect(draws.single.soft, isFalse);
      expect(draws.single.data[18], 0);
    });
  });

  group('mesh particles, in an engine', () {
    late Engine engine;
    late Graphics3D service;
    const chunks = ParticleEmitterSpec(
      name: 'chunks',
      bursts: [ParticleBurst(count: ParticleRange(6))],
      lifetime: ParticleRange(2),
      speed: ParticleRange(0),
      size: ParticleRange(0.3),
      rotation: ParticleRange(0, 360),
      spin: ParticleRange(90),
      render: ParticleRenderSpec(mesh: ParticleMeshSpec(castShadows: true)),
    );

    setUp(() async {
      service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      engine = Engine(
        config: EngineConfig(services: [service]),
        context: EngineContext(bundle: TestBundle({cubePath: cubeGlb()})),
      );
      await engine.initialize();
      service.particles.quality = ParticleQuality3D.high;
    });
    tearDown(() => engine.dispose());

    test('one streamed batch per mesh, shared by effects, as large across '
        'as their size', () async {
      final particles = service.particles;
      particles.effects
        ..put('a', _one(chunks))
        ..put('b', _one(chunks))
        ..put(
          'brass',
          _one(
            chunks.copyWith(
              render: const ParticleRenderSpec(
                mesh: ParticleMeshSpec(mesh: 'casing', color: 0xFFC8A040),
              ),
            ),
          ),
        );
      particles
        ..play('a', at: Vector3(0, 0, 5))
        ..play('b', at: Vector3(1, 0, 5))
        ..play('brass', at: Vector3(-1, 0, 5));
      particles.step(_step);
      final scene = Render3DScene();
      particles.writeScene(scene, _view(Vector3.zero(), Vector3(0, 0, 1)), 1);
      expect(scene.particles, isEmpty, reason: 'no quads for meshes');
      expect(scene.particleMeshes, hasLength(2));
      final shared = scene.particleMeshes.firstWhere((b) => b.count == 12);
      expect(shared.streamed, isTrue);
      expect(shared.castShadows, isTrue);
      expect(particles.meshesDrawn, 18);
      // Each instance: placed at its particle, its axes 0.3 long.
      final d = shared.data;
      for (var i = 0; i < 12; i++) {
        final o = i * kBatchInstanceFloats;
        final x = math.sqrt(
          d[o] * d[o] + d[o + 1] * d[o + 1] + d[o + 2] * d[o + 2],
        );
        expect(x, closeTo(0.3, 1e-4));
        expect(d[o + 14], closeTo(5, 1e-4));
      }
      expect(shared.bounds.max.x, greaterThan(1));
      // Spinning: the next frame turns them.
      final before = d[0];
      particles.step(_step);
      particles.writeScene(scene, _view(Vector3.zero(), Vector3(0, 0, 1)), 1);
      expect(
        scene.particleMeshes.firstWhere((b) => b.count == 12).data[0],
        isNot(before),
      );
    });

    test("a model's mesh, once loaded, as large across as its size", () async {
      final particles = service.particles;
      particles.effects.put(
        'cubes',
        _one(
          chunks.copyWith(
            spin: const ParticleRange(0),
            rotation: const ParticleRange(0),
            render: const ParticleRenderSpec(
              mesh: ParticleMeshSpec(model: cubePath, mesh: ''),
            ),
          ),
        ),
      );
      particles.play('cubes', at: Vector3(0, 0, 5));
      particles.step(_step);
      final scene = Render3DScene();
      final view = _view(Vector3.zero(), Vector3(0, 0, 1));
      particles.writeScene(scene, view, 1);
      expect(scene.particleMeshes, isEmpty, reason: 'still loading');
      await service.models.load(cubePath);
      await pumpEventQueue();
      particles.writeScene(scene, view, 1);
      final batch = scene.particleMeshes.single;
      expect(batch.count, 6);
      expect(batch.castShadows, isFalse);
      // Unturned: the cube (1 across) scaled to 0.3.
      expect(batch.data[0], closeTo(0.3, 1e-4));
      expect(batch.data[5], closeTo(0.3, 1e-4));
    });

    test(
      'the scene renderer writes trails and meshes into its scene',
      () async {
        final particles = service.particles;
        particles.effects.put(
          'both',
          ParticleEffectFile(
            emitters: [
              chunks,
              const ParticleEmitterSpec(
                name: 'streak',
                bursts: [ParticleBurst(count: ParticleRange(2))],
                lifetime: ParticleRange(1),
                speed: ParticleRange(4),
                trail: ParticleTrailSpec(),
              ),
            ],
          ),
        );
        particles.play('both', at: Vector3(0, 0, 0));
        for (var i = 0; i < 10; i++) {
          particles.step(_step);
        }
        service.sceneRenderer.update(frameView(eye: Vector3(0, 0, -10)));
        final scene = service.sceneRenderer.scene;
        expect(scene.particleMeshes.single.count, 6);
        expect(scene.ribbons.single.vertexCount, greaterThan(0));
        expect(scene.particles.single.count, 2);
      },
    );
  });
}
