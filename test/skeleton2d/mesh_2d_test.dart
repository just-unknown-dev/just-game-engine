// Bendable parts: a mesh's points placed by the bones that hold them (a
// point two bones share goes halfway), a bone it does not know letting go,
// triangles naming no point left out; drawn, the forearm's half of an arm
// swinging down with its bone while the upper half stays.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// [values], each to within a millionth.
Matcher _near(List<double> values) => pairwiseCompare(
  values,
  (double a, double b) => (a - b).abs() < 1e-6,
  'near',
);

VertexWeight2D _w(String bone, double x, double y, double weight) =>
    VertexWeight2D(bone: bone, x: x, y: y, weight: weight);

/// An arm 45 long and 8 thick: the upper bone holds its left end, the
/// forearm its right, the two share the elbow.
final _arm = Attachment2D(
  kind: Attachment2DKind.mesh,
  image: 'f0',
  hull: 6,
  weights: [
    [_w('upper', 0, -4, 1)],
    [_w('upper', 30, -4, 0.5), _w('fore', 0, -4, 0.5)],
    [_w('fore', 15, -4, 1)],
    [_w('fore', 15, 4, 1)],
    [_w('upper', 30, 4, 0.5), _w('fore', 0, 4, 0.5)],
    [_w('upper', 0, 4, 1)],
  ],
  uvs: const [0, 0, 30 / 45, 0, 1, 0, 1, 1, 30 / 45, 1, 0, 1],
  triangles: const [0, 1, 4, 0, 4, 5, 1, 2, 3, 1, 3, 4],
);

Skeleton2DFile _file() => Skeleton2DFile(
  bones: const [
    Bone2D(name: 'root'),
    Bone2D(name: 'upper', parent: 'root', length: 30),
    Bone2D(name: 'fore', parent: 'upper', x: 30, length: 15),
  ],
  slots: const [Slot2D(name: 'arm', bone: 'upper', attachment: 'arm')],
  skins: [
    Skin2D(
      name: 'default',
      attachments: {
        'arm': {'arm': _arm},
      },
    ),
  ],
);

Future<SpriteAtlas> _atlas() => SpriteAtlas.fromJson({
  'frames': {
    'f0': {
      'frame': {'x': 0, 'y': 0, 'w': 4, 'h': 4},
      'sourceSize': {'w': 4, 'h': 4},
      'spriteSourceSize': {'x': 0, 'y': 0, 'w': 4, 'h': 4},
    },
  },
  'meta': {
    'image': 'arm.png',
    'size': {'w': 4, 'h': 4},
  },
}, loadImage: (_) async => _image());

ui.Image _image() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawPaint(Paint()..color = const Color(0xFFFF0000));
  return recorder.endRecording().toImageSync(4, 4);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('points where their bones put them', () {
    final data = Skeleton2DData.of(_file());
    final mesh = data.meshOf(_arm);
    expect(identical(mesh, data.meshOf(_arm)), isTrue, reason: 'once');
    expect(mesh.isWeighted, isTrue);
    final pose = Pose2D(data);
    final world = Float64List(data.boneCount * 6);
    final out = Float64List(mesh.pointCount * 2);
    worldOf2D(pose, world);
    mesh.skin(world, 1, out);
    expect(out.sublist(0, 6), _near([0, -4, 30, -4, 45, -4]));
    // The forearm turned a quarter clockwise (+Y down): its end swings
    // down; the elbow goes half way.
    pose.bones[2 * Bone2DChannel.count + Bone2DChannel.rotation] = 90;
    worldOf2D(pose, world);
    mesh.skin(world, 1, out);
    expect(out[4], closeTo(34, 1e-9));
    expect(out[5], closeTo(15, 1e-9));
    expect(out[2], closeTo(32, 1e-9));
    expect(out[3], closeTo(-2, 1e-9));

    // A bone it does not know lets go; a point no bone holds stays where
    // bone 0 puts it; a triangle naming no point is left out.
    final odd = Mesh2DData.of(
      _arm.copyWith(
        weights: [
          [_w('upper', 1, 2, 0.5), _w('tail', 9, 9, 0.5)],
          [_w('tail', 5, 6, 1)],
          [_w('upper', 0, 0, 1)],
        ],
        uvs: const [0, 0, 0, 0, 0, 0],
        triangles: const [0, 1, 2, 0, 1, 7],
      ),
      data.boneIndex,
    );
    expect(odd.triangles, [0, 1, 2]);
    final p = Float64List(6);
    worldOf2D(Pose2D(data), world);
    odd.skin(world, 1, p);
    expect(p.sublist(0, 4), _near([1, 2, 5, 6]));

    // Points in the slot's bone, no weights.
    final stiff = Mesh2DData.of(
      const Attachment2D(
        kind: Attachment2DKind.mesh,
        vertices: [0, 0, 10, 0, 0, 10],
        uvs: [0, 0, 1, 0, 0, 1],
        triangles: [0, 1, 2],
      ),
      data.boneIndex,
    );
    expect(stiff.isWeighted, isFalse);
    stiff.skin(world, 2, p);
    expect(p, _near([30, 0, 40, 0, 30, 10]));
  });

  test('drawn bent: the forearm half swings down with its bone', () async {
    final world = World()..initialize();
    addTearDown(world.dispose);
    final component = Skeleton2DComponent();
    final entity = world.createEntityWithComponents([
      TransformComponent(position: Vector3(50, 50, 0)),
      component,
    ]);
    final instance = Skeleton2DInstance(
      'arm',
      Skeleton2DData.of(_file()),
      await _atlas(),
    );
    component.instance = instance;
    final item = Skeleton2DRenderItem(component);

    Future<ByteData> draw() async {
      instance.endStep();
      instance.previousWorld.setAll(0, instance.world);
      final recorder = ui.PictureRecorder();
      item.render(
        Canvas(recorder),
        RenderContext(world: world, size: const Size(100, 100)),
        entity,
      );
      final image = recorder.endRecording().toImageSync(100, 100);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    }

    bool covered(ByteData pixels, int x, int y) =>
        pixels.getUint8((y * 100 + x) * 4 + 3) > 128;

    var pixels = await draw();
    expect(covered(pixels, 50 + 10, 50), isTrue, reason: 'the upper arm');
    expect(covered(pixels, 50 + 40, 50), isTrue, reason: 'the forearm');
    expect(covered(pixels, 50 + 30, 50 + 10), isFalse);

    instance.pose.bones[2 * Bone2DChannel.count + Bone2DChannel.rotation] = 90;
    pixels = await draw();
    expect(covered(pixels, 50 + 10, 50), isTrue, reason: 'the upper arm stays');
    expect(covered(pixels, 50 + 40, 50), isFalse, reason: 'the forearm left');
    expect(covered(pixels, 50 + 30, 50 + 10), isTrue, reason: 'hangs down');
  });
}
