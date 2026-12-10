// 2-D particles a scene saves: made from settings, made again when one
// changes, run and drawn as any particle emitter, saved with the scene.

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

World _world() {
  final world = World()
    ..initialize()
    ..addSystem(ParticleSystem());
  addTearDown(world.dispose);
  return world;
}

Future<ByteData> _drawn(World world, int size) async {
  final recorder = ui.PictureRecorder();
  world.render(Canvas(recorder), Size(size.toDouble(), size.toDouble()));
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final data = (await image.toByteData())!;
  picture.dispose();
  image.dispose();
  return data;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('run by ParticleSystem and found as a ParticleEmitterComponent', () {
    final world = _world();
    final particles = Particles2DComponent(rate: 100, lifetime: 2);
    final entity = world.createEntityWithComponents([
      TransformComponent(position: Vector3(40, 60, 0)),
      particles,
    ]);
    expect(entity.getComponent<ParticleEmitterComponent>(), same(particles));
    for (var i = 0; i < 30; i++) {
      world.update(1 / 60);
    }
    expect(particles.emitter.particleCount, inInclusiveRange(45, 55));
    expect(particles.emitter.position.x, 40, reason: 'born at the entity');
    expect(particles.emitter.position.y, 60);
  });

  test('made again when a setting changes, but not for its rate', () {
    final particles = Particles2DComponent(rate: 20);
    final first = particles.emitter;
    expect(first.renderer, isA<CircleParticleRenderer>());

    particles.rate = 0;
    expect(particles.emitter, same(first), reason: 'a stream stopped');
    expect(first.emissionRate, 0);

    particles.shape = Particle2DShape.star;
    final second = particles.emitter;
    expect(second, isNot(same(first)));
    expect(second.renderer, isA<StarParticleRenderer>());
    expect(second.emissionRate, 0, reason: 'its rate kept');

    particles.shape = Particle2DShape.star;
    expect(particles.emitter, same(second), reason: 'nothing changed');
  });

  test('settings become the emitter: angles, gravity, drag, area', () {
    final e = Particles2DComponent(
      direction: 1.5708,
      spread: 7, // more than all the way round: every way
      spin: 3.1416,
      duration: 2,
      gravity: const Offset(0, 300),
      drag: 0.2,
      areaWidth: 800,
      shape: Particle2DShape.streak,
    ).emitter;
    expect(e.emissionAngle, closeTo(1.5708, 1e-4));
    expect(e.emissionSpread, closeTo(6.2832, 1e-4));
    expect(e.angularVelocity, closeTo(3.1416, 1e-4));
    expect(e.duration, 2);
    expect(e.spawnArea, const Size(800, 0));
    expect(e.renderer, isA<LineParticleRenderer>());
    expect(e.forces.whereType<GravityForce>().single.gravity, const Offset(0, 300));
    expect(e.forces.whereType<DragForce>().single.coefficient, 0.2);
    expect(Particles2DComponent().emitter.duration, isNull, reason: '0: ever');
  });

  test('prewarmed: a stream already flowing on its first frame', () {
    final world = _world();
    final particles = Particles2DComponent(
      rate: 50,
      lifetime: 1,
      lifetimeVariation: 0,
      prewarm: 3,
    );
    world.createEntityWithComponents([TransformComponent(), particles]);
    world.update(1 / 60);
    // A second's worth alive: those born more than a lifetime ago are gone.
    expect(particles.emitter.particleCount, inInclusiveRange(45, 55));
  });

  test('a burst that removes its entity once its last particle is gone', () {
    final world = _world();
    final particles = Particles2DComponent(
      rate: 0,
      burst: 12,
      lifetime: 0.3,
      lifetimeVariation: 0,
      removeEntityWhenComplete: true,
    );
    final entity = world.createEntityWithComponents([
      TransformComponent(),
      particles,
    ]);
    world.update(1 / 60);
    expect(particles.emitter.particleCount, 12);
    for (var i = 0; i < 30; i++) {
      world.update(1 / 60);
    }
    expect(world.getEntity(entity.id), isNull);
  });

  test('play sets it off again', () {
    final world = _world();
    final particles = Particles2DComponent(
      rate: 0,
      burst: 5,
      lifetime: 0.1,
      lifetimeVariation: 0,
    );
    world.createEntityWithComponents([TransformComponent(), particles]);
    for (var i = 0; i < 20; i++) {
      world.update(1 / 60);
    }
    expect(particles.emitter.particleCount, 0);
    particles.play();
    world.update(1 / 60);
    expect(particles.emitter.particleCount, 5);
  });

  test('drawn by the render system at the entity', () async {
    final world = _world()..addSystem(RenderSystem(passes: const []));
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(16, 16, 0)),
      Particles2DComponent(
        rate: 0,
        burst: 1,
        speed: 0,
        speedVariation: 0,
        startSize: 10,
        endSize: 10,
        sizeVariation: 0,
        lifetime: 5,
        startColor: const Color(0xFF00FF00),
        endColor: const Color(0xFF00FF00),
        shape: Particle2DShape.square,
      ),
    ]);
    world.update(1 / 60);
    final d = await _drawn(world, 32);
    int at(int x, int y, int channel) => d.getUint8((y * 32 + x) * 4 + channel);
    expect(at(16, 16, 1), 255, reason: 'green at the entity');
    expect(at(16, 16, 3), 255);
    expect(at(4, 4, 3), 0, reason: 'nothing far from it');
  });

  test('saved with its scene, every field', () {
    final engine = Engine();
    addTearDown(engine.dispose);
    final definitions = engine.context.definitions;
    final made =
        definitions.definitionByType('Particles2DComponent')!.create()
            as Particles2DComponent;
    expect(made.rate, 30);
    expect(made.direction, closeTo(-1.5708, 1e-4), reason: 'up');
    expect(made.shape, Particle2DShape.circle);
    final c = Particles2DComponent(
      maxParticles: 64,
      rate: 12,
      burst: 20,
      duration: 1.5,
      prewarm: 2,
      lifetime: 0.7,
      lifetimeVariation: 0.1,
      direction: 0.8,
      spread: 1.6,
      speed: 140,
      speedVariation: 30,
      spin: 1.5,
      spinVariation: 0.75,
      startSize: 6,
      endSize: 0,
      sizeVariation: 1.5,
      startColor: const Color(0xFF7CFFB2),
      endColor: const Color(0x007CFFB2),
      shape: Particle2DShape.triangle,
      gravity: const Offset(0, 200),
      drag: 0.25,
      areaWidth: 300,
      areaHeight: 40,
      syncPositionFromTransform: false,
      removeEntityWhenComplete: true,
    );
    final json = jsonDecode(jsonEncode(definitions.encode(c)));
    final back =
        definitions.decode(json as Map<String, dynamic>)!
            as Particles2DComponent;
    List<Object> all(Particles2DComponent p) => [
      p.maxParticles,
      p.rate,
      p.burst,
      p.duration,
      p.prewarm,
      p.lifetime,
      p.lifetimeVariation,
      p.direction,
      p.spread,
      p.speed,
      p.speedVariation,
      p.spin,
      p.spinVariation,
      p.startSize,
      p.endSize,
      p.sizeVariation,
      p.startColor,
      p.endColor,
      p.shape,
      p.gravity,
      p.drag,
      p.areaWidth,
      p.areaHeight,
      p.syncPositionFromTransform,
      p.removeEntityWhenComplete,
    ];
    expect(all(back), all(c));
  });

  test('an editor scales the area it is born in', () {
    final engine = Engine();
    addTearDown(engine.dispose);
    final extent = engine.context.definitions
        .definitionByType('Particles2DComponent')!
        .extent!;
    final c = Particles2DComponent(areaWidth: 100, areaHeight: 0, startSize: 8);
    expect(extent.sizeOf(c), const Size(100, 8));
    extent.scale(c, 2, 3);
    expect([c.areaWidth, c.areaHeight], [200, 0]);
  });
}
