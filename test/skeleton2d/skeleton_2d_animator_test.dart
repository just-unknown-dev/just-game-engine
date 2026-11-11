// An animator on a 2-D skeleton: its states' clips played, crossfading on
// a transition; a layer through a mask moving only its bones; a clip's
// event told as it passes; facing its velocity turning the skeleton round.
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _path = 'assets/skeletons/arm.skeleton2d.json';

const _arm = Skeleton2DFile(
  bones: [
    Bone2D(name: 'root'),
    Bone2D(name: 'upper', parent: 'root', length: 30),
    Bone2D(name: 'hand', parent: 'upper', x: 30),
  ],
  clips: {
    'rest': Clip2D(name: 'rest', duration: 1),
    'raise': Clip2D(
      name: 'raise',
      duration: 1,
      loop: false,
      bones: {
        'upper': {
          'rotate': [Key2D(0, -90), Key2D(1, -90)],
        },
      },
      events: [(0.5, 'peak')],
    ),
    'wave': Clip2D(
      name: 'wave',
      duration: 1,
      bones: {
        'upper': {
          'rotate': [Key2D(0, 45), Key2D(1, 45)],
        },
        'hand': {
          'rotate': [Key2D(0, 30), Key2D(1, 30)],
        },
      },
    ),
  },
);

const _graph = AnimatorGraph(
  entry: 'rest',
  parameters: [AnimatorParameter(name: 'up', type: AnimatorParameterType.bool)],
  states: [
    AnimatorState(name: 'rest'),
    AnimatorState(name: 'raise'),
  ],
  transitions: [
    AnimatorTransition(
      from: 'rest',
      to: 'raise',
      duration: 0.5,
      conditions: [AnimatorCondition(parameter: 'up', value: true)],
    ),
  ],
  layers: [
    AnimatorLayer(
      name: 'Hand',
      mask: AnimatorMask(bones: ['hand']),
      machine: AnimatorMachine(
        entry: 'wave',
        states: [AnimatorState(name: 'wave')],
      ),
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late World world;
  late Skeleton2DComponent skeleton;
  late AnimatorComponent animator;
  late Entity entity;

  setUp(() async {
    final context = EngineContext()..install(BuiltInComponents.extension);
    context.skeletons2D.readText = (_) async => _arm.encode();
    world = World(context: context)..initialize();
    world
      ..addSystem(AnimatorSystem(loader: (_) async => _graph))
      ..addSystem(Skeleton2DSystem());
    skeleton = Skeleton2DComponent(skeleton: _path);
    animator = AnimatorComponent(
      graphPath: 'arm.animator.json',
      faceVelocity: true,
    );
    entity = world.createEntityWithComponents([
      TransformComponent(),
      skeleton,
      animator,
    ], name: 'Arm');
    for (var i = 0; i < 10 && skeleton.instance?.player == null; i++) {
      world.update(1 / 60);
      await pumpEventQueue();
    }
  });
  tearDown(() => world.dispose());

  double rotation(String bone) {
    final instance = skeleton.instance!;
    final b = instance.data.boneIndex(bone);
    return instance.pose.bones[b * Bone2DChannel.count +
        Bone2DChannel.rotation];
  }

  void steps(int n) {
    for (var i = 0; i < n; i++) {
      world.update(1 / 60);
    }
  }

  test(
    "a state's clip, crossfading into the next; a layer through its mask",
    () {
      steps(2);
      expect(skeleton.instance!.animated, isTrue);
      expect(rotation('upper'), closeTo(0, 1e-9), reason: 'resting');
      expect(rotation('hand'), closeTo(30, 1e-9), reason: 'the hand waves');
      animator.parameters['up'] = true;
      steps(16);
      final midway = rotation('upper');
      expect(midway, lessThan(-20), reason: 'on the way up');
      expect(midway, greaterThan(-80));
      steps(30);
      expect(rotation('upper'), closeTo(-90, 1e-6), reason: 'raised');
      expect(
        rotation('hand'),
        closeTo(30, 1e-9),
        reason: 'the layer still waves',
      );
    },
  );

  test("a clip's event is told as it passes; velocity turns it round", () {
    final heard = <String>[];
    world.events.on<Skeleton2DEvent>((e) {
      if (identical(e.entity, entity)) heard.add(e.name);
    });
    animator.parameters['up'] = true;
    steps(60);
    expect(heard, ['peak']);
    expect(skeleton.facesLeft, isFalse);
    entity.addComponent(VelocityComponent()..velocity.setValues(-50, 0, 0));
    steps(1);
    expect(skeleton.facesLeft, isTrue);
  });
}
