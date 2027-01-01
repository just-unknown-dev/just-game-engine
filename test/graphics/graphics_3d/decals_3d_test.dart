// 3-D decals: cutting one from a surface's triangles — clipped to its box,
// its texture laid along its facing, lifted off the surface, wrapped round a
// corner, skipping faces it meets edge on, into a moving thing's own space —
// and, in an engine, laying them on a shape, riding a moving body, the
// quality's cap, lifetimes, a scene's Decal3DComponent and saving it.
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
        MeshBuilder,
        NullGpuDevice,
        PrimitiveData,
        VertexOffsets,
        kPaletteFloats,
        kSkinFloats,
        kVertexFloats,
        rendererNullShaders;
import 'package:just_graphics_engine/testing.dart' show skinnedBarGlb;

import 'fixtures.dart';

/// A one-metre cube round the origin, each face facing out.
PrimitiveData _cube() =>
    (MeshBuilder()..box(-0.5, -0.5, -0.5, 0.5, 0.5, 0.5)).build().toPrimitive();

const _uv = (0.25, 0.5, 0.5, 0.75);

List<(double, double, double)> _positions(DecalGeometry g) => [
  for (var i = 0; i < g.vertexCount; i++)
    (
      g.vertices[i * kVertexFloats + VertexOffsets.position ~/ 4],
      g.vertices[i * kVertexFloats + VertexOffsets.position ~/ 4 + 1],
      g.vertices[i * kVertexFloats + VertexOffsets.position ~/ 4 + 2],
    ),
];

/// The area of [g]'s triangles.
double _area(DecalGeometry g) {
  final p = _positions(g);
  var area = 0.0;
  for (var t = 0; t < g.indexCount; t += 3) {
    final a = p[g.indices[t]], b = p[g.indices[t + 1]], c = p[g.indices[t + 2]];
    final ux = b.$1 - a.$1, uy = b.$2 - a.$2, uz = b.$3 - a.$3;
    final vx = c.$1 - a.$1, vy = c.$2 - a.$2, vz = c.$3 - a.$3;
    final cx = uy * vz - uz * vy,
        cy = uz * vx - ux * vz,
        cz = ux * vy - uy * vx;
    area += math.sqrt(cx * cx + cy * cy + cz * cz) / 2;
  }
  return area;
}

