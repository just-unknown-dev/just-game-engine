// Levels of detail in the engine: an entity's Lod3DComponent given to its
// model's (or shape's) group and told what the renderer saw; still shapes
// drawn merged by material and square of the world, leaving their batch
// when they move; and how often a far character's pose is worked out.
@Tags(['graphics3d'])
library;

import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show MeshInstance, NullGpuDevice, rendererNullShaders;

import 'fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(config: EngineConfig(services: [service]));
    await engine.initialize();
  });
  tearDown(() => engine.dispose());

  Entity cube(
    double x, {
    double z = 0,
    Color color = const Color(0xFF888888),
    double roughness = 0.8,
    List<Component> more = const [],
  }) => engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3(x, 0, z)),
        Cube3DComponent(width: 1, height: 1, depth: 1, color: color, roughness: roughness),
        ...more,
      ], name: 'Cube $x $z');

  void draw(FrameView view) {
    final recorder = ui.PictureRecorder();
    service.sceneRenderer.render(ui.Canvas(recorder), view);
    recorder.endRecording();
  }

  MeshInstance instanceOf(Entity e) {
    final renderer = service.sceneRenderer;
    final t = e.getComponent<TransformComponent>()!.position;
    return renderer.scene.instances.firstWhere((i) {
      final c = Vector3.zero();
      i.bounds.centerInto(c);
      return (c - t).length < 1e-3 && i.primitive.indexCount == 36;
    });
  }

  group('static batching', () {
    test('still shapes of one kind are drawn as one mesh, until one moves', () {
      final renderer = service.sceneRenderer..staticBatching = true;
      final view = frameView(eye: Vector3(0, -3, -10));
      final cubes = [for (var i = 0; i < 6; i++) cube(i.toDouble())];
      // another colour of the same kind: in the same mesh, its colour in it
      final red = cube(0, z: 3, color: const Color(0xFFFF0000));
      // another kind of surface: a mesh of its own
      final odd = cube(0, z: 5, roughness: 0.2);
      for (var f = 0; f <= renderer.staticBatchFrames; f++) {
        renderer.update(view);
      }
      expect(renderer.staticBatches, 2, reason: 'one a kind of surface');
      expect(renderer.staticBatchedShapes, 8);
      final merged = renderer.scene.stills.where((i) => i.visible).toList();
      expect(merged, hasLength(2));
      expect(renderer.scene.instances.where((i) => i.visible), isEmpty);
      expect(merged.map((i) => i.primitive.indexCount).toSet(), {7 * 36, 36});
      final big = merged.firstWhere((i) => i.primitive.indexCount == 7 * 36).primitive.data!;
      final colours = <String>{
        for (var v = 0; v < big.vertexCount; v++)
          '${big.vertices[v * 16 + 12].toStringAsFixed(2)},${big.vertices[v * 16 + 13].toStringAsFixed(2)}',
      };
      expect(colours, hasLength(2), reason: 'grey and red, in the vertices');
      expect(colours, contains('1.00,0.00'));
      expect(red.isAlive, isTrue);
      for (final c in cubes) {
        expect(instanceOf(c).visible, isFalse, reason: 'its batch draws it');
      }

      // one moves: it draws on its own, the rest stay merged
      cubes[2].getComponent<TransformComponent>()!.position.x = 10;
      renderer.update(view);
      expect(renderer.staticBatchedShapes, 7);
      expect(instanceOf(cubes[2]).visible, isTrue);
      expect(
        renderer.scene.stills.where((i) => i.visible && i.primitive.indexCount == 6 * 36),
        hasLength(1),
      );

      // a scene change keeps the batches
      engine.world.destroyEntity(odd);
      renderer.update(view);
      expect(renderer.staticBatches, 1);

      // off: every shape on its own again
      renderer.staticBatching = false;
      renderer.update(view);
      expect(renderer.staticBatches, 0);
      for (final c in cubes) {
        expect(instanceOf(c).visible, isTrue);
      }
    });

    test('a merged mesh is in world space, a mirrored shape turned the right way', () {
      final renderer = service.sceneRenderer..staticBatching = true;
      final view = frameView(eye: Vector3(0, -3, -10));
      final a = cube(4);
      a.getComponent<TransformComponent>()!.scale.setValues(-1, 1, 1);
      cube(5);
      for (var f = 0; f <= renderer.staticBatchFrames; f++) {
        renderer.update(view);
      }
      final merged = renderer.scene.stills.singleWhere((i) => i.visible);
      expect(merged.bounds.min.x, closeTo(3.5, 1e-5));
      expect(merged.bounds.max.x, closeTo(5.5, 1e-5));
      final data = merged.primitive.data!;
      // each triangle's normal (by its winding) faces the way its vertices'
      // normals do
      var agree = 0, total = 0;
      for (var t = 0; t < data.indices.length; t += 3) {
        Vector3 at(int k) {
          final o = data.indices[t + k] * 16;
          return Vector3(data.vertices[o], data.vertices[o + 1], data.vertices[o + 2]);
        }

        final o = data.indices[t] * 16;
        final n = Vector3(data.vertices[o + 3], data.vertices[o + 4], data.vertices[o + 5]);
        final face = (at(1) - at(0)).cross(at(2) - at(0));
        total++;
        if (face.dot(n) > 0) agree++;
      }
      expect(agree == total || agree == 0, isTrue, reason: 'every triangle winds the same way round');
    });
  });

  group('Lod3DComponent', () {
    test('its settings reach the renderer, and it is told what it saw', () {
      final renderer = service.sceneRenderer;
      final near = cube(0, more: [Lod3DComponent(drawDistance: 30)]);
      final far = cube(0, z: 60, more: [Lod3DComponent(drawDistance: 30)]);
      final view = frameView(eye: Vector3(0, -3, -10));
      for (var i = 0; i < 3; i++) {
        draw(view);
      }
      final a = near.getComponent<Lod3DComponent>()!, b = far.getComponent<Lod3DComponent>()!;
      expect(a.culled, isFalse);
      expect(a.inView, isTrue);
      expect(a.screenSize, greaterThan(0.05));
      expect(b.culled, isTrue, reason: '70 m away, beyond its 30');
      expect(renderer.renderer.stats.lodCulled, 1);
    });

    test('a far character is posed less often, and not at all off screen', () {
      final lod = Lod3DComponent(animationLod: true);
      int posed(int frames) => [for (var f = 0; f < frames; f++) if (lod.samplesAt(f, 0)) f].length;
      lod.screenSize = 0.5;
      expect(posed(16), 16);
      lod.screenSize = 0.1;
      expect(posed(16), 8);
      lod.screenSize = 0.03;
      expect(posed(16), 4);
      expect(lod.modifiersOn, isFalse, reason: 'too small for IK');
      lod.inView = false;
      expect(posed(32), 2, reason: 'off screen: now and then, for its sockets');
      lod
        ..animateOffscreen = true
        ..inView = false;
      expect(posed(16), 4);
      final off = Lod3DComponent()..screenSize = 0.01;
      expect(posed(16) > 0 && off.samplesAt(3, 0), isTrue, reason: 'without animation LOD: every frame');
    });
  });
}
