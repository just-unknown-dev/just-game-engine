// State behaviours in a world: entered, run each frame and left as a
// layer moves between states, with their settings over the defaults; left
// too when the animator stops; one that throws reported while the rest run.
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _dt = 1 / 60;

/// idle · run (0.2 s, loop) · jump · hurt (0.2 s, once): two 0.1 s frames
/// each.
Map<String, dynamic> _atlasJson() => {
  'frames': {
    for (var i = 0; i < 8; i++)
      'f$i': {
        'frame': {'x': i * 4, 'y': 0, 'w': 4, 'h': 4},
        'sourceSize': {'w': 4, 'h': 4},
        'spriteSourceSize': {'x': 0, 'y': 0, 'w': 4, 'h': 4},
        'duration': 100,
      },
  },
  'meta': {
    'app': 'aseprite',
    'image': 'hero.png',
    'size': {'w': 32, 'h': 4},
    'frameTags': [
      {'name': 'idle', 'from': 0, 'to': 1, 'direction': 'forward'},
      {'name': 'run', 'from': 2, 'to': 3, 'direction': 'forward'},
      {'name': 'jump', 'from': 4, 'to': 5, 'direction': 'forward'},
      {'name': 'hurt', 'from': 6, 'to': 7, 'direction': 'forward'},
    ],
    'just': {
      'clips': {
        'jump': {'loop': false},
        'hurt': {'loop': false},
      },
    },
  },
};

class _Loader extends SpriteAssetLoader {
  @override
  Future<ui.Image> loadImage(String path) async => _image();

  @override
  Future<SpriteAtlas> loadAtlas(String path) =>
      SpriteAtlas.fromJson(_atlasJson(), loadImage: (_) async => _image());

  static ui.Image _image() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawPaint(Paint());
    return recorder.endRecording().toImageSync(32, 4);
  }
}

/// Writes down every call it gets.
class _Log extends AnimatorBehaviour {
  final List<String> calls = [];

  @override
  String get label => 'Log';

  @override
  List<AnimatorBehaviourParam> get params => const [
    AnimatorBehaviourParam('tag', FieldTypes.text, defaultValue: 'none'),
    AnimatorBehaviourParam('seconds', FieldTypes.decimal, defaultValue: 0.5),
  ];

  @override
  void onEnter(AnimatorBehaviourCall c) =>
      calls.add('enter ${c.path} ${c.text('tag')} ${c.number('seconds')}');

  @override
  void onUpdate(AnimatorBehaviourCall c) {
    if (calls.isEmpty || !calls.last.startsWith('update ${c.path}')) {
      calls.add('update ${c.path} ${c.deltaTime > 0}');
    }
  }

  @override
  void onExit(AnimatorBehaviourCall c) =>
      calls.add('exit ${c.path} ${c.output == null ? 'stopped' : 'left'}');
}

class _Throws extends AnimatorBehaviour {
  @override
  String get label => 'Throws';

  @override
  void onEnter(AnimatorBehaviourCall c) => throw StateError('broken');
}

final _graph = AnimatorGraph(
  parameters: const [
    AnimatorParameter(name: 'go', type: AnimatorParameterType.bool),
  ],
  entry: 'idle',
  states: const [
    AnimatorState(
      name: 'idle',
      behaviours: [
        AnimatorStateBehaviour(id: 'test.throws'),
        AnimatorStateBehaviour(id: 'test.log', params: {'tag': 'calm'}),
        AnimatorStateBehaviour(id: 'test.unknown'),
      ],
    ),
    AnimatorState(name: 'run'),
    AnimatorState(
      name: 'jump',
      behaviours: [
        AnimatorStateBehaviour(id: 'test.log', params: {'seconds': 2}),
      ],
    ),
  ],
  transitions: const [
    AnimatorTransition(
      from: 'idle',
      to: 'run',
      conditions: [AnimatorCondition(parameter: 'go', value: true)],
    ),
    AnimatorTransition(
      from: 'run',
      to: 'jump',
      conditions: [AnimatorCondition(parameter: 'go', value: false)],
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late World world;
  late _Log log;
  late List<FlutterErrorDetails> errors;
  late FlutterExceptionHandler? before;

  setUp(() {
    world = World();
    registerSpriteSystems(
      world,
      loader: _Loader(),
      graphLoader: (_) async => _graph,
    );
    log = _Log();
    world.context.animatorBehaviours
      ..register('test.log', log)
      ..register('test.throws', _Throws());
    errors = [];
    before = FlutterError.onError;
    FlutterError.onError = errors.add;
  });
  tearDown(() {
    FlutterError.onError = before;
    world.dispose();
  });

  Future<AnimatorComponent> hero() async {
    final animator = AnimatorComponent(graphPath: 'hero.animator.json');
    world.createEntityWithComponents([
      TransformComponent(),
      SpriteAnimationComponent(atlasPath: 'hero.json'),
      animator,
    ]);
    world.update(0);
    await pumpEventQueue();
    await pumpEventQueue();
    return animator;
  }

  test('behaviours are entered, run and left with their settings', () async {
    final animator = await hero();
    world.update(_dt);
    world.update(_dt);
    expect(log.calls, ['enter idle calm 0.5', 'update idle true']);
    expect(errors.single.exceptionAsString(), contains('broken'));
    expect(errors.single.context.toString(), contains('test.throws'));

    animator.setBool('go', true);
    world.update(_dt);
    expect(log.calls.last, 'exit idle left');
    world.update(_dt); // run: no behaviours
    animator.setBool('go', false);
    world.update(_dt);
    expect(log.calls.last, 'enter jump none 2.0');
  });

  test(
    'a state left because the animator stops is left all the same',
    () async {
      final animator = await hero();
      world.update(_dt);
      animator.graphPath = '';
      world.update(_dt);
      expect(log.calls.last, 'exit idle stopped');
      expect(world.context.animatorBehaviours.ids, ['test.log', 'test.throws']);
    },
  );
}
