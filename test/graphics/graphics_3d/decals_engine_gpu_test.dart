@Tags(['gpu', 'graphics3d'])
library;

// Decals through the engine on a real GPU: a hole laid on a skinned bar
// bends with it (drawn where the bent bar has it, not where it was laid),
// and decals that ask to be projected are, at high quality — a scorch on a
// floor darkens it, a floor beyond it is left, and turning projected
// decals off in the renderer takes them away. With DECAL_SHOTS set to a
// folder, the frames are saved there (skinned.png, projected.png).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _size = 512;
const _bar = 'assets/models/bar.glb';
const _hole = 'assets/decals/hole.decal.json';
const _scorch = 'assets/decals/scorch.decal.json';
const _shot = 'assets/decals/shot.decal.json';
const _grime = 'assets/decals/grime.decal.json';

Uint8List _bytes(DecalFile f) => Uint8List.fromList(utf8.encode(f.encode()));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = gpuUnavailableReason();

  late Engine engine;
  late Graphics3D service;

  setUp(() async {
    if (skip != null) return;
    service = Graphics3D();
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(
        bundle: TestBundle({
          _bar: skinnedBarGlb(),
          _hole: _bytes(const DecalFile(size: (0.16, 0.16), rotation: (0, 0))),
          _scorch: _bytes(
            const DecalFile(
              sprite: 'scorch',
              size: (1.8, 1.8),
              depth: 0.6,
              rotation: (0, 0),
              projected: true,
            ),
          ),
          _shot: _bytes(
            const DecalFile(size: (0.3, 0.3), depth: 0.2, projected: true),
          ),
          _grime: _bytes(
            const DecalFile(
              sprite: 'grime',
              size: (1.1, 1.1),
              depth: 0.9,
              rotation: (0, 0),
              color: 0xFF3A2A1A,
              projected: true,
            ),
          ),
        }),
      ),
    );
    await engine.initialize();
    expect(service.isSupported, isTrue, reason: service.unsupportedReason);
    service.decals.quality = DecalQuality3D.high;
    await service.decals.files.preload([_hole, _scorch, _shot, _grime]);
  });
  tearDown(() async {
    if (skip == null) await engine.dispose();
  });

  void light() {
    engine.world
      ..createEntityWithComponents([
        TransformComponent(euler: Vector3(-0.9, 0.5, 0)),
        Light3DComponent(kind: Light3DKind.directional, intensity: 3),
      ])
      ..createEntityWithComponents([EnvironmentComponent()]);
  }

  void step(FrameView view) {
    engine.world.systems.whereType<Decals3DSystem>().single.update(1 / 60);
    service.sceneRenderer.update(view);
  }

  Future<(RgbaPixels, ui.Image)> draw(FrameView view) async {
    final renderer = service.sceneRenderer..pixelRatio = 1;
    renderer.update(view);
    final recorder = ui.PictureRecorder();
    renderer.render(ui.Canvas(recorder), view);
    expect(await renderer.lastFrame, isTrue);
    final image = await recorder.endRecording().toImage(_size, _size);
    return (await readPixels(image), image);
  }

  Future<void> save(ui.Image image, String name) async {
    final to = Platform.environment['DECAL_SHOTS'];
    if (to == null) return;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$to/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  }

  /// Where [p] is in [view]'s frame, as fractions across and down.
  (double, double) onScreen(FrameView view, Vector3 p) {
    final m = view.viewProjection.storage;
    final x = m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12];
    final y = m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13];
    final w = m[3] * p.x + m[7] * p.y + m[11] * p.z + m[15];
    return (0.5 + 0.5 * x / w, 0.5 + 0.5 * y / w);
  }

  int bright(List<int> p) => p[0] + p[1] + p[2];

  test('a hole on a skinned bar bends with it', () async {
    light();
    await service.models.load(_bar);
    final player = AnimationPlayerComponent(playing: false);
    engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _bar),
      player,
    ]);
    final view = frameView(
      eye: Vector3(-0.45, -1.25, -3),
      target: Vector3(-0.45, -1.25, 0),
      size: const Size(_size + 0.0, _size + 0.0),
    );
    service.sceneRenderer.update(view);
    // On the face toward the camera, 1.8 m up: the tip joint's.
    final hole = service.decals.place(
      _hole,
      at: Vector3(0, -1.8, -0.1),
      normal: Vector3(0, 0, -1),
    );
    step(view);
    expect(hole.isLaid, isTrue);
    expect(hole.isProjected, isFalse);
    // Bent: the tip turns about glTF +Z round (0, 1, 0).
    player.play('bend', fade: 0);
    final animation = engine.world.systems
        .whereType<Animation3DSystem>()
        .single;
    for (var i = 0; i < 8; i++) {
      animation.update(0.1);
    }
    step(view);
    final angle = math.pi / 2 * player.time;
    final bent = Vector3(
      -0.8 * math.sin(angle),
      -(1 + 0.8 * math.cos(angle)),
      -0.1,
    );
    final (marked, image) = await draw(view);
    await save(image, 'skinned.png');
    service.decals.remove(hole);
    step(view);
    final (bare, _) = await draw(view);
    final (fx, fy) = onScreen(view, bent);
    final (sx, sy) = onScreen(view, Vector3(0, -1.8, -0.1));
    // ignore: avoid_print
    print(
      'SKINNED bent ${(angle * 180 / math.pi).toStringAsFixed(0)} deg: at '
      'the hole ${bright(bare.atFraction(fx, fy))} -> '
      '${bright(marked.atFraction(fx, fy))}; where it was laid '
      '${bright(bare.atFraction(sx, sy))} -> '
      '${bright(marked.atFraction(sx, sy))}',
    );
    expect(
      bright(marked.atFraction(fx, fy)),
      lessThan(bright(bare.atFraction(fx, fy)) ~/ 2),
      reason: 'the hole is where the bent bar has it',
    );
    expect(
      bright(marked.atFraction(sx, sy)),
      closeTo(bright(bare.atFraction(sx, sy)), 6),
      reason: 'nothing left where it was laid',
    );
  }, skip: skip);

  test(
    'projected at high quality: a scorch, holes, grime round a corner',
    () async {
      light();
      engine.world
        // The floor, its top at y = 0 (up is -Y).
        ..createEntityWithComponents([
          TransformComponent(position: Vector3(0, 0.1, 2)),
          Cube3DComponent(
            width: 10,
            height: 0.2,
            depth: 10,
            color: const ui.Color(0xFF7F8A90),
            roughness: 0.9,
          ),
        ])
        // A wall behind, its face at z = 3.9.
        ..createEntityWithComponents([
          TransformComponent(position: Vector3(0, -2, 4)),
          Cube3DComponent(
            width: 10,
            height: 4,
            depth: 0.2,
            color: const ui.Color(0xFFE2D8C6),
            roughness: 0.8,
          ),
        ])
        // A crate on the floor.
        ..createEntityWithComponents([
          TransformComponent(position: Vector3(1.1, -0.5, 2.2)),
          Cube3DComponent(color: const ui.Color(0xFF9C7A52), roughness: 0.7),
        ]);
      final view = frameView(
        eye: Vector3(-0.9, -2.1, -1.9),
        target: Vector3(0.1, -0.9, 2.6),
        size: const Size(_size + 0.0, _size + 0.0),
      );
      service.sceneRenderer.update(view);
      // A frame first: the sky's lighting made.
      await draw(view);
      final scorchAt = Vector3(-0.3, 0, 1.6);
      service.decals.place(_scorch, at: scorchAt, normal: Vector3(0, -1, 0));
      for (final (x, y) in [(-1.2, -1.5), (-0.7, -1.9), (0.1, -1.4)]) {
        service.decals.place(
          _shot,
          at: Vector3(x, y, 3.9),
          normal: Vector3(0, 0, -1),
        );
      }
      // On the crate's near left edge, facing out between its two faces.
      service.decals.place(
        _grime,
        at: Vector3(0.6, -0.5, 1.7),
        normal: Vector3(-1, 0, -1)..normalize(),
      );
      step(view);
      expect(service.decals.projectedDecals, 5);
      expect(service.decals.meshes, 0, reason: 'nothing cut');
      final (marked, image) = await draw(view);
      expect(service.renderer.stats.projectedDecals, 5);
      await save(image, 'projected.png');
      service.renderer.projectedDecals = false;
      final (bare, _) = await draw(view);
      expect(service.renderer.stats.projectedDecals, 0);
      final (cx, cy) = onScreen(view, scorchAt);
      final (ox, oy) = onScreen(view, Vector3(1.5, 0, 0.8));
      expect([ox, oy], everyElement(inInclusiveRange(0.05, 0.95)));
      // ignore: avoid_print
      print(
        'PROJECTED scorch ${bright(bare.atFraction(cx, cy))} -> '
        '${bright(marked.atFraction(cx, cy))}; floor beyond it '
        '${bright(bare.atFraction(ox, oy))} -> '
        '${bright(marked.atFraction(ox, oy))}; ${service.renderer.stats}',
      );
      expect(
        bright(marked.atFraction(cx, cy)),
        lessThan(bright(bare.atFraction(cx, cy)) * 2 ~/ 3),
        reason: 'scorched',
      );
      expect(
        bright(marked.atFraction(ox, oy)),
        closeTo(bright(bare.atFraction(ox, oy)), 6),
        reason: 'the floor beyond it as it was',
      );
    },
    skip: skip,
  );
}
