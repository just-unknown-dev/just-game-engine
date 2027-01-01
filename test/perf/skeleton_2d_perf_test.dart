// What 2-D skeletons cost a frame: 30 of 40 bones, each with 10 bendable
// parts of 30 points held by two bones (300 points a skeleton), a clip
// keying every bone — the fixed step (clip sampled, world worked out) and
// the drawing (CPU skinning into the batches, recorded). Prints what it
// measured and fails only when something is badly wrong. Tagged `perf`:
// `flutter test --tags perf --run-skipped`. On a phone, profile the
// showcase instead: the target there is under 2 ms a frame.
@Tags(['perf'])
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _bones = 40, _parts = 10, _points = 30, _count = 30;

Skeleton2DFile _file() {
  final bones = <Bone2D>[const Bone2D(name: 'b0', length: 10)];
  for (var i = 1; i < _bones; i++) {
    // A branching tree: each bone hangs from one of the first ones.
    bones.add(
      Bone2D(
        name: 'b$i',
        parent: 'b${(i - 1) ~/ 3}',
        x: 10,
        rotation: (i % 3 - 1) * 30.0,
        length: 10,
      ),
    );
  }
  Attachment2D mesh(int part) {
    final a = 'b${part * 3 % _bones}', b = 'b${(part * 3 + 1) % _bones}';
    final uvs = <double>[];
    final weights = <List<VertexWeight2D>>[];
    for (var i = 0; i < _points; i++) {
      final t = i / (_points - 1);
      uvs.addAll([t, i.isEven ? 0 : 1]);
      weights.add([
        VertexWeight2D(bone: a, x: t * 20, y: i.isEven ? -3 : 3, weight: 1 - t),
        VertexWeight2D(
          bone: b,
          x: t * 20 - 10,
          y: i.isEven ? -3 : 3,
          weight: t,
        ),
      ]);
    }
    return Attachment2D(
      kind: Attachment2DKind.mesh,
      image: 'part',
      uvs: uvs,
      weights: weights,
      triangles: [
        for (var i = 0; i + 2 < _points; i++) ...[i, i + 1, i + 2],
      ],
    );
  }

  return Skeleton2DFile(
    atlas: 'atlas.json',
    bones: bones,
    slots: [
      for (var p = 0; p < _parts; p++)
        Slot2D(name: 's$p', bone: 'b${p * 3 % _bones}', attachment: 'm'),
    ],
    skins: [
      Skin2D(
        name: 'default',
        attachments: {
          for (var p = 0; p < _parts; p++) 's$p': {'m': mesh(p)},
        },
      ),
    ],
    clips: {
      'wave': Clip2D(
        name: 'wave',
        bones: {
          for (var i = 0; i < _bones; i++)
            'b$i': {
              'rotate': [
                const Key2D(0, -10),
                const Key2D(0.5, 10),
                const Key2D(1, -10),
              ],
            },
        },
      ),
    },
  );
}

class _Loader extends SpriteAssetLoader {
  @override
  Future<ui.Image> loadImage(String path) async => _image();

  @override
  Future<SpriteAtlas> loadAtlas(String path) => SpriteAtlas.fromJson({
    'frames': {
      'part': {
        'frame': {'x': 0, 'y': 0, 'w': 32, 'h': 8},
        'sourceSize': {'w': 32, 'h': 8},
        'spriteSourceSize': {'x': 0, 'y': 0, 'w': 32, 'h': 8},
      },
    },
    'meta': {
      'image': 'atlas.png',
      'size': {'w': 32, 'h': 8},
    },
  }, loadImage: (_) async => _image());

  static ui.Image _image() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint()..color = const Color(0xFF80C060));
    return recorder.endRecording().toImageSync(32, 8);
  }
}

int _median(List<int> samples) {
  final sorted = [...samples]..sort();
  return sorted[sorted.length ~/ 2];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('30 skeletons of 40 bones and 300 bending points', () async {
    final file = _file();
    expect(file.validate(), isEmpty);
    final context = EngineContext()..sprites = _Loader();
    context.skeletons2D.readText = (_) async => file.encode();
    final world = World(context: context)..initialize();
    addTearDown(world.dispose);
    world.addSystem(Skeleton2DSystem());
    final items = <(Entity, Skeleton2DRenderItem)>[];
    final components = <Skeleton2DComponent>[];
    for (var i = 0; i < _count; i++) {
      final c = Skeleton2DComponent(
        skeleton: 'goblins.skeleton2d.json',
        clip: 'wave',
      );
      components.add(c);
      final e = world.createEntityWithComponents([
        TransformComponent(position: Vector3(i * 30.0, 100, 0)),
        c,
      ]);
      items.add((e, Skeleton2DRenderItem(c)));
    }
    world.update(1 / 60);
    await pumpEventQueue();
    world.update(1 / 60);
    expect(components.every((c) => c.instance != null), isTrue);

    final steps = <int>[], draws = <int>[];
    final watch = Stopwatch();
    for (var frame = 0; frame < 150; frame++) {
      watch
        ..reset()
        ..start();
      world.update(1 / 60);
      watch.stop();
      steps.add(watch.elapsedMicroseconds);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final context = RenderContext(world: world, size: const Size(1000, 400));
      watch
        ..reset()
        ..start();
      for (final (e, item) in items) {
        item.render(canvas, context, e);
      }
      watch.stop();
      draws.add(watch.elapsedMicroseconds);
      recorder.endRecording().dispose();
    }
    // The first frames warm the JIT up.
    final step = _median(steps.skip(30).toList());
    final draw = _median(draws.skip(30).toList());
    debugPrint(
      '2-D skeletons ($_count × $_bones bones × ${_parts * _points} points): '
      'step ${step / 1000} ms, draw ${draw / 1000} ms a frame (median, JIT)',
    );
    expect(step + draw, lessThan(50000), reason: 'badly wrong past 50 ms');
    expect(math.max(step, 1), greaterThan(0));
  });
}
