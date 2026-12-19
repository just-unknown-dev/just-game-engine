@Tags(['graphics3d'])
library;

// What draws through a shift of the world's origin: still shapes keep their
// static batches (moved and filed under their new squares, not taken apart
// and made again); particles kept in the world's space move with it; an
// orbiting camera's damped pivot moves with it (no swoop); a scene loaded
// after a shift comes in at its true place. With 3-D graphics started, the
// engine's camera moves the origin in a 3-D scene but not in a 2-D one.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, ParticleDraw3D, rendererNullShaders;

import 'fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('static batches are moved and kept, not made again', () async {
    final service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    final engine = Engine(config: EngineConfig(services: [service]));
    await engine.initialize();
    addTearDown(engine.dispose);
    final renderer = service.sceneRenderer..staticBatching = true;
    for (var i = 0; i < 6; i++) {
      engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3(i.toDouble(), 0, 0)),
        Cube3DComponent(width: 1, height: 1, depth: 1, color: const Color(0xFF888888)),
      ]);
    }
    var view = frameView(eye: Vector3(0, -3, -10));
    for (var f = 0; f <= renderer.staticBatchFrames; f++) {
      renderer.update(view);
    }
    expect(renderer.staticBatches, 1);
    final batch = renderer.scene.instances.singleWhere((i) => i.visible);
    final before = Vector3.zero();
    batch.bounds.centerInto(before);

    engine.world.floatingOrigin.shift(Vector3(64, 0, 0));
    view = frameView(eye: Vector3(-64, -3, -10), target: Vector3(-64, 0, 0));
    renderer.update(view);
    expect(renderer.staticBatches, 1, reason: 'kept');
    expect(renderer.staticBatchedShapes, 6, reason: 'every shape still in it');
    final same = renderer.scene.instances.singleWhere((i) => i.visible);
    expect(identical(same, batch), isTrue, reason: 'the same mesh, not one made again');
    final after = Vector3.zero();
    same.bounds.centerInto(after);
    expect(after.x, closeTo(before.x - 64, 1e-9));
  });

  test('particles in the world\'s space move with it, and go on as they were', () async {
    final particles = Particles3D(
      effects: ParticleEffects3D((path) async => Uint8List.fromList(utf8.encode(
        ParticleEffectFile(
          emitters: const [
            ParticleEmitterSpec(
              bursts: [ParticleBurst(count: ParticleRange(1))],
              speed: ParticleRange(0),
              gravity: ParticleRange(0),
              lifetime: ParticleRange(5),
              space: ParticleSpace.world,
            ),
          ],
        ).encode(),
      ))),
      quality: ParticleQuality3D.high,
    );
    await particles.effects.preload(['still']);
    particles.play('still', at: Vector3(1000, -2, 0));
    for (var i = 0; i < 10; i++) {
      particles.step(1 / 60);
    }
    final draws = <ParticleDraw3D>[];
    particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
    expect(draws.single.data[0], closeTo(1000, 1e-3));
    particles.shiftOrigin(Vector3(1024, 0, 0));
    for (var i = 0; i < 10; i++) {
      particles.step(1 / 60);
    }
    particles.writeDraws(draws, Matrix4.identity(), Vector3(0, 0, -10), 1);
    expect(draws.single.data[0], closeTo(-24, 1e-3), reason: 'moved with the world, and still');
    expect(draws.single.data[1], closeTo(-2, 1e-3));
  });

  test('an orbiting camera\'s pivot moves with the world: no swoop', () async {
    final engine = Engine(config: const EngineConfig(defaultSystems: {DefaultSystem.cameras}));
    await engine.initialize();
    addTearDown(engine.dispose);
    final world = engine.world;
    final player = world.createEntityWithComponents([TransformComponent(position: Vector3(2000, 0, 30))], name: 'Player');
    world.createEntityWithComponents([
      TransformComponent(),
      VirtualCameraComponent(priority: 10, follow: const EntityTarget.name('Player')),
      OrbitFollowComponent(distance: 8, damping: 0.3),
    ], name: 'Camera');
    final t = player.getComponent<TransformComponent>()!;
    for (var i = 0; i < 120; i++) {
      t.position.x += 0.1; // walking
      world.update(1 / 60);
    }
    final c = engine.rendering.camera;
    final was = (c.position.dx, c.position.dy, c.z);
    world.floatingOrigin.shift(Vector3(2048, 0, 0));
    world.update(1 / 60); // the player stood still this frame
    expect(c.position.dx, closeTo(was.$1 - 2048, 0.2), reason: 'where it was, moved with the world');
    expect(c.position.dy, closeTo(was.$2, 0.2));
    expect(c.z, closeTo(was.$3, 0.2));
  });

  test('a scene loaded after a shift comes in where it truly is', () {
    final world = World(extensions: [BuiltInComponents.extension]);
    world.floatingOrigin.shift(Vector3(4096, 0, -2048));
    final codecs = BuiltInComponents.registry();
    final made = SceneLoader.load(world, {
      'version': SceneFormat.current,
      'entities': [
        {
          'name': 'Tower',
          'components': [codecs.encode(TransformComponent(position: Vector3(4100, -10, -2050)))],
        },
      ],
    });
    final p = made.single.getComponent<TransformComponent>()!.position;
    expect([p.x, p.y, p.z], [4, -10, -2]);
  });

  group('the engine follows the camera', () {
    Future<Engine> started() async {
      final engine = Engine(
        config: EngineConfig(
          services: [Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders))],
          defaultSystems: const {DefaultSystem.floatingOrigin},
        ),
      );
      await engine.initialize();
      addTearDown(engine.dispose);
      return engine;
    }

    // a scene file holding one entity, saved as [mode] (none when null)
    Map<String, dynamic> scene(String? mode) => {
      'version': 11,
      'name': 'far',
      'mode': ?mode,
      'entities': [
        {
          'name': 'Thing',
          'components': [
            {
              'type': 'TransformComponent',
              'fields': {
                'position': {'x': 10.0, 'y': 0.0, 'z': 0.0},
              },
            },
          ],
        },
      ],
    };

    // the camera taken 3 km out, and a frame run
    int shiftsWith(Engine engine) {
      engine.rendering.camera.position = const Offset(3000, 0);
      engine.world.update(1 / 60);
      return engine.world.floatingOrigin.shifts;
    }

    test('in a 3-D scene: shifts', () async {
      final engine = await started();
      SceneLoader.load(engine.world, scene('3d'));
      expect(engine.world.sceneMode, SceneMode.threeD);
      expect(shiftsWith(engine), 1);
    });

    test('in a 2-D scene: never, its positions being pixels', () async {
      final engine = await started();
      SceneLoader.load(engine.world, scene('2d'));
      expect(engine.world.sceneMode, SceneMode.twoD);
      expect(shiftsWith(engine), 0);
      expect(engine.world.findEntityByName('Thing')!.getComponent<TransformComponent>()!.position.x, 10);
    });

    test('a file with no mode shifts as before; a scene after a clear says its own', () async {
      final engine = await started();
      SceneLoader.load(engine.world, scene(null));
      expect(engine.world.sceneMode, isNull);
      expect(shiftsWith(engine), 1);

      engine.world.destroyAllEntities();
      expect(engine.world.sceneMode, isNull);
      SceneLoader.load(engine.world, scene('2d'));
      // a sub-level loaded after it leaves it as it is
      SceneLoader.load(engine.world, scene('3d'));
      expect(engine.world.sceneMode, SceneMode.twoD);
      expect(shiftsWith(engine), 1, reason: 'no new shift');
    });
  });
}
