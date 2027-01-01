// Pixel art kept crisp: the camera draws with a zoom at which an art pixel
// is a whole number of device pixels, from a position on whole device
// pixels, while its own zoom and position keep what they were set to.

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  OutputCamera camera({
    double zoom = 3.7,
    Offset position = const Offset(0.37, 0.12),
    double unit = 1,
    double ratio = 1,
  }) => OutputCamera(
    zoom: zoom,
    position: position,
    viewportSize: const Size(64, 64),
  )
    ..pixelArtUnit = unit
    ..devicePixelRatio = ratio;

  test('the zoom brought down to whole device pixels an art pixel', () {
    expect(camera(zoom: 3.7).drawnZoom, 3);
    expect(camera(zoom: 4).drawnZoom, 4);
    // A Pixel 8: 2.625 device pixels a logical one; art drawn 4 units a
    // pixel at zoom 0.5 covers 5.25 device pixels: 5.
    final phone = camera(zoom: 0.5, unit: 4, ratio: 2.625);
    expect(phone.drawnZoom * 4 * 2.625, closeTo(5, 1e-9));
    expect(camera(zoom: 0.3).drawnZoom, 0.3, reason: 'under 1: as set');
    final c = camera();
    expect(c.zoom, 3.7, reason: 'its own zoom kept');
  });

  test('drawn from whole device pixels, within one of where it is', () {
    for (final ratio in [1.0, 2.0, 2.625]) {
      for (final p in const [
        Offset(0.37, 0.12),
        Offset(-123.456, 78.9),
        Offset(10.5, -0.25),
      ]) {
        final c = camera(position: p, ratio: ratio);
        final k = c.drawnZoom * ratio;
        final drawn = c.drawnPosition;
        final ox = 32 * ratio - drawn.dx * k, oy = 32 * ratio - drawn.dy * k;
        expect(ox, closeTo(ox.roundToDouble(), 1e-6), reason: '$p at $ratio');
        expect(oy, closeTo(oy.roundToDouble(), 1e-6));
        expect((drawn - p).dx.abs() * k, lessThanOrEqualTo(0.5 + 1e-9));
        expect((drawn - p).dy.abs() * k, lessThanOrEqualTo(0.5 + 1e-9));
        expect(c.position, p, reason: 'its own position kept');
      }
    }
  });

  test('a camera easing by a fraction of a pixel still gets there', () {
    final c = camera(position: Offset.zero);
    final seen = <double>{};
    for (var i = 0; i < 60; i++) {
      c.position += const Offset(0.05, 0);
      seen.add(c.drawnPosition.dx);
    }
    expect(c.position.dx, closeTo(3, 1e-9));
    expect(c.drawnPosition.dx, closeTo(3, 1 / 3 / 2 + 1e-9));
    expect(seen.length, greaterThan(5), reason: 'moved in whole pixels');
  });

  test('screen and world agree with what is drawn', () {
    final c = camera(position: const Offset(5.3, -2.6));
    final world = const Offset(7, 1);
    final screen = c.worldToScreen(world);
    expect(c.screenToWorld(screen).dx, closeTo(world.dx, 1e-9));
    expect(c.screenToWorld(screen).dy, closeTo(world.dy, 1e-9));
    final m = Matrix4.zero();
    c.canvasMatrixInto(m);
    final through = MatrixUtils.transformPoint(m, world);
    expect(through.dx, closeTo(screen.dx, 1e-6));
    expect(through.dy, closeTo(screen.dy, 1e-6));
    final bounds = c.visibleBounds;
    expect(bounds.width, closeTo(64 / 3, 1e-9));
    expect(bounds.center.dx, closeTo(c.drawnPosition.dx, 1e-9));
    expect(bounds.center.dy, closeTo(c.drawnPosition.dy, 1e-9));
  });

  test('art pixels drawn whole: no partly covered device pixels', () async {
    Future<Uint8List> drawn(OutputCamera c) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      c.applyTransform(canvas, const Size(64, 64));
      final paint = Paint()..color = const Color(0xFFFFFFFF);
      for (var x = -6; x < 6; x++) {
        canvas.drawRect(Rect.fromLTWH(x * 2.0, 0, 1, 1), paint);
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(64, 64);
      final data = (await image.toByteData())!.buffer.asUint8List();
      picture.dispose();
      image.dispose();
      return data;
    }

    int partial(Uint8List rgba) {
      var n = 0;
      for (var i = 3; i < rgba.length; i += 4) {
        if (rgba[i] != 0 && rgba[i] != 255) n++;
      }
      return n;
    }

    final snapped = await drawn(camera(position: const Offset(0.37, 0.12)));
    expect(partial(snapped), 0);
    final loose = await drawn(
      camera(position: const Offset(0.37, 0.12), unit: 0),
    );
    expect(partial(loose), greaterThan(0), reason: 'unsnapped, it smears');
  });

  test('not snapped when turned, off, or seeing space', () {
    expect((camera()..rotation = 0.1).drawnZoom, 3.7);
    expect(camera(unit: 0).drawnZoom, 3.7);
    expect((camera()..inSpace = true).drawnPosition, const Offset(0.37, 0.12));
  });

  test('a live virtual camera sets it, and it is saved with the scene', () {
    final world = World();
    addTearDown(world.dispose);
    final output = OutputCamera(viewportSize: const Size(64, 64));
    final brain = CameraBrain(output);
    final shot = VirtualCameraComponent(zoom: 3, pixelArtUnit: 2);
    world.createEntityWithComponents([TransformComponent(), shot]);
    brain.evaluate(world, 1 / 60);
    expect(output.pixelArtUnit, 2);
    shot.pixelArtUnit = 0;
    brain.evaluate(world, 1 / 60);
    expect(output.pixelArtUnit, 0);

    final engine = Engine();
    addTearDown(engine.dispose);
    final definitions = engine.context.definitions;
    final back =
        definitions.decode(
              definitions.encode(VirtualCameraComponent(pixelArtUnit: 4))!,
            )!
            as VirtualCameraComponent;
    expect(back.pixelArtUnit, 4);
  });
}
