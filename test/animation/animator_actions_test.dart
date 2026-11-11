// Actions on slot layers — Unreal's montages: the runtime offline (fading
// in, sections and what comes next, a loop held until stopped, fading out
// before the end, one cut short by another) and an animator in a world
// (an action file read first, the end told on a stream).
import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

// Steps of an eighth of a second add up exactly.
const _dt = 0.125;

const _clips = AnimatorClipLengths(
  {'idle': 1, 'slash': 1, 'wave': 1},
  notLooping: {'slash', 'wave'},
);

const _graph = AnimatorGraph(
  entry: 'idle',
  states: [AnimatorState(name: 'idle')],
  layers: [AnimatorLayer(name: 'Action', slot: true)],
);

const _combo = AnimatorAction(
  clip: 'slash',
  name: 'combo',
  fadeIn: 0.1,
  fadeOut: 0,
  sections: [
    AnimatorActionSection(name: 'one', to: 0.5),
    AnimatorActionSection(name: 'two', from: 0.5, to: 0.75),
    AnimatorActionSection(name: 'charge', from: 0.75, loop: true),
  ],
  events: [AnimatorEvent(name: 'swing', at: 0.25)],
  windows: [AnimatorWindow(name: 'hit', from: 0.25, to: 0.5)],
);

AnimatorRuntime _run() => AnimatorRuntime(_graph, random: Random(1));

extension on AnimatorRuntime {
  AnimatorLayerOutput go() => step({}, _dt, clips: _clips).layers[1];
}

/// idle · run · jump · hurt: two 0.1 s frames each.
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

