@Tags(['gpu', 'graphics3d'])
library;

// Decals on a real GPU: a bullet hole laid on a lit white wall darkens it
// where it lies (drawn over it, facing the camera, not lost to the depth
// test), and leaves the wall round it as it was.
import 'dart:convert';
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

  setUpAll(() async {
    if (skip != null) return;
    device = createGpuDevice()!;
    renderer = await Renderer3D.create(device);
    renderer.shadows.enabled = false;
    shapes = Graphics3DShapes(renderer.uploader, (path) async => Uint8List(0));
  });

  test('a hole darkens the wall it lies on, and only there', () async {
    final scene = Render3DScene();
    scene.environment
      ..sky = false
      ..clearColor = (0, 0, 0);
    scene.sun
      ..enabled = true
      ..intensity = 3;
    scene.sun.direction.setValues(0, 0, 1);
    // A white wall facing the camera (its -Z face at z = -0.5).
    final cube = Cube3DComponent(
      width: 4,
      height: 4,
      color: const ui.Color(0xFFFFFFFF),
      roughness: 1,
    );
    final wall = MeshInstance(
      shapes.meshFor(cube, Vector3(1, 1, 1))!,
      shapes.materialFor(cube),
      Matrix4.identity(),
    );
    scene.instances.add(wall);
    final view = Render3DView()
      ..width = _size
      ..height = _size;
    view.lookAt(Vector3(0, 0, -2), Vector3(0, 0, 1));
    view.projection.setPerspectiveYDown(math.pi / 3, 1, 0.1, 100);

    Future<RgbaPixels> draw() async {
      final surface = device.createSurface(_size, _size);
      expect(await renderer.render(scene, view, surface), isTrue);
      return readPixels(surface.image!);
    }

    int bright(List<int> p) => p[0] + p[1] + p[2];
    final bare = await draw();

    const path = 'hole.decal.json';
    final decals = Decals3D(
      files: DecalFiles3D(
        (_) async => Uint8List.fromList(
          utf8.encode(
            const DecalFile(size: (0.8, 0.8), rotation: (0, 0)).encode(),
          ),
        ),
      ),
      uploader: renderer.uploader,
      textures: renderer.decalTextures,
    );
    await decals.files.load(path);
    final hole = decals.place(
      path,
      at: Vector3(0, 0, -0.5),
      normal: Vector3(0, 0, -1),
    );
    decals.writeScene(scene, (box, visit) => visit(wall, null));
    expect(hole.isLaid, isTrue);
    expect(scene.decals, hasLength(1));
    final marked = await draw();
    final middle = bright(marked.atFraction(0.5, 0.5));
    final was = bright(bare.atFraction(0.5, 0.5));
    // ignore: avoid_print
    print(
      'DECAL wall $was, through the hole $middle, '
      'beside it ${bright(marked.atFraction(0.15, 0.5))}',
    );
    expect(was, greaterThan(300), reason: 'a lit white wall');
    expect(middle, lessThan(was ~/ 2), reason: 'the hole is dark');
    expect(
      bright(marked.atFraction(0.15, 0.5)),
      closeTo(bright(bare.atFraction(0.15, 0.5)), 12),
      reason: 'the wall round it untouched',
    );
  }, skip: skip);

  test('on a great floor seen from above', () async {
    final scene = Render3DScene();
    scene.environment
      ..sky = false
      ..clearColor = (0, 0, 0);
    scene.sun
      ..enabled = true
      ..intensity = 3;
    scene.sun.direction.setValues(0.3, 1, 0.2);
    // The shooter's ground: 44 by 76 metres, its top at y = 0 (up is -Y).
    final cube = Cube3DComponent(
      width: 44,
      height: 1,
      depth: 76,
      color: const ui.Color(0xFF6E6680),
      roughness: 0.9,
    );
    final ground = MeshInstance(
      shapes.meshFor(cube, Vector3(1, 1, 1))!,
      shapes.materialFor(cube),
      Matrix4.translationValues(0, 0.5, 16),
    );
    scene.instances.add(ground);
    final view = Render3DView()
      ..width = _size
      ..height = _size;
    view.lookAt(Vector3(0, -2.5, 2.5), Vector3(0, 0, 4));
    view.projection.setPerspectiveYDown(math.pi / 3, 1, 0.1, 100);
    Future<RgbaPixels> draw() async {
      final surface = device.createSurface(_size, _size);
      expect(await renderer.render(scene, view, surface), isTrue);
      return readPixels(surface.image!);
    }

    int bright(List<int> p) => p[0] + p[1] + p[2];
    final bare = await draw();
    final decals = Decals3D(
      files: DecalFiles3D(
        (_) async => Uint8List.fromList(
          utf8.encode(
            const DecalFile(size: (0.5, 0.5), rotation: (0, 0)).encode(),
          ),
        ),
      ),
      uploader: renderer.uploader,
      textures: renderer.decalTextures,
    );
    await decals.files.load('h');
    decals.place('h', at: Vector3(0, 0, 4), normal: Vector3(0, -1, 0));
    decals.writeScene(scene, (box, visit) => visit(ground, null));
    final marked = await draw();
    // ignore: avoid_print
    print(
      'DECAL floor ${bright(bare.atFraction(0.5, 0.5))}, '
      'through the hole ${bright(marked.atFraction(0.5, 0.5))}',
    );
    expect(
      (bright(marked.atFraction(0.5, 0.5)) - bright(bare.atFraction(0.5, 0.5)))
          .abs(),
      greaterThan(30),
      reason: 'the hole shows on the floor',
    );
  }, skip: skip);
}
