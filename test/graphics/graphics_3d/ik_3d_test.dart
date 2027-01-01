// IK on 3-D models: a two-bone chain's tip reaching a goal entity (half way
// at half weight, nothing at none, its weight from an animator parameter);
// a look at a target, clamped; feet on uneven ground through a ground probe
// — the higher foot lifted, the hips lowered for the lower one; and the IK
// leaving a model when its components go.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, gltfToEngine, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _chainPath = 'assets/models/chain.glb';
const _figurePath = 'assets/models/mannequin.glb';

/// A floor at engine height [y] (the engine's +Y is down): x > [stepX] is
/// [stepHeight] higher.
final class _Floor implements GroundProbe3D {
  _Floor({this.stepX = double.infinity, this.stepHeight = 0});

  final double stepX, stepHeight;
  static const double y = 0;
  int casts = 0;

  /// Whether there is no floor at all.
  bool gone = false;

  /// Whether every ray starts inside a wall.
  bool walled = false;

  @override
  GroundHit3D? cast(
    Vector3 from,
    Vector3 direction,
    double distance, {
    Entity? ignore,
    int layerMask = 0xFFFF,
  }) {
    casts++;
    if (gone) return null;
    if (walled) return (point: Vector3.copy(from), normal: Vector3(0, -1, 0));
    final ground = from.x > stepX ? y - stepHeight : y;
    final t = (ground - from.y) / direction.y;
    if (t < 0 || t > distance) return null;
    return (point: Vector3(from.x, ground, from.z), normal: Vector3(0, -1, 0));
  }
}

/// Lowers [node] by [by] metres, as a clip blended into another might.
final class _Lower implements PoseModifier3D {
  _Lower(this.node, this.by);

  final int node;
  final double by;

  @override
  bool get isActive => true;

