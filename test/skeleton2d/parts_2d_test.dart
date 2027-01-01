// A 2-D skeleton's parts: a clip's draw order keyed (a hand behind the
// body, then in front), taken by a blend from half way; skins worn
// together, a later one's part over an earlier's; a part the game sets
// staying over the clips; a flip-book turning with time; hitboxes in the
// world, mirrored with the skeleton.
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _path = 'assets/skeletons/goblin.skeleton2d.json';

const _goblin = Skeleton2DFile(
  atlas: 'assets/sprites/goblin.json',
  bones: [
    Bone2D(name: 'root'),
    Bone2D(name: 'arm', parent: 'root', length: 30),
    Bone2D(name: 'hand', parent: 'arm', x: 30),
  ],
  slots: [
    Slot2D(name: 'back', bone: 'root', attachment: 'f0'),
    Slot2D(name: 'body', bone: 'root', attachment: 'f0'),
    Slot2D(name: 'hand', bone: 'hand', attachment: 'fist'),
    Slot2D(name: 'hit', bone: 'hand', attachment: 'hit'),
  ],
  skins: [
    Skin2D(
      name: 'default',
      attachments: {
        'back': {'f0': Attachment2D(image: 'f0')},
        'body': {'f0': Attachment2D(image: 'f0')},
        'hand': {
          'fist': Attachment2D(image: 'f0'),
          'claw': Attachment2D(image: 'f1'),
        },
        'hit': {
          'hit': Attachment2D(
            kind: Attachment2DKind.box,
            vertices: [-2, -2, 2, -2, 2, 2, -2, 2],
          ),
        },
      },
    ),
    Skin2D(
      name: 'red',
      attachments: {
        'body': {'f0': Attachment2D(image: 'f1')},
      },
    ),
    Skin2D(
      name: 'blue',
      attachments: {
        'body': {'f0': Attachment2D(image: 'f0', x: 1)},
        'back': {'cape': Attachment2D(image: 'f1')},
      },
    ),
  ],
  clips: {
    'swing': Clip2D(
      name: 'swing',
      attachments: {
        'hand': [(0, 'claw')],
      },
      drawOrder: [
        (0.5, ['hand']),
      ],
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
      'image': 'goblin.png',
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

  test('a clip keys the draw order; a blend takes it from half way', () {
    final data = Skeleton2DData.of(_goblin);
    final pose = Pose2D(data);
    expect(pose.drawOrder, [0, 1, 2, 3]);
    pose.sample(data.clips['swing']!, 0.25);
    expect(pose.drawOrder, [0, 1, 2, 3], reason: 'before its key');
    pose.sample(data.clips['swing']!, 0.75);
    expect(pose.drawOrder, [2, 0, 1, 3], reason: 'the hand first: behind');
    final other = Pose2D(data)..setFrom(pose);
    pose.setSetup();
    expect(pose.drawOrder, [0, 1, 2, 3]);
    pose.blendTo(other, 0.4);
    expect(pose.drawOrder, [0, 1, 2, 3]);
    pose.blendTo(other, 0.6);
    expect(pose.drawOrder, [2, 0, 1, 3]);
  });

  test('skins worn together: a later one over an earlier', () {
    final data = Skeleton2DData.of(_goblin);
    expect(data.attachment(1, 'f0', skin: 'red')!.image, 'f1');
    expect(data.attachment(1, 'f0', skin: 'red, blue')!.x, 1);
    expect(data.attachment(1, 'f0', skin: 'blue,red')!.image, 'f1');
    expect(data.attachment(0, 'cape', skin: 'red, blue')!.image, 'f1');
    expect(data.attachment(0, 'f0', skin: 'red, blue')!.image, 'f0');
    expect(data.attachment(1, 'f0', skin: 'nobody')!.image, 'f0');
    expect(data.skinsWorn('red, nobody, blue').map((s) => s.name), [
      'red',
      'blue',
    ]);
  });

  test('a flip-book turns with time', () {
    const flame = Attachment2D(sequence: ['a', 'b', 'c'], fps: 2);
    expect(flame.imageAt(0), 'a');
    expect(flame.imageAt(0.6), 'b');
    expect(flame.imageAt(1.6), 'a');
    expect(const Attachment2D(image: 'x').imageAt(5), 'x');
  });

  group('in a world', () {
    late World world;
    setUp(() {
      final context = EngineContext()..sprites = _Loader();
      context.skeletons2D.readText = (path) async => _goblin.encode();
      world = World(context: context)..initialize();
      world.addSystem(Skeleton2DSystem());
    });
    tearDown(() => world.dispose());

    Future<(Entity, Skeleton2DComponent)> goblin() async {
      final c = Skeleton2DComponent(skeleton: _path, clip: 'swing');
      final e = world.createEntityWithComponents([
        TransformComponent(position: Vector3(100, 50, 0)),
        c,
      ]);
      world.update(1 / 60);
      await pumpEventQueue();
      world.update(1 / 60);
      return (e, c);
    }

    test('a part the game sets stays over the clips', () async {
      final (_, c) = await goblin();
      final instance = c.instance!;
      expect(instance.pose.attachments[2], 'claw', reason: 'the clip');
      expect(instance.setAttachment('hand', 'fist'), isTrue);
      expect(instance.setAttachment('tail', 'x'), isFalse);
      world.update(1 / 60);
      expect(instance.pose.attachments[2], 'fist');
      expect(instance.attachmentOverrides, {2: 'fist'});
      instance.setAttachment('hand', null);
      world.update(1 / 60);
      expect(instance.pose.attachments[2], 'claw');
      expect(instance.elapsed, greaterThan(0));
    });

    test('hitboxes in the world, mirrored with the skeleton', () async {
      final (e, c) = await goblin();
      var box = skeletonBoxes2D(e)['hit']!;
      expect(box, hasLength(4));
      expect(boxContains2D(box, const Offset(130, 50)), isTrue);
      expect(boxContains2D(box, const Offset(126, 50)), isFalse);
      c.flipX = true;
      box = skeletonBoxes2D(e)['hit']!;
      expect(boxContains2D(box, const Offset(70, 50)), isTrue);
      expect(boxContains2D(box, const Offset(130, 50)), isFalse);
      expect(skeletonBoxes2D(world.createEntity()), isEmpty);
    });
  });
}
