// The engine's side of the spatial index and occlusion: a 3-D index of
// entities answering as a look at every one would; what is drawn where,
// and a ray's first hit on drawn triangles; which entities block the view
// (opaque shapes on their own, a model by its Occluder3DComponent, none
// when told) and which may be hidden.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, rendererNullShaders;

import 'fixtures.dart';

/// A culler that draws nothing: it keeps what it was asked to draw, and
/// hides the boxes wholly beyond [hideBeyond] along +Z.
final class _RecordingCuller implements OcclusionCuller {
  final List<(OccluderMesh, Matrix4, bool)> drawn = [];
  double hideBeyond = double.infinity;

  @override
  int get width => 64;
  @override
  int get height => 32;
  @override
  void begin(Matrix4 viewProjection) => drawn.clear();
  @override
  int draw(OccluderMesh mesh, Matrix4 world, {bool cullBack = true}) {
    drawn.add((mesh, Matrix4.copy(world), cullBack));
    return mesh.triangleCount;
  }

  @override
  void finish() {}
  @override
  int testBoxes(Float32List boxes, int count, Uint8List out) {
    var hidden = 0;
    for (var i = 0; i < count; i++) {
      final seen = boxes[i * 6 + 2] <= hideBeyond;
      out[i] = seen ? 1 : 0;
      if (!seen) hidden++;
    }
    return hidden;
  }

  @override
  int testSpheres(Float32List spheres, int count, Uint8List out) {
    for (var i = 0; i < count; i++) {
      out[i] = 1;
    }
    return 0;
  }

  @override
  void readDepth(Uint8List out, {bool conservative = true}) {}
  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AabbTreeSpatialIndex', () {
    test('kept by sync: put in, moved, taken out; every query as testing them all', () {
      final world = World();
      final r = math.Random(8);
      final entities = [for (var i = 0; i < 400; i++) world.createEntity()];
      final boxes = <Entity, Aabb3>{};
      void place() {
        for (final e in entities) {
          final x = r.nextDouble() * 200 - 100, z = r.nextDouble() * 200 - 100;
          boxes[e] = Aabb3.minMax(Vector3(x, -2, z), Vector3(x + 1, 0, z + 1));
        }
      }

      place();
      final index = AabbTreeSpatialIndex();
      index.sync(entities, (e, out) => out.setFrom(boxes[e]!));
      expect(index.length, 400);
      place();
      index.sync(entities.take(300), (e, out) => out.setFrom(boxes[e]!));
      expect(index.length, 300, reason: 'those not given are taken out');
      index.tree.validate();

      final region = Aabb3.minMax(Vector3(-20, -5, -20), Vector3(20, 5, 20));
      final found = <Entity>[];
      index.query(region, found);
      bool overlaps(Aabb3 b) =>
          b.min.x <= region.max.x && b.max.x >= region.min.x && b.min.z <= region.max.z && b.max.z >= region.min.z;
      expect(found.toSet(), {for (final e in entities.take(300)) if (overlaps(boxes[e]!)) e});

      final near = <Entity>[];
      index.nearest(Vector3.zero(), 3, near);
      double gap(Entity e) {
        final b = boxes[e]!;
        double g(double v, double lo, double hi) => v < lo ? lo - v : (v > hi ? v - hi : 0);
        final x = g(0, b.min.x, b.max.x), y = g(0, b.min.y, b.max.y), z = g(0, b.min.z, b.max.z);
        return math.sqrt(x * x + y * y + z * z);
      }

      final sorted = entities.take(300).toList()..sort((a, b) => gap(a).compareTo(gap(b)));
      expect([for (final e in near) gap(e)], [for (final e in sorted.take(3)) closeTo(gap(e), 1e-9)]);
    });
  });

  group('in the 3-D scene', () {
    late Engine engine;
    late Graphics3D service;

    setUp(() async {
      service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      engine = Engine(config: EngineConfig(services: [service]));
      await engine.initialize();
    });
    tearDown(() => engine.dispose());

    Entity cube(double x, double z, {double opacity = 1, List<Component> more = const []}) =>
        engine.world.createEntityWithComponents([
          TransformComponent(position: Vector3(x, 0, z)),
          Cube3DComponent(width: 2, height: 2, depth: 2, opacity: opacity),
          ...more,
        ], name: 'Cube $x $z');

    void draw(FrameView view) {
      service.sceneRenderer.update(view);
      final recorder = ui.PictureRecorder();
      service.sceneRenderer.render(ui.Canvas(recorder), view);
      recorder.endRecording();
    }

    test('what is drawn where, and a ray\'s first hit on its triangles', () {
      final a = cube(0, 10), b = cube(0, 20), c = cube(30, 0);
      final renderer = service.sceneRenderer..update(frameView(eye: Vector3(0, -1, -10)));
      final near = <Entity>[];
      renderer.spatial.querySphere(Vector3(0, 0, 12), 3, near);
      expect(near, [a]);
      final ray = Ray3D()
        ..origin.setValues(0, 0, -5)
        ..direction.setValues(0, 0, 1);
      final hit = renderer.raycast(ray)!;
      expect(hit.entity, a);
      expect(hit.distance, closeTo(14, 1e-6), reason: 'its near face, at z 9');
      expect(hit.point.z, closeTo(9, 1e-6));
      final past = renderer.raycast(ray, where: (e) => e != a)!;
      expect(past.entity, b);
      expect(renderer.raycast(ray, maxDistance: 10), isNull);
      // moved: found where it went
      c.getComponent<TransformComponent>()!.position.setValues(0, 0, 40);
      renderer.update(frameView(eye: Vector3(0, -1, -10)));
      final far = <Entity>[];
      renderer.spatial.querySphere(Vector3(0, 0, 40), 2, far);
      expect(far, [c]);
    });

    test('opaque shapes block on their own; see-through ones and those told not to, not', () {
      final culler = _RecordingCuller();
      service.renderer.occlusion = culler;
      service.renderer.occlusionSettings.minOccluderSize = 0;
      final solid = cube(0, 10);
      cube(4, 10, opacity: 0.5);
      cube(-4, 10, more: [Occluder3DComponent(mode: OccluderMode.none)]);
      final boxed = cube(8, 10, more: [Occluder3DComponent(center: Vector3(0, -1, 0), size: Vector3(1, 1, 1))]);
      draw(frameView(eye: Vector3(0, -1, -10), target: Vector3(0, 0, 10)));
      expect(culler.drawn, hasLength(2));
      final meshes = culler.drawn.map((d) => d.$1).toList();
      expect(meshes.any((m) => m.triangleCount == 12 && m.bounds.max.x == 0.5), isTrue, reason: "the box: a 1 m box");
      expect(solid.isAlive && boxed.isAlive, isTrue);
    });

    test('what lies behind is hidden, a thing told it may not be is not; off, nothing is', () {
      final culler = _RecordingCuller()..hideBeyond = 30;
      service.renderer.occlusion = culler;
      service.renderer.occlusionSettings.minOccluderSize = 0;
      cube(0, 10);
      cube(0, 40); // behind: hidden
      cube(2, 40, more: [Occluder3DComponent(mode: OccluderMode.none, occludable: false)]); // never hidden
      draw(frameView(eye: Vector3(0, -1, -10), target: Vector3(0, 0, 10)));
      final stats = service.renderer.stats;
      expect(stats.occluded, 1);
      expect(stats.instances, 2);
      service.renderer.occlusionSettings.enabled = false;
      draw(frameView(eye: Vector3(0, -1, -10), target: Vector3(0, 0, 10)));
      expect(service.renderer.stats.occluded, 0);
    });
  });
}