  @override
  void apply(PoseModifier3DContext context) {
    context.pose.translations[node * 3 + 1] -= by;
    context.changed(node);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(
        bundle: TestBundle({
          _chainPath: jointChainGlb(3),
          _figurePath: mannequinGlb(),
        }),
      ),
    );
    await engine.initialize();
    await service.models.load(_chainPath);
    await service.models.load(_figurePath);
  });
  tearDown(() => engine.dispose());

  PoseModifiers3DSystem ik() =>
      engine.world.systems.whereType<PoseModifiers3DSystem>().single;

  /// [player]'s pose, as drawn at the origin: each node's model-space
  /// matrix.
  Float32List posed(
    GpuModel model,
    AnimationPlayerComponent player, {
    PoseModifier3D? first,
  }) {
    final pose = Pose.rest(model.data);
    final modifiers = player.modifiers?.modifiers;
    if (first != null) modifiers!.insert(0, first);
    samplePlayer(
      player,
      model,
      pose,
      PlayerScratch(model.data.nodes.length),
      modelRoot: Matrix4.identity()..multiply(gltfToEngine),
    );
    if (first != null) modifiers!.remove(first);
    final m = Float32List(model.data.nodes.length * 16);
    SkeletonTopology.of(model.data).evaluate(pose, m);
    return m;
  }

  IKVec at(GpuModel model, Float32List m, String node) {
    final n = SkeletonTopology.of(model.data).indexOf(node);
    return (m[n * 16 + 12], m[n * 16 + 13], m[n * 16 + 14]);
  }

  Entity goal(double x, double y, double z) =>
      engine.world.createEntityWithComponents([
        TransformComponent()..position.setValues(x, y, z),
      ], name: 'Goal');

  group('two bones', () {
    late AnimationPlayerComponent player;
    late TwoBoneIK3DComponent limb;

    setUp(() {
      player = AnimationPlayerComponent(playing: false);
      limb = TwoBoneIK3DComponent(
        bone: 'joint 2',
        target: const EntityTarget.name('Goal'),
      );
      engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _chainPath),
        player,
        limb,
      ], name: 'Chain');
    });

    test('the tip reaches the goal', () {
      // Model (0.12, 0.08, 0): the engine's y and z turned round.
      goal(0.12, -0.08, 0);
      ik().update(1 / 60);
      expect(ik().debugOwners, 1);
      expect(player.modifiers?.modifiers, hasLength(1));
      final model = service.models.get(_chainPath)!;
      final tip = at(model, posed(model, player), 'joint 2');
      expect(tip.$1, closeTo(0.12, 1e-3));
      expect(tip.$2, closeTo(0.08, 1e-3));
      expect(tip.$3, closeTo(0, 1e-3));
    });

    test(
      'half way at half weight; not at all at none, or from a parameter',
      () {
        goal(0.12, -0.08, 0);
        final model = service.models.get(_chainPath)!;
        limb.weight = 0;
        ik().update(1 / 60);
        expect(at(model, posed(model, player), 'joint 2').$1, closeTo(0, 1e-6));
        limb.weight = 0.5;
        ik().update(1 / 60);
        final half = at(model, posed(model, player), 'joint 2').$1;
        expect(half, greaterThan(0.01));
        expect(half, lessThan(0.11));
        // From the animator's parameter.
        limb
          ..weight = 0
          ..weightParam = 'reach';
        final chain = engine.world.findEntityByName('Chain')!;
        chain.addComponent(AnimatorComponent()..parameters['reach'] = 1.0);
        ik().update(1 / 60);
        expect(
          at(model, posed(model, player), 'joint 2').$1,
          closeTo(0.12, 1e-3),
        );
      },
    );

    test('a component taken away takes its IK with it', () {
      goal(0.12, -0.08, 0);
      ik().update(1 / 60);
      expect(player.modifiers, isNotNull);
      engine.world
          .findEntityByName('Chain')!
          .removeComponent<TwoBoneIK3DComponent>();
      ik().update(1 / 60);
      expect(player.modifiers, isNull);
      expect(ik().debugOwners, 0);
    });
  });

  test('a child entity of the model is its own goal', () {
    final player = AnimationPlayerComponent(playing: false);
    final chain = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _chainPath),
      player,
    ], name: 'Chain');
    engine.world.createEntityWithComponents([
      TransformComponent()..position.setValues(-0.1, -0.1, 0.05),
      ParentComponent(parentId: chain.id),
      TwoBoneIK3DComponent(bone: 'joint 2'),
    ], name: 'Hand goal');
    ik().update(1 / 60);
    final model = service.models.get(_chainPath)!;
    final tip = at(model, posed(model, player), 'joint 2');
    expect(tip.$1, closeTo(-0.1, 1e-3));
    expect(tip.$2, closeTo(0.1, 1e-3));
    expect(tip.$3, closeTo(-0.05, 1e-3));
  });

  group('the tip turned as its goal', () {
    late AnimationPlayerComponent player;

    setUp(() {
      player = AnimationPlayerComponent(playing: false);
      engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _chainPath),
        player,
        TwoBoneIK3DComponent(
          bone: 'joint 2',
          target: const EntityTarget.name('Goal'),
          rotationWeight: 1,
        ),
      ], name: 'Chain');
    });

    /// The tip's turn in the model's space, and where it is.
    (Float64List, IKVec) tip() {
      final model = service.models.get(_chainPath)!;
      final m = posed(model, player);
      final n = SkeletonTopology.of(model.data).indexOf('joint 2');
      final q = Float64List(4);
      ikRotationOfMatrix(m, n * 16, q, 0);
      return (q, at(model, m, 'joint 2'));
    }

    double degreesBetween(Float64List p, Float64List q) {
      var dot = 0.0;
      for (var k = 0; k < 4; k++) {
        dot += p[k] * q[k];
      }
      return 2 * math.acos(dot.abs().clamp(0.0, 1.0)) * 180 / math.pi;
    }

    test('a goal unturned: the tip as the model is', () {
      // Model (0.12, 0.08, 0): the engine's y and z turned round.
      goal(0.12, -0.08, 0);
      ik().update(1 / 60);
      final (q, _) = tip();
      expect(
        degreesBetween(q, Float64List.fromList([0, 0, 0, 1])),
        lessThan(0.1),
      );
    });

    test('a socket on a node: the tip takes the node\'s frame', () {
      // Another chain, turned and moved, with a socket on its middle joint
      // — in reach of the first chain's tip.
      final turn = Quaternion.axisAngle(Vector3(1, 2, 3)..normalize(), 1.1);
      final prop = engine.world.createEntityWithComponents([
        TransformComponent()
          ..position.setValues(0.03, -0.04, 0.02)
          ..setRotation(turn),
        ModelComponent(model: _chainPath),
      ], name: 'Prop');
      final socket = engine.world.createEntityWithComponents([
        TransformComponent(),
        ParentComponent(parentId: prop.id),
        Socket3DComponent(node: 'joint 1'),
      ], name: 'Goal');
      engine.world.systems.whereType<Animation3DSystem>().single.update(1 / 60);
      final s = socket.getComponent<TransformComponent>()!.position;
      expect(s.length, lessThan(0.18), reason: 'in reach');
      ik().update(1 / 60);
      final (q, place) = tip();
      // The node's frame in the first chain's model space: both chains
      // stand at the origin's axes, so it is the prop's turn in glTF axes
      // (gltfToEngine · turn · gltfToEngine) times the node's own (none).
      final node = Quaternion(1, 0, 0, 0)
        ..multiply(turn)
        ..multiply(Quaternion(1, 0, 0, 0));
      final want = Float64List.fromList([node.x, node.y, node.z, node.w]);
      expect(degreesBetween(q, want), lessThan(0.1));
      expect(place.$1, closeTo(s.x, 1e-3));
      expect(place.$2, closeTo(-s.y, 1e-3));
      expect(place.$3, closeTo(-s.z, 1e-3));
    });
  });

  group('the mannequin', () {
    late AnimationPlayerComponent player;
    late Entity figure;

    setUp(() {
      player = AnimationPlayerComponent(playing: false);
      figure = engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: _figurePath),
        player,
      ], name: 'Figure');
    });

    test('looks at a target, no further than its clamp', () {
      final look = LookAt3DComponent(
        target: const EntityTarget.name('Goal'),
        smoothing: 0,
        clampDegrees: 30,
      );
      figure.addComponent(look);
      // Straight to the side of the head (model +X), at head height.
      goal(5, -1.6, 0);
      ik().update(1 / 60);
      final model = service.models.get(_figurePath)!;
      final m = posed(model, player);
      final head = SkeletonTopology.of(model.data).indexOf('head');
      final q = Float64List(4);
      ikRotationOfMatrix(m, head * 16, q, 0);
      final forward = IKQuat.rotate(q, 0, (0, 0, 1));
      final degrees = math.atan2(forward.$1, forward.$3) * 180 / math.pi;
      expect(degrees, closeTo(30, 2), reason: 'clamped at 30°');
      look.clampDegrees = 120;
      ik().update(1 / 60);
      final m2 = posed(model, player);
      ikRotationOfMatrix(m2, head * 16, q, 0);
      final f2 = IKQuat.rotate(q, 0, (0, 0, 1));
      expect(f2.$1, greaterThan(0.95), reason: 'looking at it');
    });

    test('lets go of a target behind it, or further away than it looks', () {
      final look = LookAt3DComponent(
        target: const EntityTarget.name('Goal'),
        smoothing: 0,
        clampDegrees: 60,
      );
      figure.addComponent(look);
      final model = service.models.get(_figurePath)!;
      final head = SkeletonTopology.of(model.data).indexOf('head');
      double turned() {
        ik().update(1 / 60);
        final q = Float64List(4);
        ikRotationOfMatrix(posed(model, player), head * 16, q, 0);
        final f = IKQuat.rotate(q, 0, (0, 0, 1));
        return math.atan2(f.$1, f.$3).abs() * 180 / math.pi;
      }

      // Behind it (model -Z is the engine's +Z), a little to one side: the
      // head does not twist round to its clamp over its shoulder.
      final target = goal(0.5, -1.6, 5);
      expect(turned(), lessThan(1), reason: 'behind it: let go');
      // To its side: looked at, as far as the clamp.
      target.getComponent<TransformComponent>()!.position.setValues(5, -1.6, 0);
      expect(turned(), greaterThan(55));
      look.maxDistance = 3;
      expect(turned(), lessThan(1), reason: '5 m away, further than it looks');
      look.maxDistance = 8;
      expect(turned(), greaterThan(55));
    });

    test(
      'feet on a step: the higher one lifted; down a step: hips lowered',
      () {
        figure.addComponent(FootPlacement3DComponent(smoothing: 0));
        final model = service.models.get(_figurePath)!;
        // No probe: nothing moves.
        ik().update(1 / 60);
        final rest = posed(model, player);
        final left0 = at(model, rest, 'foot.L');
        // The left foot (model +X) over a step 0.2 m high: one step to turn
        // on, a frame drawn to see the feet, a step to find the ground.
        engine.context.groundProbe3D = _Floor(stepX: 0.05, stepHeight: 0.2);
        ik().update(1 / 60);
        posed(model, player);
        ik().update(1 / 60);
        final up = posed(model, player);
        expect(at(model, up, 'foot.L').$2, closeTo(left0.$2 + 0.2, 0.02));
        expect(at(model, up, 'foot.R').$2, closeTo(left0.$2, 0.02));
        expect(
          at(model, up, 'hips').$2,
          closeTo(0.95, 0.01),
          reason: 'no drop',
        );

        // The left foot over a hole 0.2 m down: the hips go down to reach.
        engine.context.groundProbe3D = _Floor(stepX: 0.05, stepHeight: -0.2);
        posed(model, player);
        ik().update(1 / 60);
        final down = posed(model, player);
        expect(at(model, down, 'hips').$2, closeTo(0.75, 0.02));
        expect(at(model, down, 'foot.L').$2, closeTo(left0.$2 - 0.2, 0.02));
        expect(at(model, down, 'foot.R').$2, closeTo(left0.$2, 0.02));
      },
    );

    test('a foot blended into the ground is lifted out of it at once', () {
      figure.addComponent(FootPlacement3DComponent());
      final model = service.models.get(_figurePath)!;
      engine.context.groundProbe3D = _Floor();
      final topology = SkeletonTopology.of(model.data);
      final hips = topology.indexOf('hips');
      final lower = _Lower(hips, 0.1);
      final sole = at(model, posed(model, player), 'foot.L').$2;
      for (var i = 0; i < 2; i++) {
        ik().update(1 / 60);
        posed(model, player);
      }
      // Standing on it, nothing moves; the very frame the hips are 10 cm
      // lower, the feet stay on the ground and the knees bend.
      expect(at(model, posed(model, player), 'foot.L').$2, closeTo(sole, 1e-3));
      final low = posed(model, player, first: lower);
      expect(at(model, low, 'hips').$2, closeTo(0.85, 1e-3));
      for (final foot in ['foot.L', 'foot.R']) {
        expect(at(model, low, foot).$2, closeTo(sole, 2e-3), reason: foot);
      }

      // Toes lower than they rest lift the foot too. (This figure has none:
      // its foot stands in, as a toe that rests 4 cm higher.)
      final feet = player.modifiers!.modifiers
          .whereType<FootPlacement3DModifier>()
          .single;
      feet
        ..toe[0] = topology.indexOf('foot.L')
        ..toeHeight[0] = sole + 0.04;
      final tiptoe = posed(model, player, first: lower);
      expect(at(model, tiptoe, 'foot.L').$2, closeTo(sole + 0.04, 2e-3));
      expect(at(model, tiptoe, 'foot.R').$2, closeTo(sole, 2e-3));

      // Feet that reach into a wall, where the ray starts inside it, are not
      // put up on it, half a metre high.
      engine.context.groundProbe3D = _Floor()..walled = true;
      feet.toe[0] = -1;
      for (var i = 0; i < 30; i++) {
        ik().update(1 / 60);
        posed(model, player);
      }
      expect(at(model, posed(model, player), 'foot.L').$2, closeTo(sole, 2e-3));

      // No ground in reach: in the air a foot hangs as it is.
      engine.context.groundProbe3D = _Floor()..gone = true;
      ik().update(1 / 60);
      final hangs = posed(model, player, first: lower);
      expect(at(model, hangs, 'foot.R').$2, closeTo(sole - 0.1, 0.02));
    });
  });
}