const _bar = 'assets/models/bar.glb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('cutting', () {
    final cutter = DecalCutter();

    test('on a face: its box, its texture, lifted off it', () {
      final g = DecalGeometry();
      // The cube's -Z face, its middle at (0, 0, -0.5).
      final box = DecalBox.facing(
        Vector3(0, 0, -0.5),
        Vector3(0, 0, -1),
        0.2,
        0.2,
        0.1,
        0,
      );
      final added = cutter.cut(
        box,
        _cube(),
        Matrix4.identity(),
        const DecalLook(uv: _uv, opacity: 0.8),
        g,
      );
      expect(added, greaterThanOrEqualTo(2));
      expect(_area(g), closeTo(0.04, 1e-6));
      for (final (x, y, z) in _positions(g)) {
        expect(x.abs(), lessThanOrEqualTo(0.1 + 1e-6));
        expect(y.abs(), lessThanOrEqualTo(0.1 + 1e-6));
        expect(z, closeTo(-0.5025, 1e-6), reason: 'lifted 2.5 mm out');
      }
      for (var i = 0; i < g.vertexCount; i++) {
        final o = i * kVertexFloats;
        final u = g.vertices[o + VertexOffsets.uv ~/ 4];
        final v = g.vertices[o + VertexOffsets.uv ~/ 4 + 1];
        expect(u, inInclusiveRange(_uv.$1 - 1e-6, _uv.$3 + 1e-6));
        expect(v, inInclusiveRange(_uv.$2 - 1e-6, _uv.$4 + 1e-6));
        expect(
          g.vertices[o + VertexOffsets.color ~/ 4 + 3],
          closeTo(0.8, 1e-6),
        );
        // Lit as the face is: its normal out of it, a tangent along it.
        expect(
          g.vertices[o + VertexOffsets.normal ~/ 4 + 2],
          closeTo(-1, 1e-6),
        );
        expect(
          g.vertices[o + VertexOffsets.tangent ~/ 4 + 2],
          closeTo(0, 1e-6),
        );
      }
    });

    test('round a corner: on both faces it meets', () {
      final g = DecalGeometry();
      // The edge between -Z and +X, the decal facing out between them.
      final box = DecalBox.facing(
        Vector3(0.5, 0, -0.5),
        Vector3(1, 0, -1)..normalize(),
        0.3,
        0.3,
        0.3,
        0,
      );
      cutter.cut(box, _cube(), Matrix4.identity(), const DecalLook(uv: _uv), g);
      final p = _positions(g);
      expect(p.where((v) => (v.$1 - 0.5).abs() < 0.01), isNotEmpty);
      expect(p.where((v) => (v.$3 + 0.5).abs() < 0.01), isNotEmpty);
    });

    test('toward the ends of its depth it fades: no hard line where a '
        'surface leaves its box', () {
      final g = DecalGeometry();
      // Round the -Z/+X edge, wider than its box is deep: each face leaves
      // the box before the decal's edge.
      final box = DecalBox.facing(
        Vector3(0.5, 0, -0.5),
        Vector3(1, 0, -1)..normalize(),
        1,
        1,
        0.2,
        0,
      );
      cutter.cut(box, _cube(), Matrix4.identity(), const DecalLook(uv: _uv), g);
      final n = Vector3(1, 0, -1)..normalize();
      var middle = 0.0, ends = 1.0;
      for (var i = 0; i < g.vertexCount; i++) {
        final o = i * kVertexFloats;
        final p = Vector3(
          g.vertices[o + VertexOffsets.position ~/ 4],
          g.vertices[o + VertexOffsets.position ~/ 4 + 1],
          g.vertices[o + VertexOffsets.position ~/ 4 + 2],
        );
        final depth = (p - Vector3(0.5, 0, -0.5)).dot(n).abs();
        final alpha = g.vertices[o + VertexOffsets.color ~/ 4 + 3];
        if (depth < 0.01) middle = math.max(middle, alpha);
        if (depth > 0.09) ends = math.min(ends, alpha);
      }
      expect(middle, greaterThan(0.6), reason: 'shown at the edge itself');
      expect(ends, lessThan(0.05), reason: 'gone where it leaves the box');
    });

    test('a face it meets edge on is left bare', () {
      final g = DecalGeometry();
      // Facing -Z at the -Z face's edge with +X: the +X face is side on.
      final box = DecalBox.facing(
        Vector3(0.5, 0, -0.5),
        Vector3(0, 0, -1),
        0.3,
        0.3,
        0.3,
        0,
      );
      cutter.cut(box, _cube(), Matrix4.identity(), const DecalLook(uv: _uv), g);
      for (final (x, _, z) in _positions(g)) {
        expect(z, closeTo(-0.5025, 1e-6), reason: 'only on the -Z face');
        expect(x, lessThanOrEqualTo(0.5 + 1e-6));
      }
    });

    test("into a moving thing's own space", () {
      final g = DecalGeometry();
      final world = Matrix4.translationValues(5, 0, 0);
      final box = DecalBox.facing(
        Vector3(5, 0, -0.5),
        Vector3(0, 0, -1),
        0.2,
        0.2,
        0.1,
        0,
      );
      cutter.cut(
        box,
        _cube(),
        world,
        const DecalLook(uv: _uv),
        g,
        toSpace: Matrix4.copy(world)..invert(),
      );
      for (final (x, _, _) in _positions(g)) {
        expect(x.abs(), lessThanOrEqualTo(0.1 + 1e-6));
      }
    });
  });

  group('in an engine', () {
    late Engine engine;
    late Graphics3D service;
    const hole = 'assets/decals/hole.decal.json';
    const brief = 'assets/decals/brief.decal.json';
    const mark = 'assets/decals/mark.decal.json';
    const slow = 'assets/decals/slow.decal.json';
    const glossy = 'assets/decals/glossy.decal.json';
    const scorch = 'assets/decals/scorch.decal.json';
    const painted = 'assets/decals/painted.decal.json';

    setUp(() async {
      service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      Uint8List bytes(DecalFile f) =>
          Uint8List.fromList(utf8.encode(f.encode()));
      engine = Engine(
        config: EngineConfig(services: [service]),
        context: EngineContext(
          bundle: TestBundle({
            hole: bytes(const DecalFile(size: (0.1, 0.1))),
            brief: bytes(
              const DecalFile(size: (0.1, 0.1), lifetime: 1, fadeOut: 0.5),
            ),
            mark: bytes(const DecalFile(sprite: 'arrow', size: (0.4, 0.4))),
            slow: bytes(const DecalFile(size: (0.1, 0.3), fadeIn: 1)),
            glossy: bytes(const DecalFile(sprite: 'splat', roughness: 0.3)),
            scorch: bytes(
              const DecalFile(
                sprite: 'scorch',
                size: (0.6, 0.6),
                lifetime: 2,
                fadeOut: 1,
                projected: true,
              ),
            ),
            painted: bytes(
              const DecalFile(texture: 'paint.png', projected: true),
            ),
            _bar: skinnedBarGlb(),
          }),
        ),
      );
      await engine.initialize();
      service.decals.quality = DecalQuality3D.high;
      await service.decals.files.preload([
        hole,
        brief,
        mark,
        slow,
        glossy,
        scorch,
        painted,
      ]);
      await service.models.load(_bar);
    });
    tearDown(() => engine.dispose());

    Decals3DSystem system() =>
        engine.world.systems.whereType<Decals3DSystem>().single;
    final view = frameView(eye: Vector3(0, 0, -5));

    Entity wall({Vector3? at, bool moving = false}) =>
        engine.world.createEntityWithComponents([
          TransformComponent(position: at ?? Vector3(0, 0, 0.5)),
          Cube3DComponent(width: 4, height: 4, depth: 1),
          if (moving) RigidBody3DComponent(),
        ]);

    void frame() {
      system().update(1 / 60);
      service.sceneRenderer.update(view);
    }

    test('on a skinned body: skinned with it, bending as it bends', () {
      final player = AnimationPlayerComponent(playing: false);
      engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _bar),
        player,
      ]);
      service.sceneRenderer.update(view);
      final scene = service.sceneRenderer.scene;
      final body = scene.instances.singleWhere((i) => i.skin != null);
      // On the bar's +X side, 1.8 m up (glTF): all the tip joint's.
      final d = service.decals.place(
        hole,
        at: Vector3(0.1, -1.8, 0),
        normal: Vector3(1, 0, 0),
      );
      frame();
      expect(d.isLaid, isTrue);
      final decal = scene.decals.single;
      expect(decal.skin, same(body.skin), reason: "posed by the bar's palette");
      expect(decal.localBounds, same(body.localBounds));
      final mesh = decal.primitive.data!;
      final skin = mesh.skin!;
      final count = mesh.vertices.length ~/ kVertexFloats;
      for (var i = 0; i < count; i++) {
        expect(skin[i * kSkinFloats], 1, reason: 'the tip joint');
        expect(skin[i * kSkinFloats + 4], closeTo(1, 1e-6));
      }
      // Bent: the tip turns about glTF +Z round (0, 1, 0), a quarter turn a
      // second; (0.1, 1.8, 0) turns with it.
      player.play('bend', fade: 0);
      for (var i = 0; i < 7; i++) {
        engine.world.systems.whereType<Animation3DSystem>().single.update(0.1);
      }
      frame();
      final angle = math.pi / 2 * player.time;
      expect(angle, greaterThan(0.5), reason: 'well bent');
      final wantX = 0.1 * math.cos(angle) - 0.8 * math.sin(angle);
      final wantY = -(1 + 0.1 * math.sin(angle) + 0.8 * math.cos(angle));
      final rows = decal.skin!.rows;
      final w = decal.world.storage;
      var cx = 0.0, cy = 0.0, cz = 0.0;
      for (var i = 0; i < count; i++) {
        final o = i * kVertexFloats + VertexOffsets.position ~/ 4;
        final x = mesh.vertices[o], y = mesh.vertices[o + 1];
        final z = mesh.vertices[o + 2];
        final r = skin[i * kSkinFloats].round() * kPaletteFloats;
        final sx =
            rows[r] * x + rows[r + 1] * y + rows[r + 2] * z + rows[r + 3];
        final sy =
            rows[r + 4] * x + rows[r + 5] * y + rows[r + 6] * z + rows[r + 7];
        final sz =
            rows[r + 8] * x + rows[r + 9] * y + rows[r + 10] * z + rows[r + 11];
        cx += w[0] * sx + w[4] * sy + w[8] * sz + w[12];
        cy += w[1] * sx + w[5] * sy + w[9] * sz + w[13];
        cz += w[2] * sx + w[6] * sy + w[10] * sz + w[14];
      }
      // On the bent bar's side, lifted a hair off it.
      expect(cx / count, closeTo(wantX, 0.01));
      expect(cy / count, closeTo(wantY, 0.01));
      expect(cz / count, closeTo(0, 0.01));
    });

    test('laid on a shape when the next frame is drawn: one mesh', () {
      wall();
      service.sceneRenderer.update(view); // the shape drawn
      final d = service.decals.place(
        hole,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, 0, -1),
      );
      expect(d.isLaid, isFalse);
      frame();
      expect(d.isLaid, isTrue);
      expect(d.surfaces, 1);
      expect(d.triangles, greaterThanOrEqualTo(2));
      final scene = service.sceneRenderer.scene;
      expect(scene.decals, hasLength(1));
      expect(scene.decals.single.castShadows, isFalse);
      // Two more in the same frame: still one mesh, built once more.
      final before = service.decals.rebuilds;
      for (final x in [0.5, -0.5]) {
        service.decals.place(
          hole,
          at: Vector3(x, 0, 0),
          normal: Vector3(0, 0, -1),
        );
      }
      frame();
      expect(scene.decals, hasLength(1));
      expect(service.decals.rebuilds, before + 1);
    });

    test('projected where it asks to be: nothing cut, its box where it was '
        'placed, fading as it goes', () {
      wall();
      service.sceneRenderer.update(view);
      final d = service.decals.place(
        scorch,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, 0, -1),
        turn: 0,
      );
      frame();
      expect(d.isLaid, isTrue);
      expect(d.isProjected, isTrue);
      expect(d.triangles, 0);
      expect(service.decals.projectedDecals, 1);
      final scene = service.sceneRenderer.scene;
      expect(scene.decals, isEmpty, reason: 'no mesh built');
      final p = scene.projectedDecals.single;
      // 0.6 m across, its depth (0.08 m) out of the wall, toward -Z.
      final b = p.box.storage;
      expect((b[12], b[13], b[14]), (0.0, 0.0, 0.0));
      expect(
        math.sqrt(b[0] * b[0] + b[1] * b[1] + b[2] * b[2]),
        closeTo(0.6, 1e-6),
      );
      expect([b[8], b[9]], [0, 0]);
      expect(b[10], closeTo(-0.08, 1e-6));
      expect(p.opacity, 1);
      // Half-way through its fade out, half there.
      for (var i = 0; i < 90; i++) {
        frame();
      }
      expect(p.opacity, closeTo(0.5, 0.05));
      for (var i = 0; i < 40; i++) {
        frame();
      }
      expect(d.isAlive, isFalse);
      expect(scene.projectedDecals, isEmpty);
    });

    test('projected over nothing drawn: kept (terrain, batches)', () {
      service.sceneRenderer.update(view);
      final d = service.decals.place(
        scorch,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, -1, 0),
      );
      frame();
      expect(d.isAlive, isTrue);
      expect(d.isProjected, isTrue);
    });

    test('cut instead on phones, on something moving, or with an image of '
        'its own', () {
      engine.context.movingBodies3D = _Moving();
      wall();
      wall(at: Vector3(0, 0, 10.5), moving: true);
      service.sceneRenderer.update(view);
      service.decals.quality = DecalQuality3D.medium;
      final phone = service.decals.place(
        scorch,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, 0, -1),
      );
      frame();
      expect(phone.isProjected, isFalse);
      expect(phone.surfaces, 1);
      service.decals.quality = DecalQuality3D.high;
      final moving = service.decals.place(
        scorch,
        at: Vector3(0, 0, 10),
        normal: Vector3(0, 0, -1),
      );
      frame();
      expect(moving.isProjected, isFalse);
      expect(moving.surfaces, 1, reason: 'cut onto the moving wall');
      expect(service.decals.projectedDecals, 0);
      expect(service.sceneRenderer.scene.projectedDecals, isEmpty);
      // An image of its own: never projected (its material loads; until
      // then it waits).
      final own = service.decals.place(
        painted,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, 0, -1),
      );
      frame();
      expect(own.isProjected, isFalse);
    });

    test('nothing under it: dropped', () {
      service.sceneRenderer.update(view);
      final d = service.decals.place(
        hole,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, 0, -1),
      );
      frame();
      expect(d.isAlive, isFalse);
    });

    test('on a moving body it rides along', () {
      // What 3-D physics registers: a body that isn't static moves.
      engine.context.movingBodies3D = _Moving();
      final body = wall(moving: true);
      service.sceneRenderer.update(view);
      service.decals.place(
        hole,
        at: Vector3(0, 0, 0),
        normal: Vector3(0, 0, -1),
      );
      frame();
      final scene = service.sceneRenderer.scene;
      final decal = scene.decals.single;
      body.getComponent<TransformComponent>()!.position.setValues(2, 1, 0.5);
      frame();
      final s = decal.world.storage;
      expect((s[12], s[13], s[14]), (2.0, 1.0, 0.5));
    });

    test('past the cap the oldest go; a lifetime ends', () {
      wall();
      service.sceneRenderer.update(view);
      service.decals.quality = const DecalQuality3D(maxDecals: 3);
      final first = service.decals.place(
        hole,
        at: Vector3(-1, 0, 0),
        normal: Vector3(0, 0, -1),
      );
      for (var i = 0; i < 4; i++) {
        service.decals.place(
          hole,
          at: Vector3(i * 0.3, 0, 0),
          normal: Vector3(0, 0, -1),
        );
      }
      for (var i = 0; i < 30; i++) {
        frame();
      }
      expect(service.decals.liveDecals, 3);
      expect(first.isAlive, isFalse);
      final short = service.decals.place(
        brief,
        at: Vector3(1, 1, 0),
        normal: Vector3(0, 0, -1),
      );
      frame();
      expect(short.isLaid, isTrue);
      for (var i = 0; i < 70; i++) {
        frame();
      }
      expect(short.isAlive, isFalse);
    });

    test('a Decal3DComponent lays its decal ahead of it, again when moved', () {
      wall();
      final component = Decal3DComponent(decal: mark);
      final marker = engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0, -0.3)),
        component,
      ]);
      frame();
      frame();
      final first = component.laid;
      expect(first?.isLaid, isTrue);
      marker.getComponent<TransformComponent>()!.position.setValues(1, 0, -0.3);
      frame();
      frame();
      expect(component.laid, isNot(same(first)));
      expect(first!.isAlive, isFalse);
      expect(component.laid!.isLaid, isTrue);
      marker.removeComponent<Decal3DComponent>();
      frame();
      expect(service.decals.liveDecals, 0);
    });

    // The alpha of the first vertex of the first decal mesh drawn.
    double firstAlpha() {
      final data = service.sceneRenderer.scene.decals.first.primitive.data!;
      return data.vertices[VertexOffsets.color ~/ 4 + 3];
    }

    test("a scene's decal is there at once; game code's fades in", () {
      wall();
      // As an editor steps the world: no time passes.
      final marker = engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0, -0.3)),
        Decal3DComponent(decal: slow),
      ]);
      for (var i = 0; i < 2; i++) {
        system().update(0);
        service.sceneRenderer.update(view);
      }
      final c = marker.getComponent<Decal3DComponent>()!;
      expect(c.laid!.isLaid, isTrue);
      expect(firstAlpha(), greaterThan(0.99), reason: 'not faded in');
      engine.world.destroyEntity(marker);
      system().update(0);
      service.sceneRenderer.update(view);
      expect(service.decals.liveDecals, 0);
      service.decals.place(slow, at: Vector3.zero(), normal: Vector3(0, 0, -1));
      system().update(0);
      service.sceneRenderer.update(view);
      expect(firstAlpha(), 0, reason: 'a hit fades in');
    });

    test('a decal knows the size it was laid at', () {
      wall();
      service.sceneRenderer.update(view);
      final d = service.decals.place(
        mark,
        at: Vector3.zero(),
        normal: Vector3(0, 0, -1),
        scale: 2,
      );
      expect(d.width, 0, reason: 'not laid yet');
      frame();
      expect(d.width, closeTo(0.8, 1e-9));
      expect(d.height, closeTo(0.8, 1e-9));
    });

    test('cleared with a seed, decals laid again are laid as they were', () {
      wall();
      service.sceneRenderer.update(view);
      List<double> lay() {
        service.decals.clear(seed: 7);
        final laid = [
          for (var i = 0; i < 4; i++)
            service.decals.place(
              slow,
              at: Vector3(i * 0.4 - 0.6, 0, 0),
              normal: Vector3(0, 0, -1),
            ),
        ];
        frame();
        return [for (final d in laid) d.width];
      }

      final first = lay();
      expect(first.toSet(), hasLength(greaterThan(1)), reason: 'random sizes');
      expect(lay(), first);
    });

    test("a decal component's box: its decal's size, its reach ahead", () {
      wall();
      final c = Decal3DComponent(decal: mark, reach: 0.6);
      final extent = engine.context.definitions.definitionFor(c)!.extent!;
      final box = Aabb3();
      expect(extent.boundsInto(c, box), isTrue);
      expect(
        [box.min.x, box.max.x, box.min.z, box.max.z],
        [-0.25, 0.25, 0, 0.6],
      );
      engine.world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0, -0.3)),
        c,
      ]);
      frame();
      frame();
      extent.boundsInto(c, box);
      expect(box.max.x, closeTo(0.2, 1e-9), reason: 'as laid');
      expect(box.max.y, closeTo(0.2, 1e-9));
    });

    test('with a roughness of its own, a built-in decal is not metal', () {
      wall();
      service.sceneRenderer.update(view);
      service.decals.place(
        glossy,
        at: Vector3.zero(),
        normal: Vector3(0, 0, -1),
      );
      frame();
      final own = service.sceneRenderer.scene.decals.single.material.data;
      expect(own.roughness, 0.3);
      expect(own.metallic, 0, reason: 'its metal map is not used');
      service.decals
        ..clear()
        ..place(hole, at: Vector3.zero(), normal: Vector3(0, 0, -1));
      frame();
      final plain = service.sceneRenderer.scene.decals.single.material.data;
      expect(plain.metallic, 1, reason: 'the map as drawn');
    });

    test('saved and loaded with a scene', () {
      final context = EngineContext(extensions: [Graphics3D()]);
      addTearDown(context.dispose);
      final copy =
          context.definitions.decode(
                jsonDecode(
                      jsonEncode(
                        context.definitions.encode(
                          Decal3DComponent(decal: mark, scale: 2),
                        ),
                      ),
                    )
                    as Map<String, dynamic>,
              )!
              as Decal3DComponent;
      expect(copy.decal, mark);
      expect(copy.scale, 2);
      expect(copy.visible, isTrue);
    });
  });
}

/// Takes any entity with a rigid body to move, as 3-D physics would a
/// dynamic one.
final class _Moving implements MovingBodies3D {
  @override
  bool moves(Entity entity) => entity.hasComponent<RigidBody3DComponent>();
}
