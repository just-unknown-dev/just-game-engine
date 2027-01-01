// 2-D skeletons in a world: read once, its atlas with it; its clip played
// with no animator, the last step kept to draw between; drawn, every part
// in one pass; a socket kept on its bone, mirrored when it faces left; a
// file read again when told.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _path = 'assets/skeletons/arm.skeleton2d.json';

const _arm = Skeleton2DFile(
  atlas: 'assets/sprites/arm.json',
  bones: [
    Bone2D(name: 'root'),
    Bone2D(name: 'upper', parent: 'root', length: 30),
    Bone2D(name: 'hand', parent: 'upper', x: 30),
  ],
  slots: [
    Slot2D(name: 'upper', bone: 'upper', attachment: 'f0'),
    Slot2D(name: 'hand', bone: 'hand', attachment: 'f1'),
  ],
  skins: [
    Skin2D(
      name: 'default',
      attachments: {
        'upper': {'f0': Attachment2D(image: 'f0', x: 15, width: 30, height: 8)},
        'hand': {'f1': Attachment2D(image: 'f1')},
      },
    ),
  ],
  clips: {
    'raise': Clip2D(
      name: 'raise',
      duration: 1,
      bones: {
        'upper': {
          'rotate': [Key2D(0, 0), Key2D(1, -90)],
        },
      },
    ),
  },
);

class _Loader extends SpriteAssetLoader {
  @override
  Future<ui.Image> loadImage(String path) async => _image();

  @override
  Future<SpriteAtlas> loadAtlas(String path) => SpriteAtlas.fromJson({
    'frames': {
      for (var i = 0; i < 2; i++)
        'f$i': {
          'frame': {'x': i * 4, 'y': 0, 'w': 4, 'h': 4},
          'sourceSize': {'w': 4, 'h': 4},
          'spriteSourceSize': {'x': 0, 'y': 0, 'w': 4, 'h': 4},
        },
    },
    'meta': {
      'image': 'arm.png',
      'size': {'w': 8, 'h': 4},
    },
  }, loadImage: (_) async => _image());

  static ui.Image _image() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint());
    return recorder.endRecording().toImageSync(8, 4);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late World world;
  late Map<String, String> files;
  var reads = 0;

  setUp(() {
    files = {_path: _arm.encode()};
    reads = 0;
    final context = EngineContext()..sprites = _Loader();
    context.skeletons2D.readText = (path) async {
      reads++;
      return files[path]!;
    };
    world = World(context: context)..initialize();
    world.addSystem(Skeleton2DSystem());
  });
  tearDown(() => world.dispose());

  Future<void> settle() async {
    world.update(1 / 60);
    await pumpEventQueue();
    world.update(1 / 60);
  }

  test(
    'read once, with its atlas; its clip played; the last step kept',
    () async {
      final skeleton = Skeleton2DComponent(skeleton: _path, clip: 'raise');
      final entity = world.createEntityWithComponents([
        TransformComponent(),
        skeleton,
      ], name: 'Arm');
      world.createEntityWithComponents([
        TransformComponent(),
        Skeleton2DComponent(skeleton: _path),
      ]);
      await settle();
      final instance = skeleton.instance!;
      expect(reads, 1, reason: 'one file for two skeletons');
      expect(instance.atlas, isNotNull);
      expect(
        entity.getComponent<RenderItemsComponent>()!.items.single,
        isA<Skeleton2DRenderItem>(),
      );
      for (var i = 0; i < 28; i++) {
        world.update(1 / 60);
      }
      // Half a second in: the upper arm turned 45° anticlockwise, the hand
      // up and right of the shoulder (+Y down).
      final hand = Float64List(6);
      instance.boneAt(2, 1, hand);
      expect(hand[4], closeTo(30 * 0.7071, 0.6));
      expect(hand[5], closeTo(-30 * 0.7071, 0.6));
      final before = Float64List(6);
      instance.boneAt(2, 0, before);
      expect(before[5], greaterThan(hand[5]), reason: 'the step before');
    },
  );

  test('drawn: every part in one pass, lit and shadowed when asked', () async {
    final skeleton = Skeleton2DComponent(skeleton: _path, castsShadows: true);
    final entity = world.createEntityWithComponents([
      TransformComponent(),
      skeleton,
    ]);
    await settle();
    final item =
        entity.getComponent<RenderItemsComponent>()!.items.single
            as Skeleton2DRenderItem;
    expect(item.visible, isTrue);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final context = RenderContext(world: world, size: const Size(100, 100));
    item.render(canvas, context, entity);
    expect(item.paintNormals(canvas, context, entity, flat: true), isTrue);
    expect(item.paintSilhouette(canvas, context, entity), isTrue);
    expect(item.paintNormals(canvas, context, entity, flat: false), isFalse);
    recorder.endRecording().dispose();
  });

  test('a socket stays on its bone, mirrored when it faces left', () async {
    final skeleton = Skeleton2DComponent(skeleton: _path);
    final arm = world.createEntityWithComponents([
      TransformComponent(position: Vector3(100, 50, 0)),
      skeleton,
    ]);
    final sword = world.createEntityWithComponents([
      TransformComponent(),
      ParentComponent(parentId: arm.id),
      Socket2DComponent(bone: 'hand'),
    ]);
    await settle();
    final at = sword.getComponent<TransformComponent>()!.position;
    expect(at.x, closeTo(130, 1e-6));
    expect(at.y, closeTo(50, 1e-6));
    skeleton.flipX = true;
    world.update(1 / 60);
    expect(at.x, closeTo(70, 1e-6), reason: 'mirrored about the origin');
  });

  test('a file told to be read again is', () async {
    final skeleton = Skeleton2DComponent(skeleton: _path);
    world.createEntityWithComponents([TransformComponent(), skeleton]);
    await settle();
    expect(skeleton.instance!.data.boneCount, 3);
    files[_path] = _arm
        .copyWith(
          bones: [
            ..._arm.bones,
            const Bone2D(name: 'finger', parent: 'hand'),
          ],
        )
        .encode();
    world.context.skeletons2D.reload(_path);
    await settle();
    expect(skeleton.instance!.data.boneCount, 4);
    expect(reads, 2);
  });
}
