@Tags(['gpu', 'graphics3d'])
library;

// The world outdoors from a scene to pixels: a day's sky and light by the
// hour, surroundings that follow them, grass, water and rain.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _w = 320, _h = 180;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final skip = gpuUnavailableReason();

  late Engine engine;
  late Graphics3D service;

  setUp(() async {
    service = Graphics3D();
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({cubePath: cubeGlb()})),
    );
    await engine.initialize();
    service.sceneRenderer
      ..pixelRatio = 1
      ..grassQuality = 1;
  });
  tearDown(() => engine.dispose());

  Entity add(String name, List<Component> components, {Vector3? at}) {
    final entity = engine.world.createEntity(name: name)
      ..addComponent(TransformComponent(position: at ?? Vector3.zero()));
    components.forEach(entity.addComponent);
    return entity;
  }

  final view = frameView(
    eye: Vector3(0, -2.2, -9),
    target: Vector3(0, -1, 6),
    size: const ui.Size(_w + 0.0, _h + 0.0),
  );

  /// The view once its sky and surroundings have been worked out.
  Future<RgbaPixels> look(String name) async {
    final renderer = service.sceneRenderer;
    late ui.Image image;
    for (var i = 0; i < 14; i++) {
      engine.world.update(1 / 60);
      renderer.update(view);
      final recorder = ui.PictureRecorder();
      renderer.render(ui.Canvas(recorder), view);
      await renderer.lastFrame;
      final picture = recorder.endRecording();
      if (i == 13) image = await picture.toImage(_w, _h);
      picture.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
    final pixels = await readPixels(image);
    final out = Platform.environment['LOOK_OUT'];
    if (out != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$out/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.sublistView(png!));
    }
    return pixels;
  }

  double bright(List<int> c) => (c[0] + c[1] + c[2]) / 3;

  test('a day goes by over a field', () async {
    add('ground', [Plane3DComponent(
        width: 200,
        depth: 200,
        color: const ui.Color(0xFF55602E),
      )]);
    add('post', [
      Cube3DComponent(height: 2),
    ], at: Vector3(-2, -1, 0));
    add('field', [
      Grass3DComponent(width: 60, depth: 60, reach: 40),
    ], at: Vector3(0, 0, 0));
    add('sky', [EnvironmentComponent(clouds: 0.3)]);
    final time = TimeOfDayComponent(hour: 11, day: 172);
    add('time', [time]);

    final day = await look('field_day');
    final above = day.atFraction(0.8, 0.05);
    expect(above[2], greaterThan(above[0] + 15), reason: 'blue: $above');
    final grass = day.atFraction(0.7, 0.8);
    expect(grass[1], greaterThan(grass[2]), reason: 'green: $grass');
    expect(service.sceneRenderer.scene.environment.map, isNotNull);

    time.hour = 19.2;
    final evening = await look('field_evening');
    expect(
      bright(evening.atFraction(0.8, 0.05)),
      lessThan(bright(above)),
    );
    time.hour = 0;
    final night = await look('field_night');
    final dark = night.atFraction(0.8, 0.05);
    expect(bright(dark), lessThan(60), reason: '$dark');
    expect(bright(night.atFraction(0.7, 0.8)), lessThan(bright(grass) / 2));
  }, skip: skip);

  test('rain on a lake', () async {
    add('ground', [Plane3DComponent(width: 12, depth: 40, color: const ui.Color(0xFF9A8763))], at: Vector3(9, -0.2, 6));
    add('lake', [Water3DComponent(width: 200, depth: 200)]);
    add('time', [TimeOfDayComponent(hour: 14)]);
    final weather = WeatherComponent(kind: WeatherKind.clear, change: 0);
    add('weather', [weather]);
    final clear = await look('lake_clear');
    weather.kind = WeatherKind.rain;
    final rain = await look('lake_rain');
    final (a, b) = (clear.atFraction(0.3, 0.05), rain.atFraction(0.3, 0.05));
    expect(a[2] - a[0], greaterThan(b[2] - b[0] + 20), reason: '$a to $b');
    expect(service.renderer.stats.instances, greaterThan(0));
    expect(service.sceneRenderer.scene.waters, hasLength(1));
  }, skip: skip);
}
