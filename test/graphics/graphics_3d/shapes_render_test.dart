// The shapes on the null device: extracted into the renderer's scene,
// equal shapes sharing one mesh and one material, a change of size or look
// swapping them, a texture arriving after the shape, and a shape with no
// triangles drawn as nothing.
@Tags(['graphics3d'])
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show NullGpuDevice, rendererNullShaders;

import 'fixtures.dart';

Future<Uint8List> _png(ui.Color color) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(const ui.Rect.fromLTWH(0, 0, 4, 4), ui.Paint()..color = color);
  final image = await recorder.endRecording().toImage(4, 4);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;
  const gridPath = 'assets/textures/grid.png';

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({gridPath: await _png(const ui.Color(0xFF00FF00))})),
    );
    await engine.initialize();
  });
  tearDown(() => engine.dispose());

  final view = frameView(eye: Vector3(0, -3, -8));

  Entity add(String name, Primitive3DComponent shape, {Vector3? at, Vector3? scale}) => engine.world.createEntity(name: name)
    ..addComponent(TransformComponent(position: at ?? Vector3.zero(), scale: scale))
    ..addComponent(shape);

  test('a shape becomes an instance where its entity is', () {
    add('box', Cube3DComponent(width: 2, height: 1, depth: 1), at: Vector3(3, -0.5, 1));
    final renderer = service.sceneRenderer..update(view);
    final instance = renderer.debugShapeInstances.single!;
    expect(renderer.scene.instances, contains(instance));
    final b = instance.bounds;
    expect((b.min.x, b.max.x), (2.0, 4.0));
    expect((b.min.y, b.max.y), (-1.0, 0.0));
    expect(instance.visible, isTrue);
    expect(instance.material.data.baseColor.$4, 1);
  });

  test('equal shapes share one mesh and one material, so they draw as one', () {
    for (var i = 0; i < 5; i++) {
      add('crate $i', Cube3DComponent(), at: Vector3(i * 2.0, 0, 0));
    }
    // Another size or colour changes nothing about that.
    add('other', Cube3DComponent(width: 3, color: const ui.Color(0xFF102030)));
    add('stairs', Stairs3DComponent());
    add('more stairs', Stairs3DComponent(width: 3));
    final renderer = service.sceneRenderer..update(view);
    final instances = renderer.debugShapeInstances.cast<MeshInstance>();
    expect(instances.take(6).map((i) => i.primitive).toSet(), hasLength(1));
    expect(instances.map((i) => i.material).toSet(), hasLength(1));
    expect(instances[5].tint, 0x102030);
    expect(instances[5].bounds.max.x, 1.5);
    expect(renderer.shapes.counts.$1, 3, reason: 'stairs of each size have their own');
  });

  test('sizes, colours and a texture by the metre need no mesh of their own: what is drawn is the same', () {
    final shapes = service.sceneRenderer.shapes;
    for (final (shape, scale) in <(Primitive3DComponent, Vector3)>[
      (Cube3DComponent(width: 2, height: 3, depth: 0.5), Vector3(1, 1, 1)),
      (Cube3DComponent(width: 2, height: 3, depth: 0.5, texture: gridPath, tileInMetres: true), Vector3(2, -1, 3)),
      (Plane3DComponent(width: 4, depth: 7), Vector3(1, 1, 1)),
      (Plane3DComponent(width: 4, depth: 7, texture: gridPath, tileInMetres: true), Vector3(0.5, 1, 2)),
      (Sphere3DComponent(radius: 2.5), Vector3(1, 1, 1)),
      (Sphere3DComponent(radius: 0.5, segments: 9, rings: 5, smooth: false), Vector3(1, 1, 1)),
      (Cylinder3DComponent(radius: 0.3, height: 4), Vector3(1, 1, 1)),
      (Cylinder3DComponent(radius: 3, height: 0.2, segments: 7, smooth: false), Vector3(1, 1, 1)),
      (Cone3DComponent(radius: 0.4, height: 5), Vector3(1, 1, 1)),
      (Cone3DComponent(radius: 4, height: 1, segments: 6, smooth: false), Vector3(1, 1, 1)),
    ]) {
      final size = Vector3.zero();
      final shared = shapes.sharedMeshFor(shape, size)!.data!;
      final own = shapes.meshFor(shape, scale)!.data!;
      final metres = shapes.layoutOf(shape) == ShapeLayout3D.metres;
      expect(metres, shape.tileInMetres);
      final name = '${shape.shapeKey}';
      expect(shared.indices, own.indices, reason: name);
      for (var v = 0; v < own.vertexCount; v++) {
        final o = v * 16;
        final a = shared.vertices, b = own.vertices;
        void same(double x, double y, String what) => expect(x, closeTo(y, 1e-4), reason: '$name vertex $v $what');
        same(a[o] * size.x, b[o], 'x');
        same(a[o + 1] * size.y, b[o + 1], 'y');
        same(a[o + 2] * size.z, b[o + 2], 'z');
        // normals by the inverse transpose, as the GPU turns them
        final n = Vector3(a[o + 3] / size.x, a[o + 4] / size.y, a[o + 5] / size.z)..normalize();
        same(n.x, b[o + 3], 'normal x');
        same(n.y, b[o + 4], 'normal y');
        same(n.z, b[o + 5], 'normal z');
        if (!metres) {
          same(a[o + 10], b[o + 10], 'u');
          same(a[o + 11], b[o + 11], 'v');
        }
      }
    }
    // What has no one mesh for every size.
    for (final shape in [Capsule3DComponent(), Torus3DComponent(), Ramp3DComponent(), Stairs3DComponent()]) {
      expect(shapes.sharedMeshFor(shape, Vector3.zero()), isNull);
    }
    expect(shapes.sharedMeshFor(_OddCube(), Vector3.zero()), isNull, reason: "a game's own shape builds its own");
  });

  test('a change of size swaps the mesh, a change of look the material', () {
    final cube = Cube3DComponent();
    add('box', cube);
    final renderer = service.sceneRenderer..update(view);
    final stairs = Stairs3DComponent();
    add('stairs', stairs);
    renderer.update(view);
    final [instance!, steps!] = renderer.debugShapeInstances;
    final mesh = instance.primitive, look = instance.material, first = steps.primitive;

    cube.height = 4;
    stairs.height = 4;
    renderer.update(view);
    expect(instance.primitive, same(mesh), reason: 'one mesh for every size');
    expect(instance.bounds.max.y, 2, reason: 'bounds follow the new size');
    expect(instance.material, same(look));
    expect(steps.primitive, isNot(same(first)));
    expect(steps.bounds.max.y, 2);

    cube.color = const ui.Color(0xFF00FF00);
    renderer.update(view);
    expect(instance.material, same(look), reason: 'its colour is a tint');
    expect(instance.tint, 0x00FF00);

    cube
      ..color = const ui.Color(0xFFFF0000)
      ..opacity = 0.5;
    renderer.update(view);
    expect(instance.material, isNot(same(look)));
    expect(instance.material.data.baseColor, (1.0, 0.0, 0.0, 0.5));
    expect(instance.tint, isNull, reason: 'its colour is in its material');
    expect(instance.material.data.alphaMode, AlphaMode.blend);

    cube
      ..visible = false
      ..castShadows = false;
    renderer.update(view);
    expect((instance.visible, instance.castShadows), (false, false));
  });

  test('a plane is drawn from both sides; glow and unlit carry over', () {
    add('floor', Plane3DComponent(emission: const ui.Color(0xFFFFFFFF), emissionStrength: 2, unlit: true));
    final data = (service.sceneRenderer..update(view)).debugShapeInstances.single!.material.data;
    expect(data.doubleSided, isTrue);
    expect(data.unlit, isTrue);
    expect(data.emissive, (1.0, 1.0, 1.0));
    expect(data.emissiveStrength, 2);
  });

  test('a texture arrives after its shape and is tiled', () async {
    final cube = Cube3DComponent(texture: gridPath, tiling: Vector2(4, 2));
    add('box', cube);
    final renderer = service.sceneRenderer..update(view);
    final instance = renderer.debugShapeInstances.single!;
    final before = instance.material;
    expect(before.data.baseColorTexture?.scale, (4.0, 2.0));
    await pumpEventQueue();
    await engine.context.bundle.load(gridPath);
    for (var i = 0; i < 20 && identical(instance.material, before); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      renderer.update(view);
    }
    expect(instance.material, isNot(same(before)), reason: 'made again with its texture');
    expect(renderer.shapes.counts.$3, 1);
  });

  test('a texture tiled per metre follows the entity\'s scale; otherwise scale needs no new mesh', () {
    final plain = Cube3DComponent();
    final tiled = Cube3DComponent(texture: gridPath, tileInMetres: true);
    final a = add('plain', plain);
    final b = add('tiled', tiled);
    final renderer = service.sceneRenderer..update(view);
    final [first!, second!] = renderer.debugShapeInstances;
    final plainMesh = first.primitive, tiledMesh = second.primitive;
    a.getComponent<TransformComponent>()!.scale = Vector3(3, 1, 1);
    b.getComponent<TransformComponent>()!.scale = Vector3(3, 1, 1);
    renderer.update(view);
    expect(first.primitive, same(plainMesh));
    expect(second.primitive, same(tiledMesh));
    expect((first.uvInMetres, second.uvInMetres), (false, true), reason: 'laid out as it is drawn');
    // One that can't be is made for its scale.
    final ramp = add('ramp', Ramp3DComponent(texture: gridPath, tileInMetres: true));
    renderer.update(view);
    final third = renderer.debugShapeInstances.last!;
    final rampMesh = third.primitive;
    ramp.getComponent<TransformComponent>()!.scale = Vector3(3, 1, 1);
    renderer.update(view);
    expect(third.primitive, isNot(same(rampMesh)));
  });

  test('an outline of fewer than three points draws nothing, until it has three', () {
    final polygon = Polygon3DComponent(points: const [ui.Offset(0, 0), ui.Offset(1, 0)]);
    add('line', polygon);
    final renderer = service.sceneRenderer..update(view);
    expect(renderer.debugShapeInstances.single, isNull);
    polygon.points = [...polygon.points, const ui.Offset(0, 1)];
    renderer.update(view);
    final instance = renderer.debugShapeInstances.single!;
    expect(instance.visible, isTrue);
    polygon.points = const [ui.Offset(0, 0)];
    renderer.update(view);
    expect(instance.visible, isFalse);
  });

  test('disabled entities and removed shapes leave the scene', () {
    final e = add('box', Sphere3DComponent());
    final renderer = service.sceneRenderer..update(view);
    expect(renderer.debugShapeInstances, hasLength(1));
    e.removeComponent<Primitive3DComponent>();
    renderer.update(view);
    expect(renderer.debugShapeInstances, isEmpty);
    expect(renderer.scene.instances, isEmpty);
  });

  test('a scene saved with shapes loads and draws them', () {
    final json = sceneJson(engine.context, {
      'Floor': [TransformComponent(), Plane3DComponent(width: 20, depth: 20)],
      'Steps': [TransformComponent(position: Vector3(0, -0.5, 4)), Stairs3DComponent(steps: 3)],
      'Pillar': [TransformComponent(position: Vector3(3, -1, 0)), Cylinder3DComponent(height: 2)],
    });
    SceneLoader.load(engine.world, json);
    final renderer = service.sceneRenderer..update(view);
    expect(renderer.debugShapeInstances.whereType<MeshInstance>(), hasLength(3));
  });
}

/// A box a game shapes its own way.
class _OddCube extends Cube3DComponent {
  @override
  Shape3DMesh buildMesh([Shape3DUv uv = Shape3DUv.natural]) => Sphere3DComponent().buildMesh(uv);
}
