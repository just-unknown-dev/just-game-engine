@Tags(['gpu', 'graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';

const _size = 64;

void main() {
  final skip = gpuUnavailableReason();
  late GpuDevice device;
  late Renderer3D renderer;
  late Graphics3DShapes shapes;
  final files = <String, Uint8List>{};

  setUpAll(() async {
    if (skip != null) return;
    device = createGpuDevice()!;
    renderer = await Renderer3D.create(device);
    shapes = Graphics3DShapes(renderer.uploader, (path) async => files[path]!);
  });

  Render3DView camera({Vector3? eye}) {
    final view = Render3DView()
      ..width = _size
      ..height = _size;
    view.lookAt(eye ?? Vector3(0, 0, -4), Vector3.zero());
    view.projection.setPerspectiveYDown(math.pi / 3, 1, 0.1, 100);
    return view;
  }

  /// A dark scene with no sky, lit by a sun travelling along [sun].
  Render3DScene dark({Vector3? sun}) {
    final scene = Render3DScene();
    scene.environment
      ..sky = false
      ..clearColor = (0, 0, 0)
      ..ambientSky = (0.02, 0.02, 0.02)
      ..ambientGround = (0.02, 0.02, 0.02);
    scene.sun
      ..enabled = sun != null
      ..intensity = 3;
    if (sun != null) scene.sun.direction.setFrom(sun..normalize());
    return scene;
  }

  MeshInstance place(Render3DScene scene, Primitive3DComponent shape, {Vector3? at}) {
    final instance = MeshInstance(
      shapes.meshFor(shape, Vector3(1, 1, 1))!,
      shapes.materialFor(shape),
      Matrix4.translationValues(at?.x ?? 0, at?.y ?? 0, at?.z ?? 0),
    );
    scene.instances.add(instance);
    return instance;
  }

  Future<RgbaPixels> draw(Render3DScene scene, Render3DView view) async {
    final surface = device.createSurface(_size, _size);
    expect(await renderer.render(scene, view, surface), isTrue);
    return readPixels(surface.image!);
  }

  test('a cube faces out: the face towards the camera takes the light from in front', () async {
    Future<int> red(Vector3 sun) async {
      final scene = dark(sun: sun);
      place(scene, Cube3DComponent(color: const ui.Color(0xFFFF0000), roughness: 1));
      return (await draw(scene, camera())).atFraction(0.5, 0.5)[0];
    }

    // The camera looks along +Z at the cube's −Z face.
    final front = await red(Vector3(0, 0, 1));
    final behind = await red(Vector3(0, 0, -1));
    // ignore: avoid_print
    print('SHAPES lit from in front $front, from behind $behind');
    expect(front, greaterThan(behind + 60), reason: 'a cube drawn inside out shows its far face');
  }, skip: skip);

  test('a texture is drawn, tiled', () async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 4, 4), ui.Paint()..color = const ui.Color(0xFF00C800));
    final image = await recorder.endRecording().toImage(4, 4);
    files['green.png'] = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    final cube = Cube3DComponent(color: const ui.Color(0xFFFFFFFF), unlit: true, texture: 'green.png', tiling: Vector2(3, 3));
    shapes.materialFor(cube); // starts the load
    for (var i = 0; i < 100 && shapes.counts.$3 == 1 && shapes.revision == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final scene = dark();
    place(scene, cube);
    final c = (await draw(scene, camera())).atFraction(0.5, 0.5);
    expect(c[1], greaterThan(150), reason: 'green texture: $c');
    expect(c[0], lessThan(40), reason: '$c');
  }, skip: skip);

  test('shapes of every size and colour drawn with one mesh and material look as they do with their own', () async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawRect(const ui.Rect.fromLTWH(0, 0, 8, 8), ui.Paint()..color = const ui.Color(0xFFFFFFFF))
      ..drawRect(const ui.Rect.fromLTWH(0, 0, 4, 4), ui.Paint()..color = const ui.Color(0xFF205080))
      ..drawRect(const ui.Rect.fromLTWH(4, 4, 4, 2), ui.Paint()..color = const ui.Color(0xFF802010));
    canvas.save();
    final image = await recorder.endRecording().toImage(8, 8);
    files['grid.png'] = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    const red = ui.Color(0xFFC04020), green = ui.Color(0xFF30A050);
    final cases = <(String, Primitive3DComponent, Vector3)>[
      ('a cube', Cube3DComponent(width: 2, height: 0.6, depth: 1.4, color: red), Vector3(1, 1, 1)),
      ('a textured cube', Cube3DComponent(width: 2, height: 1, depth: 1.4, color: green, texture: 'grid.png', tiling: Vector2(2, 3)), Vector3(1, 1, 1)),
      ('a cube by the metre', Cube3DComponent(width: 2, height: 1, color: green, texture: 'grid.png', tileInMetres: true), Vector3(0.8, 1.7, 1.3)),
      ('a mirrored cube by the metre', Cube3DComponent(width: 2, height: 1, texture: 'grid.png', tileInMetres: true), Vector3(-0.8, 1.7, 1.3)),
      ('a plane by the metre', Plane3DComponent(width: 2, depth: 1.5, color: red, texture: 'grid.png', tileInMetres: true), Vector3(1.2, 1, 0.9)),
      ('a sphere', Sphere3DComponent(radius: 0.9, color: green, metallic: 0.4, roughness: 0.3), Vector3(1, 1, 1)),
      ('a cylinder', Cylinder3DComponent(radius: 0.4, height: 1.8, color: red, texture: 'grid.png'), Vector3(1, 1, 1)),
      ('a cone', Cone3DComponent(radius: 0.9, height: 0.8, color: green, smooth: false), Vector3(1, 1, 1)),
      ('a dark unlit cube', Cube3DComponent(color: const ui.Color(0xFF070B0A), unlit: true), Vector3(1, 1, 1)),
    ];
    // Their textures first.
    for (final (_, shape, _) in cases) {
      shapes.materialFor(shape);
    }
    final revision = shapes.revision;
    for (var i = 0; i < 100 && shapes.revision == revision; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    for (final (name, shape, scale) in cases) {
      final place = Matrix4.rotationY(0.5)..multiply(Matrix4.rotationX(0.3))..multiply(Matrix4.diagonal3Values(scale.x, scale.y, scale.z));
      final own = dark(sun: Vector3(0.4, 1, 0.8))
        ..instances.add(MeshInstance(shapes.meshFor(shape, scale)!, shapes.materialFor(shape), place));
      final size = Vector3.zero();
      final mesh = shapes.sharedMeshFor(shape, size)!;
      final (material, tint) = shapes.tintedFor(shape);
      final shared = dark(sun: Vector3(0.4, 1, 0.8))
        ..instances.add(
          MeshInstance(mesh, material, place.multiplied(Matrix4.diagonal3Values(size.x, size.y, size.z)))
            ..tint = tint
            ..uvInMetres = shapes.layoutOf(shape) == ShapeLayout3D.metres,
        );
      final a = await draw(own, camera(eye: Vector3(0, -1.5, -2.6)));
      final b = await draw(shared, camera(eye: Vector3(0, -1.5, -2.6)));
      var seen = 0, off = 0, worst = 0;
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          final p = a.at(x, y), q = b.at(x, y);
          if (p[0] + p[1] + p[2] > 6) seen++;
          final d = [for (var c = 0; c < 3; c++) (p[c] - q[c]).abs()].reduce(math.max);
          worst = math.max(worst, d);
          if (d > 6) off++;
        }
      }
      // ignore: avoid_print
      print('SHAPES $name: $seen pixels, $off differ (at most by $worst)');
      expect(seen, greaterThan(200), reason: name);
      // an edge may fall a hair to the other side
      expect(off, lessThan(seen ~/ 50 + 3), reason: name);
    }
  }, skip: skip);

  test('every shape draws, and fifty equal cubes are one draw', () async {
    for (final shape in <Primitive3DComponent>[
      Cube3DComponent(),
      Sphere3DComponent(),
      Plane3DComponent(width: 1, depth: 1),
      Cylinder3DComponent(),
      Capsule3DComponent(height: 1.5),
      Cone3DComponent(),
      Torus3DComponent(),
      Ramp3DComponent(depth: 1),
      Stairs3DComponent(depth: 1),
      Arch3DComponent(radius: 1),
      Polygon3DComponent(),
    ]) {
      shape
        ..color = const ui.Color(0xFFFFFFFF)
        ..unlit = true;
      final scene = dark();
      place(scene, shape);
      // Seen from above and in front, so even a plane shows.
      final px = await draw(scene, camera(eye: Vector3(0, -2.5, -2.5)));
      var lit = 0;
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          if (px.at(x, y)[0] > 200) lit++;
        }
      }
      expect(lit, greaterThan(_size * _size ~/ 40), reason: '${shape.shapeName} drew $lit pixels');
    }

    renderer.shadows.cascades = 1;
    final scene = dark(sun: Vector3(0.3, 1, 0.5));
    for (var i = 0; i < 50; i++) {
      place(scene, Cube3DComponent(width: 0.2, height: 0.2, depth: 0.2), at: Vector3((i % 10 - 4.5) * 0.3, 0, (i ~/ 10) * 0.3));
    }
    await draw(scene, camera(eye: Vector3(0, -2, -3)));
    expect(renderer.stats.instances, 50);
    // One lit draw and the tonemap (no sky), and one into the shadow map.
    expect(renderer.stats.drawCalls, 3, reason: '${renderer.stats}');
    expect(renderer.stats.shadowDrawCalls, 1);
  }, skip: skip);
}
