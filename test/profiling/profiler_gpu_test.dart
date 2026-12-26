@Tags(['gpu', 'graphics3d'])
library;

// A 3-D frame in the profiler, and its picture taken apart, on a real GPU.
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/testing.dart';

import '../graphics/graphics_3d/fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a 3-D frame is recorded, and what its picture costs', () async {
    final service = Graphics3D();
    final engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({cubePath: cubeGlb()})),
    );
    await engine.initialize();
    addTearDown(engine.dispose);
    engine.world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0, 4)),
      Cube3DComponent(),
    ], name: 'Cube');
    expect(
      (await engine.profilerService.handle('gpu'))['error'],
      isNotNull,
      reason: 'nothing drawn yet',
    );

    final view = frameView(
      eye: Vector3(0, -2, -6),
      target: Vector3(0, 0, 4),
      size: const ui.Size(320, 180),
    );
    engine
      ..start()
      ..profiler.start();
    Future<void> draw(int frame) async {
      engine.gameLoop.tick(Duration(microseconds: frame * 16667));
      final recorder = ui.PictureRecorder();
      engine.profiler.span(
        ProfileFrame.draw,
        () => service.sceneRenderer.render(ui.Canvas(recorder), view),
      );
      await service.sceneRenderer.lastFrame;
      recorder.endRecording().dispose();
    }

    for (var i = 0; i < 4; i++) {
      await draw(i);
    }
    engine.profiler.stop();
    final frame = engine.profiler.last!;
    expect(frame.counters['Draw calls'], greaterThan(0));
    expect(frame.counters['Triangles'], greaterThanOrEqualTo(12));
    final names = {for (final s in frame.spans) s.name: s.depth};
    expect(names['Follow the world'], 1);
    expect(names['Record the passes'], 1);
    expect(names['Shadow maps'], 2);

    final answer = await engine.profilerService.handle('gpu');
    expect(answer['error'], isNull);
    expect(answer['gpuMs'], greaterThan(0));
    expect([
      for (final part in answer['parts']! as List) (part as List).first,
    ], containsAll(['Sun shadows', 'Sky and clouds']));
    expect(engine.profilerService.about['Graphics'], isNotNull);
    // The game's picture goes on afterwards.
    await draw(5);
    expect(service.sceneRenderer.lastFrame, completion(isTrue));
  }, skip: gpuUnavailableReason());
}
