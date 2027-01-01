// Root motion: a walk whose root bone travels 2 m a loop, under an armature
// at half scale (1 m a loop in the model): the travel each update — across
// the loop's wrap, through a crossfade — taken out of the pose drawn, and
// moving the entity (its transform, or a character body's velocity), turned
// by the entity; nothing without the animator's say-so.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, Pose, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart' show TestBundle;

const _path = 'assets/models/walker.glb';

/// A bar like the skinned fixture's, its `root` under an `Armature` at
/// half scale. `walk` moves `root` from z 0 to 2 over 1 s (LINEAR); `idle`
/// moves nothing.
Uint8List _walkerGlb() {
  final w = GlbWriter();
  final mesh = w.addMesh([
    {
      'attributes': {
        'POSITION': w.addFloats(
          [0, 0, 0, 0.1, 0, 0, 0, 1, 0, 0.1, 1, 0],
          'VEC3',
          withBounds: true,
        ),
        'JOINTS_0': w.addInts(
          [0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
          'VEC4',
          5121,
        ),
        'WEIGHTS_0': w.addFloats([
          1,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
          1,
          0,
          0,
          0,
        ], 'VEC4'),
      },
      'indices': w.addInts([0, 1, 2, 1, 3, 2], 'SCALAR', 5123, indices: true),
    },
  ], name: 'Walker');
  final tip = w.addNode({
    'name': 'tip',
    'translation': [0, 1, 0],
  });
  final root = w.addNode({
    'name': 'root',
    'children': [tip],
  });
  final armature = w.addNode({
    'name': 'Armature',
    'scale': [0.5, 0.5, 0.5],
    'children': [root],
  });
  w.addSkin({
    'joints': [root, tip],
    'inverseBindMatrices': w.addFloats([
      1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, //
      1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, -1, 0, 1,
    ], 'MAT4'),
  });
  final body = w.addNode({'name': 'Walker', 'mesh': mesh, 'skin': 0});
  w.setScene([body, armature]);
  final times = w.addFloats([0, 1], 'SCALAR');
  w
    ..addAnimation({
      'name': 'walk',
      'samplers': [
        {
          'input': times,
          'output': w.addFloats([0, 0.1, 0, 0, 0.1, 2], 'VEC3'),
          'interpolation': 'LINEAR',
        },
      ],
      'channels': [
        {
          'sampler': 0,
          'target': {'node': root, 'path': 'translation'},
        },
      ],
    })
    ..addAnimation({
      'name': 'idle',
      'samplers': [
        {
          'input': times,
          'output': w.addFloats([0, 0, 0, 1, 0, 0, 0, 1], 'VEC4'),
          'interpolation': 'LINEAR',
        },
      ],
      'channels': [
        {
          'sampler': 0,
          'target': {'node': tip, 'path': 'rotation'},
        },
      ],
    });
  return w.toGlb();
}

const _graph = AnimatorGraph(
  parameters: [AnimatorParameter(name: 'go', type: AnimatorParameterType.bool)],
  entry: 'idle',
  states: [
    AnimatorState(name: 'idle'),
    AnimatorState(name: 'walk'),
  ],
  transitions: [
    AnimatorTransition(
      from: 'idle',
      to: 'walk',
      conditions: [AnimatorCondition(parameter: 'go', value: true)],
    ),
  ],
  rootMotion: AnimatorRootMotion(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({_path: _walkerGlb()})),
    );
    await engine.initialize();
    await service.models.load(_path);
  });
  tearDown(() => engine.dispose());

  GpuModel model() => service.models.get(_path)!;
  Animation3DSystem system() =>
      engine.world.systems.whereType<Animation3DSystem>().single;

  test('the root is found under its armature; a clip\'s root speed is '
      'measured in the model', () {
    final root = RootBone.of(model().data, '');
    expect(model().data.nodes[root.node].name, 'root');
    expect(RootBone.of(model().data, 'tip').node, isNot(root.node));
    expect(
      rootSpeedOf(model().data, model().clips['walk']!.data),
      closeTo(1, 1e-6),
      reason: '2 m a second, at half scale',
    );
    expect(rootSpeedOf(model().data, model().clips['idle']!.data), 0);
  });

  test('each update says how far the root went, across the wrap, and the '
      'pose drawn stays put', () {
    final player = AnimationPlayerComponent(crossfade: 0)
      ..play('walk', fade: 0)
      ..rootMotionBone = '';
    final m = model();
    Animation3DSystem.advancePlayer(player, m, 0.25);
    expect(player.rootDelta.z, closeTo(0.25, 1e-6), reason: 'half of 0.5 m');
    expect(player.rootDelta.y, 0, reason: 'along the ground only');
    expect(player.rootDeltaSeconds, 0.25);
    Animation3DSystem.advancePlayer(player, m, 0.5); // to 0.75
    // Over the wrap: 0.75 → 1.0 is 0.25 m in the model, 0 → 0.25 another.
    Animation3DSystem.advancePlayer(player, m, 0.5);
    expect(player.time, closeTo(0.25, 1e-9));
    expect(player.rootDelta.z, closeTo(0.5, 1e-6));

    final pose = Pose.rest(m.data);
    samplePlayer(player, m, pose, PlayerScratch(m.data.nodes.length));
    final n = RootBone.of(m.data, '').node;
    expect(pose.translations[n * 3 + 2], 0, reason: 'its travel taken out');
    expect(
      pose.translations[n * 3 + 1],
      closeTo(0.1, 1e-6),
      reason: 'its bob kept',
    );
    player.rootMotionBone = null;
    samplePlayer(player, m, pose, PlayerScratch(m.data.nodes.length));
    expect(pose.translations[n * 3 + 2], closeTo(0.5, 1e-6), reason: 'drawn');
  });

  test('through a crossfade, each clip travels by its share', () {
    final player = AnimationPlayerComponent()..rootMotionBone = '';
    final m = model();
    player.play('walk', fade: 0);
    Animation3DSystem.advancePlayer(player, m, 0.25);
    player.play('idle', fade: 0.5);
    Animation3DSystem.advancePlayer(player, m, 0.25);
    // Half faded: the walk's 0.25 m of travel, by half.
    expect(player.fade, closeTo(0.5, 1e-9));
    expect(player.rootDelta.z, closeTo(0.125, 1e-6));
  });

  test('the animator moves the entity by it — turned as the entity is — '
      'only when told to', () async {
    registerAnimatorSystems(engine.world, graphLoader: (_) async => _graph);
    final animator = AnimatorComponent(graphPath: 'walker.animator.json');
    final transform = TransformComponent(
      euler: Vector3(0, math.pi / 2, 0),
      scale: Vector3(2, 2, 2),
    );
    engine.world.createEntityWithComponents([
      transform,
      ModelComponent(model: _path),
      AnimationPlayerComponent(crossfade: 0),
      animator,
    ]);
    engine.world.update(0);
    await pumpEventQueue();
    animator.setBool('go', true);
    for (var i = 0; i < 30; i++) {
      engine.world.update(1 / 60);
    }
    expect(
      transform.position.length,
      closeTo(0, 1e-9),
      reason: 'not without applyRootMotion',
    );

    animator.applyRootMotion = true;
    for (var i = 0; i < 61; i++) {
      engine.world.update(1 / 60);
    }
    // A second of walking, 1 m in the model, twice that at scale 2; the
    // model's forward (+Z) is the engine's -Z, turned a quarter about Y.
    final moved = transform.position;
    expect(moved.length, closeTo(2, 0.05));
    expect(moved.y, closeTo(0, 1e-9));
    system();
  });

  test('a character body is given the travel as its move velocity — by '
      "the mover 3-D physics registers", () async {
    engine.context.rootMotionMovers.register(
      CharacterRootMotion.id,
      const CharacterRootMotion(),
    );
    registerAnimatorSystems(engine.world, graphLoader: (_) async => _graph);
    final animator = AnimatorComponent(
      graphPath: 'walker.animator.json',
      applyRootMotion: true,
    );
    final body = CharacterBody3DComponent();
    engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _path),
      AnimationPlayerComponent(crossfade: 0),
      body,
      animator,
    ]);
    engine.world.update(0);
    await pumpEventQueue();
    animator.setBool('go', true);
    for (var i = 0; i < 20; i++) {
      engine.world.update(1 / 60);
    }
    expect(body.moveVelocity.z, closeTo(-1, 0.01), reason: '1 m/s, -Z');
    expect(body.moveVelocity.x, closeTo(0, 1e-9));
  });
}
