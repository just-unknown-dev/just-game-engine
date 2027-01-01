// A 3-D model's animator layers: an upper layer through a mask of bones,
// by its weight; an additive one; a crossfade cut short fading out from the
// mix that showed (no jump); an offset; and the animator playing a layer
// over the base on the skeleton.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, Pose, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _barPath = 'assets/models/bar.glb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({_barPath: skinnedBarGlb()})),
    );
    await engine.initialize();
    await service.models.load(_barPath);
  });
  tearDown(() => engine.dispose());

  Animation3DSystem system() =>
      engine.world.systems.whereType<Animation3DSystem>().single;
  GpuModel model() => service.models.get(_barPath)!;
  int node(String name) => model().data.nodes.indexWhere((n) => n.name == name);

  Pose sample(AnimationPlayerComponent player) {
    final m = model();
    final pose = Pose.rest(m.data);
    samplePlayer(player, m, pose, PlayerScratch(m.data.nodes.length));
    return pose;
  }

  /// The tip's turn about z, in degrees (`bend` turns it to 90).
  double tipTurn(Pose pose) {
    final o = node('tip') * 4;
    return 2 *
        math.atan2(pose.rotations[o + 2], pose.rotations[o + 3]) *
        180 /
        math.pi;
  }

  double rootY(Pose pose) => pose.translations[node('root') * 3 + 1];
  double rootScale(Pose pose) => pose.scales[node('root') * 3];

  Entity bar(
    AnimationPlayerComponent player, [
    List<Component> more = const [],
  ]) => engine.world.createEntityWithComponents([
    TransformComponent(),
    ModelComponent(model: _barPath),
    player,
    ...more,
  ], name: 'Bar');

  AnimationLayerPlayback layer(String clip, {List<String> bones = const []}) {
    final l = AnimationLayerPlayback('Upper')
      ..weight = 1
      ..presence = 1
      ..presenceTarget = 1
      ..bones = bones;
    l.player.play(clip, fade: 0);
    return l;
  }

  test('a crossfade cut short fades out from the mix that showed: no '
      'jump', () {
    final player = AnimationPlayerComponent(clip: 'bend');
    bar(player);
    system().update(0.25);
    player.play('grow', fade: 1);
    system().update(0.5);
    final before = sample(player);
    expect(player.fade, closeTo(0.5, 1e-9));

    player.play('hop', fade: 1);
    expect(player.hasFadingUnder, isTrue);
    expect((player.fadingUnder, player.fadingFrom), ('bend', 'grow'));
    final after = sample(player);
    for (var i = 0; i < before.translations.length; i++) {
      expect(after.translations[i], closeTo(before.translations[i], 1e-5));
      expect(after.scales[i], closeTo(before.scales[i], 1e-5));
    }
    for (var i = 0; i < before.rotations.length; i++) {
      expect(after.rotations[i], closeTo(before.rotations[i], 1e-5));
    }
    // Played out, nothing is held.
    system().update(1.5);
    player.play('bend', fade: 0.5);
    expect(player.hasFadingUnder, isFalse);
  });

  group('an upper layer', () {
    test('moves only the bones its mask lets it', () {
      final player = AnimationPlayerComponent(clip: 'hop');
      bar(player);
      player.layers.add(layer('bend', bones: ['tip']));
      system().update(0.75);
      final pose = sample(player);
      expect(rootY(pose), closeTo(0.5, 1e-6), reason: "the base's hop");
      expect(tipTurn(pose), closeTo(67.5, 0.5), reason: "the layer's bend");

      // With no mask the layer's pose is all of it: no hop at the root.
      player.layers.single.bones = const [];
      expect(rootY(sample(player)), closeTo(0, 1e-6));
    });

    test('shows by its weight and its presence', () {
      final player = AnimationPlayerComponent(clip: 'hop');
      bar(player);
      player.layers.add(layer('bend', bones: ['tip'])..weight = 0.5);
      system().update(0.5);
      expect(tipTurn(sample(player)), closeTo(22.5, 0.5), reason: 'half of 45');
      player.layers.single
        ..presenceTarget = 0
        ..presenceSeconds = 0.5;
      system().update(0.25);
      expect(player.layers.single.presence, closeTo(0.5, 1e-9));
      system().update(0.5);
      expect(player.layers.single.shown, 0);
      expect(tipTurn(sample(player)), closeTo(0, 1e-6));
    });

    test('an additive one adds its clip\'s change from its first frame', () {
      final player = AnimationPlayerComponent(clip: 'bend');
      bar(player);
      player.layers.add(layer('grow')..additive = true);
      system().update(0.5);
      final pose = sample(player);
      expect(rootScale(pose), closeTo(1.5, 1e-4), reason: "1 × grow's 1.5");
      expect(tipTurn(pose), closeTo(45, 0.5), reason: 'the bend untouched');
      player.layers.single.weight = 0.5;
      expect(rootScale(sample(player)), closeTo(1.25, 1e-4));
    });
  });

  test('a start offset places a clip partway through', () {
    final player = AnimationPlayerComponent(clip: 'bend');
    bar(player);
    player
      ..play('bend', fade: 0, restart: true)
      ..startAt = 0.5;
    system().update(0.125);
    expect(player.time, closeTo(0.625, 1e-9));
  });

  test('the animator plays an upper layer over the base, and lets it go '
      'when the layer goes empty', () async {
    final graph = AnimatorGraph(
      parameters: const [
        AnimatorParameter(name: 'strike', type: AnimatorParameterType.trigger),
      ],
      states: const [AnimatorState(name: 'hop')],
      layers: [
        AnimatorLayer(
          name: 'Upper',
          mask: const AnimatorMask(bones: ['tip']),
          machine: AnimatorMachine(
            entry: 'none',
            states: const [
              AnimatorState(name: 'none', empty: true),
              AnimatorState(name: 'swing', clip: 'bend', loop: false),
            ],
            transitions: const [
              AnimatorTransition(
                from: 'none',
                to: 'swing',
                duration: 0.25,
                conditions: [AnimatorCondition(parameter: 'strike')],
              ),
              AnimatorTransition(
                from: 'swing',
                to: 'none',
                hasExitTime: true,
                duration: 0.25,
              ),
            ],
          ),
        ),
      ],
    );
    registerAnimatorSystems(engine.world, graphLoader: (_) async => graph);
    final animator = AnimatorComponent(graphPath: 'bar.animator.json');
    final player = AnimationPlayerComponent();
    final entity = bar(player, [animator]);
    engine.world.update(0);
    await pumpEventQueue();
    engine.world.update(1 / 60);
    expect(player.playingClip, 'hop');
    expect(player.layers.single.name, 'Upper');
    expect(player.layers.single.presence, 0);

    animator.setTrigger('strike');
    engine.world.update(1 / 60);
    final upper = player.layers.single;
    expect(upper.player.playingClip, 'bend');
    expect(upper.presenceTarget, 1);
    expect(upper.bones, ['tip']);
    for (var i = 0; i < 20; i++) {
      engine.world.update(1 / 60);
    }
    expect(upper.presence, 1, reason: 'faded in over 0.25 s');
    for (var i = 0; i < 50; i++) {
      engine.world.update(1 / 60);
    }
    expect(animator.stateOf(1), 'none');
    expect(upper.presenceTarget, 0);

    entity.removeComponent<AnimatorComponent>();
    engine.world.update(1 / 60);
    expect(player.layers, isEmpty, reason: 'let go with the animator');
  });

  test('an action on a slot layer plays over the base on the skeleton, '
      'fading in and out', () async {
    const graph = AnimatorGraph(
      states: [AnimatorState(name: 'hop')],
      layers: [
        AnimatorLayer(
          name: 'Action',
          slot: true,
          mask: AnimatorMask(bones: ['tip']),
        ),
      ],
    );
    registerAnimatorSystems(engine.world, graphLoader: (_) async => graph);
    final animator = AnimatorComponent(graphPath: 'bar.animator.json');
    final player = AnimationPlayerComponent();
    bar(player, [animator]);
    engine.world.update(0);
    await pumpEventQueue();
    engine.world.update(1 / 60);
    expect(player.playingClip, 'hop');

    animator.playAction('bend', fadeIn: 0.25, fadeOut: 0.25);
    engine.world.update(1 / 60);
    final slot = player.layers.single;
    expect(slot.name, 'Action');
    expect(slot.player.playingClip, 'bend');
    expect(slot.presenceTarget, 1);
    expect(slot.bones, ['tip']);
    animator.stopAction();
    engine.world.update(1 / 60);
    expect(slot.presenceTarget, 0, reason: 'fading out');
    expect(player.playingClip, 'hop', reason: 'the base went on');
  });
}
