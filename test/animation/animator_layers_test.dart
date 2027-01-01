// The animator in a world, format 3: a sprite showing the layer that plays,
// override sets, the events stream and named signals, the component's
// questions, and the runtime stepped offline deciding as the world does.
import 'dart:ui' as ui;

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

/// What the runtime is told offline about the same atlas.
const _atlasClips = AnimatorClipLengths(
  {'idle': 0.2, 'run': 0.2, 'jump': 0.2, 'hurt': 0.2},
  notLooping: {'jump', 'hurt'},
);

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

AnimatorCondition _is(String p, [bool value = true]) =>
    AnimatorCondition(parameter: p, value: value);

/// A body on the base layer, and an upper layer that strikes.
final _layered = AnimatorGraph(
  parameters: [
    const AnimatorParameter(name: 'speed', binding: 'speedX'),
    const AnimatorParameter(
      name: 'attack',
      type: AnimatorParameterType.trigger,
    ),
  ],
  entry: 'idle',
  states: const [
    AnimatorState(name: 'idle'),
    AnimatorState(name: 'run', tags: ['moving']),
  ],
  transitions: const [
    AnimatorTransition(
      from: 'idle',
      to: 'run',
      conditions: [
        AnimatorCondition(
          parameter: 'speed',
          op: AnimatorOp.greater,
          value: 10,
        ),
      ],
    ),
    AnimatorTransition(
      from: 'run',
      to: 'idle',
      conditions: [
        AnimatorCondition(
          parameter: 'speed',
          op: AnimatorOp.lessOrEqual,
          value: 10,
        ),
      ],
    ),
  ],
  layers: [
    AnimatorLayer(
      name: 'Upper',
      machine: AnimatorMachine(
        entry: 'none',
        states: const [
          AnimatorState(name: 'none', empty: true),
          AnimatorState(
            name: 'strike',
            clip: 'hurt',
            windows: [AnimatorWindow(name: 'hit', from: 0, to: 0.5)],
          ),
        ],
        transitions: [
          AnimatorTransition(
            from: 'none',
            to: 'strike',
            conditions: [_is('attack')],
          ),
          const AnimatorTransition(
            from: 'strike',
            to: 'none',
            hasExitTime: true,
          ),
        ],
      ),
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late World world;
  late AnimatorSystem animators;
  late Map<String, AnimatorGraph> graphs;

  setUp(() {
    graphs = {'hero.animator.json': _layered};
    world = World();
    registerSpriteSystems(
      world,
      loader: _Loader(),
      graphLoader: (path) async => graphs[path]!,
    );
    animators = world.systems.whereType<AnimatorSystem>().single;
  });
  tearDown(() => world.dispose());

  Future<void> settle() async {
    world.update(0);
    await pumpEventQueue();
    await pumpEventQueue();
    world.update(0);
  }

  ({Entity entity, AnimatorComponent animator, SpriteAnimationComponent sprite})
  hero([String graph = 'hero.animator.json']) {
    final animator = AnimatorComponent(graphPath: graph);
    final sprite = SpriteAnimationComponent(atlasPath: 'hero.json');
    final entity = world.createEntityWithComponents([
      TransformComponent(),
      VelocityComponent(),
      sprite,
      animator,
    ]);
    return (entity: entity, animator: animator, sprite: sprite);
  }

  group('a sprite shows one layer', () {
    test('an upper layer\'s clip while it plays, the base\'s while it is '
        'empty', () async {
      final h = hero();
      await settle();
      expect(h.sprite.playingClip, 'idle');
      expect(h.animator.stateOf(1), 'none');

      h.animator.setTrigger('attack');
      world.update(_dt);
      expect(h.animator.stateOf(1), 'strike');
      expect(h.sprite.playingClip, 'hurt');
      expect(h.animator.isWindowOpen('hit'), isTrue);
      expect(h.animator.currentState, 'idle', reason: 'the base goes on');

      // The strike's 0.2 s, then back to empty: the base shows again.
      for (var i = 0; i < 13; i++) {
        world.update(_dt);
      }
      expect(h.animator.stateOf(1), 'none');
      expect(h.sprite.playingClip, 'idle');
      expect(h.animator.isWindowOpen('hit'), isFalse);
      // Picked up where the base's own clock is, not from its first frame.
      final base = h.animator.output!.base;
      final pass = base.progress - base.progress.floorToDouble();
      expect(h.sprite.elapsed, closeTo(pass * 0.2, 0.02));
    });

    test('a layer stays shown down to 0.4 and goes below it', () async {
      final h = hero();
      await settle();
      h.animator.setTrigger('attack');
      world.update(_dt);
      expect(h.sprite.playingClip, 'hurt');
      h.animator.setLayerWeight('Upper', 0.45);
      world.update(_dt);
      expect(h.sprite.playingClip, 'hurt', reason: 'shown: stays above 0.4');
      h.animator.setLayerWeight('Upper', 0.35);
      world.update(_dt);
      expect(h.sprite.playingClip, 'idle');
      h.animator.setLayerWeight('Upper', 0.45);
      world.update(_dt);
      expect(h.sprite.playingClip, 'idle', reason: 'hidden: needs 0.5');
    });
  });

  group('override sets', () {
    test('run the graph with the set\'s clips; reloading the graph starts '
        'them over', () async {
      world.context.animatorOverrideSets = (_) async =>
          const AnimatorOverrideSet(
            graphPath: 'hero.animator.json',
            clips: {'idle': 'jump'},
          );
      final goblin = hero('goblin.animoverride.json');
      await settle();
      expect(goblin.animator.currentState, 'idle');
      expect(goblin.sprite.playingClip, 'jump');
      expect(animators.graphOf(goblin.entity)!.states.first.clipName, 'jump');

      animators.reload('hero.animator.json');
      expect(animators.runtimeOf(goblin.entity), isNull);
      expect(goblin.animator.currentState, isEmpty);
      await settle();
      expect(goblin.animator.currentState, 'idle');
    });
  });

  test('state changes name their layer; events go out on the stream, and '
      'on the named signals when asked', () async {
    graphs['hero.animator.json'] = const AnimatorGraph(
      states: [
        AnimatorState(
          name: 'idle',
          events: [
            AnimatorEvent(name: 'quiet', at: 0.25),
            AnimatorEvent(name: 'step', at: 0.5, signal: true),
          ],
        ),
      ],
    );
    final changes = <String>[];
    final events = <String>[];
    final signals = <String>[];
    final subs = [
      animators.stateChanges.listen(
        (c) => changes.add('${c.layer}:${c.from}→${c.to}'),
      ),
      animators.events.listen((e) => events.add('${e.path}:${e.name}')),
      world.context.signals.stream.listen(signals.add),
    ];
    addTearDown(() {
      for (final s in subs) {
        s.cancel();
      }
    });
    hero();
    await settle();
    for (var i = 0; i < 7; i++) {
      world.update(_dt);
    }
    await pumpEventQueue();
    expect(changes, ['0:→idle']);
    expect(events, ['idle:quiet', 'idle:step']);
    expect(signals, ['step']);
  });

  test('the component answers what state, tag and window it is in', () async {
    graphs['hero.animator.json'] = AnimatorGraph(
      parameters: [
        const AnimatorParameter(name: 'go', type: AnimatorParameterType.bool),
      ],
      entry: 'Locomotion',
      machines: [
        AnimatorMachine(
          name: 'Locomotion',
          states: const [
            AnimatorState(name: 'idle'),
            AnimatorState(name: 'run', tags: ['moving']),
          ],
          transitions: [
            AnimatorTransition(
              from: 'idle',
              to: 'run',
              conditions: [_is('go')],
            ),
          ],
        ),
      ],
    );
    final h = hero();
    await settle();
    expect(h.animator.currentState, 'Locomotion/idle');
    expect(h.animator.isInState('Locomotion'), isTrue);
    expect(h.animator.isInState('Locomotion/idle'), isTrue);
    expect(h.animator.isInState('Loco'), isFalse);
    expect(h.animator.hasTag('moving'), isFalse);
    h.animator.setBool('go', true);
    world.update(_dt);
    expect(h.animator.currentState, 'Locomotion/run');
    expect(h.animator.hasTag('moving'), isTrue);
    expect(h.sprite.playingClip, 'run');

    // Game code setting the state jumps there at the next update.
    h.animator.currentState = 'Locomotion/idle';
    world.update(_dt);
    expect(h.animator.currentState, 'Locomotion/idle');
    expect(h.sprite.playingClip, 'idle');
  });

  test('stepped offline at the game\'s step, the runtime decides as the '
      'world does', () async {
    final h = hero();
    await settle();
    final offline = AnimatorRuntime(_layered);
    final params = <String, Object>{};
    void fill(double vx) {
      for (final p in _layered.parameters) {
        params.putIfAbsent(p.name, () => p.initialValue);
      }
      params['speed'] = vx.abs();
    }

    fill(0);
    offline.step(params, 0, clips: _atlasClips);
    final inWorld = <String>[], alone = <String>[];
    for (var i = 0; i < 90; i++) {
      final vx = (i ~/ 15).isOdd ? 50.0 : 0.0;
      final attack = i % 20 == 3;
      h.entity.getComponent<VelocityComponent>()!.velocity.x = vx;
      if (attack) h.animator.setTrigger('attack');
      world.update(_dt);
      inWorld.add('${h.animator.stateOf(0)}|${h.animator.stateOf(1)}');

      fill(vx);
      if (attack) params['attack'] = true;
      final o = offline.step(params, _dt, clips: _atlasClips);
      alone.add('${o.layers[0].path}|${o.layers[1].path}');
    }
    expect(alone, inWorld);
    expect(inWorld.toSet(), containsAll(['run|strike', 'idle|none']));
  });
}