void main() {
  test('an action with a mask of its own plays through it, through its fade '
      'out', () {
    const arm = AnimatorMask(asset: 'assets/masks/left_arm.bonemask.json');
    final r = AnimatorRuntime(
      const AnimatorGraph(
        entry: 'idle',
        states: [AnimatorState(name: 'idle')],
        layers: [
          AnimatorLayer(
            name: 'Action',
            slot: true,
            mask: AnimatorMask(bones: ['Spine']),
          ),
        ],
      ),
      random: Random(1),
    );
    expect(r.go().mask.bones, ['Spine'], reason: "the slot's own");
    r.playAction(const AnimatorAction(clip: 'wave', fadeOut: 0.25, mask: arm));
    expect(r.go().mask, arm);
    for (var i = 0; i < 6; i++) {
      r.go(); // into the fade out
    }
    expect(r.go().mask, arm, reason: 'kept while it fades');
    r.playAction(const AnimatorAction(clip: 'slash'));
    expect(r.go().mask.bones, ['Spine'], reason: "one without: the slot's");
  });

  test('nothing plays on a slot until asked; one asked for fades in, plays '
      'and fades out before its end', () {
    final r = _run();
    var slot = r.go();
    expect(slot.isEmpty, isTrue);
    expect(slot.action, isNull);
    expect(
      r.playAction(const AnimatorAction(clip: 'wave', fadeOut: 0.25)),
      isTrue,
    );
    expect(r.actionOn()!.clip, 'wave');
    slot = r.go();
    expect((slot.path, slot.entered, slot.fadeSeconds), ('wave', true, 0.1));
    expect(slot.action, 'wave');
    expect(slot.isEmpty, isFalse);
    expect(r.output.base.path, 'idle', reason: 'the states go on below');
    for (var i = 0; i < 5; i++) {
      slot = r.go(); // to 0.625
    }
    expect(slot.action, 'wave');
    slot = r.go(); // 0.75: a quarter second left, the fade
    expect(slot.entered && slot.isEmpty, isTrue);
    expect(slot.fadeSeconds, closeTo(0.25, 1e-9));
    expect(slot.action, isNull);
    final end = r.output.actionEnds.single;
    expect((end.layer, end.action, end.interrupted), (1, 'wave', false));
    r.go();
    expect(r.output.actionEnds, isEmpty);
  });

  test('sections play in turn; a loop holds until stopped', () {
    final r = _run()..playAction(_combo);
    var slot = r.go();
    expect(slot.path, 'combo/one');
    expect(slot.section, 'one');
    r.go(); // 0.125
    r.go(); // 0.25: the swing, the window opens
    expect(r.output.events.single.name, 'swing');
    expect(r.output.isWindowOpen('hit'), isTrue);
    r.go(); // 0.375
    slot = r.go(); // 0.5: the end of one, nothing next — the action ends
    expect(slot.isEmpty, isTrue);
    expect(r.output.actionEnds.single.interrupted, isFalse);

    // Said in time, one goes on to the charge, which loops.
    r.playAction(_combo);
    r.go();
    expect(r.setNextSection('charge'), isTrue);
    for (var i = 0; i < 4; i++) {
      slot = r.go();
    }
    expect(slot.path, 'combo/charge');
    expect((slot.entered, slot.startAt), (true, 0.75));
    for (var i = 0; i < 2; i++) {
      slot = r.go();
    }
    expect(slot.path, 'combo/charge', reason: 'round again');
    expect(slot.entered, isTrue);
    expect(r.stopAction(fadeOut: 0.2), isTrue);
    slot = r.go();
    expect(slot.isEmpty && slot.entered, isTrue);
    expect(slot.fadeSeconds, 0.2);
    expect(r.output.actionEnds.single.interrupted, isTrue);
    expect(r.stopAction(), isFalse, reason: 'nothing plays now');
  });

  test('a jump to a section is at once; another action cuts one short', () {
    final r = _run()..playAction(_combo);
    r.go();
    expect(r.jumpToSection('two'), isTrue);
    var slot = r.go();
    expect((slot.path, slot.startAt), ('combo/two', 0.5));
    expect(r.jumpToSection('nope'), isFalse);

    r.playAction(const AnimatorAction(clip: 'wave'), speed: 2);
    slot = r.go();
    expect(slot.path, 'wave');
    expect(slot.interrupted, isTrue);
    expect(slot.speed, 2);
    final end = r.output.actionEnds.single;
    expect((end.action, end.interrupted), ('combo', true));
  });

  test('with no slot layer there is nowhere to play; an unknown length '
      'holds', () {
    final plain = AnimatorRuntime(
      const AnimatorGraph(
        entry: 'idle',
        states: [AnimatorState(name: 'idle')],
      ),
    );
    expect(plain.playAction(const AnimatorAction(clip: 'wave')), isFalse);
    final r = _run()..playAction(const AnimatorAction(clip: 'unknown'));
    r.go();
    for (var i = 0; i < 20; i++) {
      r.go();
    }
    expect(r.output.layers[1].action, 'unknown', reason: 'held, not ended');
    expect(r.output.layers[1].progress, 0);
  });

  group('in a world', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late World world;

    setUp(() {
      world = World();
      registerSpriteSystems(
        world,
        loader: _Loader(),
        graphLoader: (_) async => _graph,
      );
      world.context.animatorActions = (path) async =>
          const AnimatorAction(clip: 'hurt', name: 'ouch', fadeOut: 0);
    });
    tearDown(() => world.dispose());

    test('an action file is read before it plays; its end is told', () async {
      final animator = AnimatorComponent(graphPath: 'hero.animator.json');
      final sprite = SpriteAnimationComponent(atlasPath: 'hero.json');
      final entity = world.createEntityWithComponents([
        TransformComponent(),
        sprite,
        animator,
      ]);
      world.update(0);
      await pumpEventQueue();
      await pumpEventQueue();
      world.update(0);
      final ended = <AnimatorActionEnded>[];
      world.systems.whereType<AnimatorSystem>().single.actionEnded.listen(
        ended.add,
      );

      animator
        ..playAction('assets/ouch.animaction.json')
        ..setNextSection('nothing');
      world.update(1 / 60);
      expect(animator.isPlayingAction(), isFalse, reason: 'being read');
      expect(animator.actionRequests, hasLength(2), reason: 'both wait');
      await pumpEventQueue();
      world.update(1 / 60);
      expect(animator.actionRequests, isEmpty);
      expect(animator.isPlayingAction(slot: 'Action', action: 'ouch'), isTrue);
      expect(sprite.playingClip, 'hurt');
      for (var i = 0; i < 20; i++) {
        world.update(1 / 60);
      }
      expect(animator.isPlayingAction(), isFalse);
      expect(ended.single.entity, entity);
      expect(ended.single.action, 'ouch');
      expect(sprite.playingClip, 'idle', reason: 'the base shows again');

      // A clip by name plays as an action of its own.
      animator.playAction('run');
      world.update(1 / 60);
      expect(animator.isPlayingAction(action: 'run'), isTrue);
      expect(sprite.playingClip, 'run');
    });
  });
}
