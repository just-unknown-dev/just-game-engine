// 3-D particles: bursts and rates let out what they say, scaled by the
// quality and held to its budget; gravity, drag and bounces; particles in the
// effect's space follow it, those in the world stay; sub-emitters fire; a
// one-shot ends, is kept and played again; effects beyond their cull
// distance don't play; lights shine while they last; drawing writes each
// particle premultiplied, smoke back to front, sparks stretched; and in an
// engine, a component plays its effect on its entity, the scene renderer
// draws it, and scenes save it.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show NullGpuDevice, rendererNullShaders, ParticleDraw3D, kParticleFloats;

import 'fixtures.dart';

/// Effects served from memory.
ParticleEffects3D _library(Map<String, ParticleEffectFile> files) =>
    ParticleEffects3D((path) async {
      final f = files[path];
      if (f == null) throw StateError('no $path');
      return Uint8List.fromList(utf8.encode(f.encode()));
    });

ParticleEffectFile _one(ParticleEmitterSpec e, {ParticleLightSpec? light}) =>
    ParticleEffectFile(emitters: [e], light: light);

const _step = 1 / 60;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the simulation', () {
    late Particles3D particles;
    late Map<String, ParticleEffectFile> files;

    Future<void> setUpWith(Map<String, ParticleEffectFile> f) async {
      files = f;
      particles = Particles3D(
        effects: _library(files),
        quality: ParticleQuality3D.high,
      );
      await particles.effects.preload(files.keys);
    }

    void run(double seconds) {
      for (var t = 0.0; t < seconds - 1e-9; t += _step) {
        particles.step(_step);
      }
    }

    test('a burst lets out its count; a one-shot ends and is kept', () async {
      await setUpWith({
        'burst': _one(
          const ParticleEmitterSpec(
            duration: 0.1,
            bursts: [ParticleBurst(count: ParticleRange(12))],
            lifetime: ParticleRange(0.5),
          ),
        ),
      });
      final fx = particles.play('burst', at: Vector3(1, 2, 3));
      particles.step(_step);
      expect(particles.liveParticles, 12);
      run(0.6);
      expect(fx.isFinished, isTrue);
      expect(particles.liveEffects, 0);
      // Played again: the same effect, kept from the last time.
      final again = particles.play('burst');
      expect(identical(again, fx), isTrue);
      particles.step(_step);
      expect(particles.liveParticles, 12);
    });

    test('a rate lets out that many a second, at the quality asked', () async {
      await setUpWith({
        'rate': _one(
          const ParticleEmitterSpec(
            duration: 1,
            maxParticles: 500,
            rate: ParticleRange(120),
            lifetime: ParticleRange(5),
          ),
        ),
      });
      particles.play('rate');
      run(1);
      expect(particles.liveParticles, closeTo(120, 2));
      particles
        ..clear()
        ..quality = ParticleQuality3D.medium;
      particles.play('rate');
      run(1);
      expect(particles.liveParticles, closeTo(120 * 0.65, 2));
    });

    test('the budget holds every effect together', () async {
      await setUpWith({
        'lots': _one(
          const ParticleEmitterSpec(
            maxParticles: 1000,
            bursts: [ParticleBurst(count: ParticleRange(800))],
            lifetime: ParticleRange(5),
          ),
        ),
      });
      particles.quality = const ParticleQuality3D(
        level: ParticleQualityLevel.high,
        emission: 1,
        maxParticles: 1000,
      );
      particles
        ..play('lots')
        ..play('lots');
      particles.step(_step);
      expect(particles.liveParticles, 1000);
    });

    test('an emitter needing a higher quality is not shown', () async {
      await setUpWith({
        'extra': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(5))],
            minQuality: ParticleQualityLevel.high,
          ),
        ),
      });
      particles.quality = ParticleQuality3D.medium;
      particles.play('extra');
      particles.step(_step);
      expect(particles.liveParticles, 0);
    });

    test('gravity pulls down (+Y), drag slows', () async {
      await setUpWith({
        'drop': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(1))],
            speed: ParticleRange(0),
            gravity: ParticleRange(1),
            lifetime: ParticleRange(5),
          ),
        ),
        'slow': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(1))],
            speed: ParticleRange(10),
            drag: 2,
            lifetime: ParticleRange(5),
          ),
        ),
      });
      particles.play('drop');
      run(1);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
      // About ½ g t², a step of the fall short of it (born a step in).
      expect(draws.single.data[1], closeTo(0.5 * 9.81, 0.3));
      particles.clear();
      particles.play('slow');
      run(1);
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
      // Forward (+Z) at 10 m/s, slowing by e^-2t: (10 / 2)(1 - e^-2).
      expect(draws.single.data[2], closeTo(5 * (1 - 0.1353), 0.15));
    });

    test('local particles follow the effect; world ones stay', () async {
      ParticleEmitterSpec spec(ParticleSpace space) => ParticleEmitterSpec(
        bursts: const [ParticleBurst(count: ParticleRange(1))],
        speed: const ParticleRange(0),
        lifetime: const ParticleRange(5),
        space: space,
      );
      await setUpWith({
        'local': _one(spec(ParticleSpace.local)),
        'world': _one(spec(ParticleSpace.world)),
      });
      final local = particles.play('local');
      final world = particles.play('world');
      particles.step(_step);
      local.moveTo(Vector3(5, 0, 0));
      world.moveTo(Vector3(5, 0, 0));
      particles.step(_step);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
      final xs = [
        for (var i = 0; i < draws.single.count; i++)
          draws.single.data[i * kParticleFloats],
      ]..sort();
      expect(xs, [0.0, 5.0]);
    });

    test('a scaled effect is bigger, and its particles move further', () async {
      await setUpWith({
        'one': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(1))],
            speed: ParticleRange(1),
            size: ParticleRange(0.1),
            lifetime: ParticleRange(5),
          ),
        ),
      });
      particles.play('one', scale: 3);
      run(1);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
      expect(draws.single.data[3], closeTo(0.3, 1e-6), reason: 'width');
      expect(draws.single.data[2], closeTo(3, 0.1), reason: '3 m/s for 1 s');
    });

    test('sparks bounce off the surface they were played on', () async {
      await setUpWith({
        'sparks': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst(count: ParticleRange(20))],
            shape: ParticleShapeSpec(
              kind: ParticleShapeKind.cone,
              radius: 0,
              angle: 60,
            ),
            speed: ParticleRange(3),
            gravity: ParticleRange(1),
            lifetime: ParticleRange(3),
            collision: ParticleCollisionSpec(
              mode: ParticleCollisionMode.surface,
              bounce: 0.5,
            ),
          ),
        ),
      });
      // A floor at y = 0 facing up (-Y): played facing -Y.
      particles.play('sparks', forward: Vector3(0, -1, 0));
      run(2);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, -5, -10), 1);
      final d = draws.single;
      expect(d.count, 20);
      for (var i = 0; i < d.count; i++) {
        expect(
          d.data[i * kParticleFloats + 1],
          lessThanOrEqualTo(1e-4),
          reason: 'never through the floor',
        );
      }
    });

    test('a sub-emitter fires where each particle dies', () async {
      await setUpWith({
        'pop': const ParticleEffectFile(
          emitters: [
            ParticleEmitterSpec(
              name: 'shell',
              bursts: [ParticleBurst(count: ParticleRange(4))],
              lifetime: ParticleRange(0.2),
              subEmitters: [
                ParticleSubEmitterSpec(
                  emitter: 'bits',
                  count: ParticleRange(3),
                ),
              ],
            ),
            ParticleEmitterSpec(
              name: 'bits',
              triggeredOnly: true,
              lifetime: ParticleRange(1),
            ),
          ],
        ),
      });
      final fx = particles.play('pop');
      particles.step(_step);
      expect(particles.liveParticles, 4);
      run(0.25);
      expect(particles.liveParticles, 12, reason: '3 bits for each shell');
      expect(fx.isFinished, isFalse);
      run(1.1);
      expect(fx.isFinished, isTrue);
    });

    test(
      'a looping prewarmed emitter starts full; stopping lets it end',
      () async {
        await setUpWith({
          'fire': _one(
            const ParticleEmitterSpec(
              loop: true,
              prewarm: true,
              rate: ParticleRange(60),
              lifetime: ParticleRange(0.5),
            ),
          ),
        });
        final fx = particles.play('fire');
        expect(fx.liveParticles, closeTo(30, 3));
        run(2);
        expect(fx.isFinished, isFalse);
        fx.stop();
        run(0.6);
        expect(fx.isFinished, isTrue);
      },
    );

    test('an effect beyond its cull distance does not play', () async {
      await setUpWith({
        'far': const ParticleEffectFile(
          cullDistance: 20,
          emitters: [
            ParticleEmitterSpec(bursts: [ParticleBurst()]),
          ],
        ),
      });
      // The camera is learnt from the first view drawn.
      particles.writeDraws([], Matrix4.identity(), Vector3.zero(), 1);
      expect(particles.play('far', at: Vector3(0, 0, 30)).isFinished, isTrue);
      expect(particles.play('far', at: Vector3(0, 0, 10)).isFinished, isFalse);
    });

    test('a light shines while it lasts, fading', () async {
      await setUpWith({
        'flash': _one(
          const ParticleEmitterSpec(bursts: [ParticleBurst()]),
          light: const ParticleLightSpec(
            intensity: 20,
            duration: 0.1,
            color: 0xFFFFFFFF,
          ),
        ),
      });
      particles.play('flash', at: Vector3(1, 0, 0));
      particles.step(_step);
      final lights = <Punctual3DLight>[];
      particles.writeLights(lights, 1);
      expect(lights.single.intensity, closeTo(20 * (1 - _step / 0.1), 1e-6));
      expect(lights.single.position.x, 1);
      run(0.12);
      lights.clear();
      particles.writeLights(lights, 1);
      expect(lights, isEmpty);
    });

    test('drawing: premultiplied, light alpha 0, smoke back to front, '
        'sparks stretched', () async {
      await setUpWith({
        'mix': const ParticleEffectFile(
          emitters: [
            ParticleEmitterSpec(
              name: 'smoke',
              bursts: [ParticleBurst(count: ParticleRange(30))],
              shape: ParticleShapeSpec(
                kind: ParticleShapeKind.box,
                size: (0, 0, 10),
              ),
              speed: ParticleRange(0),
              lifetime: ParticleRange(5),
              color: ParticleGradient([(0, 0x80FF0000)]),
              render: ParticleRenderSpec(
                sprite: 'smoke',
                blend: ParticleBlend.alpha,
              ),
            ),
            ParticleEmitterSpec(
              name: 'sparks',
              bursts: [ParticleBurst(count: ParticleRange(5))],
              speed: ParticleRange(4),
              lifetime: ParticleRange(5),
              intensity: ParticleRange(3),
              render: ParticleRenderSpec(
                sprite: 'spark',
                facing: ParticleFacing.stretched,
                speedScale: 0.05,
              ),
            ),
          ],
        ),
      });
      particles.play('mix');
      particles.step(_step);
      final draws = <ParticleDraw3D>[];
      // Looking down +Z from far back.
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -20), 1);
      final d = draws.single;
      expect(d.count, 35, reason: 'one call for both emitters');
      // Smoke first, furthest first; red at half alpha, premultiplied.
      var lastZ = double.infinity;
      for (var i = 0; i < 30; i++) {
        final o = i * kParticleFloats;
        expect(d.data[o + 2], lessThanOrEqualTo(lastZ));
        lastZ = d.data[o + 2];
        expect(d.data[o + 8], closeTo(0.5, 0.01), reason: '1 × alpha');
        expect(d.data[o + 11], closeTo(0.5, 0.01));
        expect(d.data[o + 17], 0, reason: 'billboard');
      }
      // Sparks: added (alpha 0), three times as bright, stretched along
      // their speed.
      final o = 30 * kParticleFloats;
      expect(d.data[o + 8], closeTo(3, 1e-6));
      expect(d.data[o + 11], 0);
      expect(d.data[o + 17], 1, reason: 'stretched');
      expect(d.data[o + 6], closeTo(4 * 0.05, 1e-6), reason: 'tail: 4 m/s');
    });

    test('an image of its own waits for its texture', () async {
      await setUpWith({
        'own': _one(
          const ParticleEmitterSpec(
            bursts: [ParticleBurst()],
            render: ParticleRenderSpec(
              texture: 'fx/flame.png',
              sheet: ParticleSheetSpec(columns: 4, rows: 4),
            ),
          ),
        ),
      });
      particles.play('own');
      particles.step(_step);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -5), 1);
      expect(draws, isEmpty, reason: 'no texture yet');
    });

    test('a stretched particle keeps its way with no tail, or standing '
        'still', () async {
      ParticleEffectFile stretched(double speed, double speedScale) => _one(
        ParticleEmitterSpec(
          bursts: const [ParticleBurst(count: ParticleRange(1))],
          speed: ParticleRange(speed),
          lifetime: const ParticleRange(5),
          render: ParticleRenderSpec(
            sprite: 'flame',
            facing: ParticleFacing.stretched,
            speedScale: speedScale,
          ),
        ),
      );
      await setUpWith({
        'no tail': stretched(3, 0),
        'still': stretched(0, 0.05),
      });
      // Heading along +X with no tail; still, its effect facing +X.
      particles
        ..play('no tail', forward: Vector3(1, 0, 0))
        ..play('still', at: Vector3(0, 0, 4), forward: Vector3(1, 0, 0));
      particles.step(_step);
      final draws = <ParticleDraw3D>[];
      particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
      final d = draws.single;
      expect(d.count, 2);
      for (var i = 0; i < 2; i++) {
        final o = i * kParticleFloats;
        final ax = d.data[o + 4], ay = d.data[o + 5], az = d.data[o + 6];
        final length = Vector3(ax, ay, az).length;
        expect(length, greaterThan(0), reason: 'a way to lie along');
        expect(length, lessThan(1e-3), reason: 'but no tail');
        expect(ax / length, closeTo(1, 1e-3), reason: 'along +X');
      }
    });

    test('a playing effect takes its file previewed, or read again', () async {
      ParticleEffectFile burst(int n) => _one(
        ParticleEmitterSpec(
          bursts: [ParticleBurst(count: ParticleRange(n.toDouble()))],
          lifetime: const ParticleRange(5),
        ),
      );
      await setUpWith({'fx': burst(5)});
      final fx = particles.add('fx');
      particles.step(_step);
      expect(fx.liveParticles, 5);
      // An editor's unsaved edit: made again from it.
      particles.effects.preview('fx', burst(9));
      particles.step(_step);
      expect(fx.liveParticles, 9);
      // The edit dropped: back to the saved file.
      particles.effects.preview('fx', null);
      particles.step(_step);
      expect(fx.liveParticles, 5);
      // Read again: kept as it is until the new file is in, then made again.
      files['fx'] = burst(7);
      particles.effects.reload('fx');
      particles.step(_step);
      expect(fx.liveParticles, 5, reason: 'still reading');
      await particles.effects.load('fx');
      particles.step(_step);
      expect(fx.liveParticles, 7);
      // A one-shot kept from before plays the new file too.
      final once = particles.play('fx');
      particles.step(_step);
      expect(once.liveParticles, 7);
    });

    test('a file that cannot be read plays nothing, and says why', () async {
      await setUpWith({});
      final fx = particles.play('missing.particles.json');
      await Future<void>.delayed(Duration.zero);
      run(0.3);
      expect(fx.isFinished, isTrue);
      expect(particles.effects.errorOf('missing.particles.json'), isNotNull);
    });
  });

  group('in an engine', () {
    late Engine engine;
    late Graphics3D service;
    const torch = 'assets/fx/torch.particles.json';
    final file = _one(
      const ParticleEmitterSpec(
        loop: true,
        rate: ParticleRange(30),
        lifetime: ParticleRange(1),
        render: ParticleRenderSpec(sprite: 'softDot'),
      ),
      light: const ParticleLightSpec(duration: 100),
    );

    setUp(() async {
      service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      engine = Engine(
        config: EngineConfig(services: [service]),
        context: EngineContext(
          bundle: TestBundle({
            torch: Uint8List.fromList(utf8.encode(file.encode())),
          }),
        ),
      );
      await engine.initialize();
      // Flutter's tests run as Android, which would pick medium.
      service.particles.quality = ParticleQuality3D.high;
      await service.particles.effects.preload([torch]);
    });
    tearDown(() => engine.dispose());

    Particles3DSystem system() =>
        engine.world.systems.whereType<Particles3DSystem>().single;

    test('a component plays its effect where its entity is', () async {
      expect(engine.context.particles3D, same(service.particles));
      final component = ParticleEffect3DComponent(effect: torch);
      final entity = engine.world.createEntityWithComponents([
        TransformComponent()..position.setValues(2, 0, 0),
        component,
      ]);
      for (var i = 0; i < 30; i++) {
        system().update(_step);
      }
      expect(component.instance, isNotNull);
      expect(service.particles.liveParticles, closeTo(15, 2));
      // The scene renderer draws them, and the effect's light lights it.
      service.sceneRenderer.update(frameView(eye: Vector3(0, 0, -10)));
      final scene = service.sceneRenderer.scene;
      expect(scene.particles.single.count, service.particles.liveParticles);
      expect(scene.lights, hasLength(1));
      expect(scene.lights.single.position.x, closeTo(2, 1e-9));
      // Not playing: those alive play out.
      component.playing = false;
      for (var i = 0; i < 70; i++) {
        system().update(_step);
      }
      expect(service.particles.liveParticles, 0);
      // Taken away: so is its effect.
      entity.removeComponent<ParticleEffect3DComponent>();
      system().update(_step);
      expect(service.particles.liveEffects, 0);
    });

    test('saved and loaded with a scene', () {
      final context = EngineContext(extensions: [Graphics3D()]);
      addTearDown(context.dispose);
      T roundTrip<T extends Component>(T c) =>
          context.definitions.decode(
                jsonDecode(jsonEncode(context.definitions.encode(c)))
                    as Map<String, dynamic>,
              )!
              as T;
      final c = ParticleEffect3DComponent(
        effect: torch,
        scale: 2,
        destroyWhenDone: true,
      );
      final copy = roundTrip(c);
      expect(copy.effect, torch);
      expect(copy.scale, 2);
      expect(copy.destroyWhenDone, isTrue);
      expect(copy.playing, isTrue);
    });
  });
}
