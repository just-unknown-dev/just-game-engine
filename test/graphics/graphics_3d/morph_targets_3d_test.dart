// Face shapes on a model: a clip playing its morph weights through the
// player; a component setting targets by name — its own weights, an
// expression from the rig file beside the model (read with no animator),
// weights from animator parameters, and game code's over all — drawn
// between steps; and leaving with its component.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, gltfToEngine, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _path = 'assets/models/face.glb';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;
  late GpuModel model;

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(
        bundle: TestBundle({
          _path: morphFaceGlb(),
          '$_path.rig.json': Uint8List.fromList(
            utf8.encode(
              const RigFile(
                expressions: [
                  RigExpression(
                    name: 'blink',
                    weights: {'blinkL': 1, 'blinkR': 1},
                  ),
                ],
              ).encode(),
            ),
          ),
        }),
      ),
    );
    await engine.initialize();
    await service.models.load(_path);
    model = service.models.get(_path)!;
  });
  tearDown(() => engine.dispose());

  PoseModifiers3DSystem system() =>
      engine.world.systems.whereType<PoseModifiers3DSystem>().single;

  /// [player]'s morph weights as drawn at [alpha].
  List<double> weights(AnimationPlayerComponent player, {double alpha = 1}) {
    final pose = Pose.rest(model.data);
    samplePlayer(
      player,
      model,
      pose,
      PlayerScratch(model.data.nodes.length),
      alpha: alpha,
      modelRoot: Matrix4.identity()..multiply(gltfToEngine),
    );
    return [for (final w in pose.weights) w];
  }

  test('a clip plays the weights', () {
    final player = AnimationPlayerComponent(clip: 'talk');
    Animation3DSystem.advancePlayer(player, model, 0.5);
    final w = weights(player);
    expect(w[0], closeTo(0.5, 1e-5));
    expect(w[1], closeTo(0.5, 1e-5));
    expect(w[2], 0);
  });

  test('targets set by name: weights, the rig\'s expression, parameters, '
      'game code over all; drawn between steps', () async {
    final player = AnimationPlayerComponent(playing: false);
    final face = MorphTargets3DComponent(
      weights: {'smile': 1},
      expression: 'blink',
      expressionWeight: 0.5,
      params: {'open': 'mouth'},
    );
    final entity = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _path),
      player,
      face,
    ], name: 'Face');
    system().update(1 / 60);
    // The rig is read beside the model, with no animator.
    await pumpEventQueue();
    system().update(1 / 60);
    expect(weights(player), [1, 0.25, 0.5, 0.5]);

    entity.addComponent(AnimatorComponent()..parameters['mouth'] = 0.8);
    system().update(1 / 60);
    face.weightsNow['smile'] = 0.2;
    system().update(1 / 60);
    final w = weights(player);
    expect(w[0], closeTo(0.2, 1e-6), reason: "game code's");
    expect(w[1], closeTo(0.8, 1e-6), reason: 'from the parameter');
    // Halfway between the last step (1) and this one (0.2).
    expect(weights(player, alpha: 0.5)[0], closeTo(0.6, 1e-6));

    entity.removeComponent<MorphTargets3DComponent>();
    system().update(1 / 60);
    expect(player.modifiers, isNull);
    expect(weights(player), [0, 0.25, 0, 0], reason: 'as the clips have it');
  });
}
