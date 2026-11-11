// Retargeting: a clip made for the mannequin (arms hanging, lower-case
// names, every rest unturned) played on a hero-like figure (Unity names,
// 1.2 times as tall, a T-pose, Blender-turned rests) — limbs lined up to
// the clip's rest, the arm raised where the clip raises it, the hips moved
// by the hip-height ratio; a clip on the same bones moved over as it is;
// and in a game, a state naming another file's clip.
@Tags(['graphics3d'])
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show
        AnimationData,
        ModelData,
        NullGpuDevice,
        Pose,
        SkeletonTopology,
        loadModelData,
        rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';
import 'retarget_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ModelData mannequin;
  late ModelData hero;
  late RigFile mannequinRig;
  late RigFile heroRig;

  RigFile auto(ModelData m) {
    final t = SkeletonTopology.of(m);
    return HumanoidAutoMap.map([
      for (var n = 0; n < t.nodeCount; n++) t.nameOf(n),
    ], t.parents).toRig();
  }

  setUpAll(() async {
    mannequin = await loadModelData(mannequinGlb(), name: 'mannequin');
    hero = await loadModelData(heroLikeGlb(), name: 'hero');
    mannequinRig = auto(mannequin);
    heroRig = auto(hero);
  });

  /// Where [bone] of [model] points in [clip] at [time]: the unit
  /// direction from it to [tip], in the model's space.
  List<double> direction(
    ModelData model,
    AnimationData? clip,
    double time,
    String bone,
    String tip,
  ) {
    final t = SkeletonTopology.of(model);
    final pose = Pose.rest(model);
    if (clip != null) AnimationClip(clip).sample(time, pose);
    final m = Float32List(t.nodeCount * 16);
    t.evaluate(pose, m);
    final a = t.indexOf(bone) * 16, b = t.indexOf(tip) * 16;
    final d = [
      m[b + 12] - m[a + 12],
      m[b + 13] - m[a + 13],
      m[b + 14] - m[a + 14],
    ];
    final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    return [d[0] / l, d[1] / l, d[2] / l];
  }

  double degreesBetween(List<double> a, List<double> b) =>
      math.acos((a[0] * b[0] + a[1] * b[1] + a[2] * b[2]).clamp(-1.0, 1.0)) *
      180 /
      math.pi;

  double hipsY(ModelData model, AnimationData clip, double time) {
    final t = SkeletonTopology.of(model);
    final pose = Pose.rest(model);
    AnimationClip(clip).sample(time, pose);
    final m = Float32List(t.nodeCount * 16);
    t.evaluate(pose, m);
    return m[t.indexOf('Hips') * 16 + 13];
  }

  AnimationData raise() {
    final t = SkeletonTopology.of(mannequin);
    final hips = mannequin.nodes[t.indexOf('hips')].translation!;
    return raiseArm(t.indexOf, [hips.x, hips.y, hips.z]);
  }

  test('both figures find their humanoid bones by name', () {
    expect(mannequinRig.missingRequired, isEmpty);
    expect(heroRig.missingRequired, isEmpty);
    expect(heroRig.boneOf(HumanoidBone.leftLowerArm), 'LowerArm.L');
  });

  test('the arm goes where the clip puts it, from a T-pose rest', () {
    final clip = raise();
    final baked = Retarget3D.humanoid(
      source: mannequin,
      sourceRig: mannequinRig,
      target: hero,
      targetRig: heroRig,
      clip: clip,
    )!;
    // At the clip's start the mannequin's arm hangs: so does the hero's,
    // though it stands in a T-pose.
    expect(
      degreesBetween(
        direction(hero, baked, 0, 'UpperArm.L', 'LowerArm.L'),
        direction(mannequin, clip, 0, 'upper_arm.L', 'forearm.L'),
      ),
      lessThan(5),
    );
    // Raised: forward, as the clip's.
    final want = direction(mannequin, clip, 1, 'upper_arm.L', 'forearm.L');
    expect(want[2], closeTo(1, 1e-3));
    expect(
      degreesBetween(
        direction(hero, baked, 1, 'UpperArm.L', 'LowerArm.L'),
        want,
      ),
      lessThan(5),
    );
    // The right arm, which the clip leaves alone, hangs too.
    expect(
      direction(hero, baked, 1, 'UpperArm.R', 'LowerArm.R')[1],
      lessThan(-0.99),
    );
  });

  test('without lining up, the T-pose stays where the clip has its rest', () {
    final baked = Retarget3D.humanoid(
      source: mannequin,
      sourceRig: mannequinRig,
      target: hero,
      targetRig: heroRig,
      clip: raise(),
      options: const Retarget3DOptions(autoAlign: false),
    )!;
    expect(
      direction(hero, baked, 0, 'UpperArm.L', 'LowerArm.L')[0],
      greaterThan(0.99),
      reason: 'still out sideways',
    );
  });

  test('the hips move by the ratio of hip heights', () {
    final baked = Retarget3D.humanoid(
      source: mannequin,
      sourceRig: mannequinRig,
      target: hero,
      targetRig: heroRig,
      clip: raise(),
    )!;
    // Mannequin hips 0.87 m over its feet, the hero's 1.04 m: 1.195 times.
    final ratio = (1.14 - 0.1) / (0.95 - 0.08);
    expect(
      hipsY(hero, baked, 1) - hipsY(hero, baked, 0),
      closeTo(0.1 * ratio, 1e-3),
    );
    expect(baked.duration, 1);
    expect(baked.samplers.first.input, hasLength(31), reason: '30 a second');
  });

  test('a clip on the same bones is moved over as it is', () {
    final walk = mannequin.animations.firstWhere((a) => a.name == 'walk');
    final map = Retarget3D.sameBones(mannequin, mannequin, walk);
    expect(map, isNotNull);
    final moved = Retarget3D.remap(walk, map!, name: 'other.glb#walk');
    expect(moved.name, 'other.glb#walk');
    expect(identical(moved.samplers, walk.samplers), isTrue);
    expect(Retarget3D.sameBones(mannequin, hero, walk), isNull);
  });

  group('in a game', () {
    const heroPath = 'assets/models/hero.glb';
    const animsPath = 'assets/anims/mannequin.glb';
    late Engine engine;
    late Graphics3D service;

    setUp(() async {
      service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
      engine = Engine(
        config: EngineConfig(services: [service]),
        context: EngineContext(
          bundle: TestBundle({
            heroPath: heroLikeGlb(),
            animsPath: mannequinGlb(),
            '$heroPath.rig.json': Uint8List.fromList(
              utf8.encode(heroRig.encode()),
            ),
          }),
        ),
      );
      await engine.initialize();
      await service.models.load(heroPath);
    });
    tearDown(() => engine.dispose());

    test('a state naming another file\'s clip plays it, retargeted', () async {
      const key = '$animsPath#walk';
      final animators = AnimatorSystem(
        loader: (_) async => const AnimatorGraph(
          entry: 'walk',
          states: [AnimatorState(name: 'walk', clip: key)],
        ),
      );
      engine.world.addSystem(animators);
      final player = AnimationPlayerComponent();
      final figure = engine.world.createEntityWithComponents([
        TransformComponent(),
        ModelComponent(model: heroPath),
        player,
        AnimatorComponent(graphPath: 'hero.animator.json'),
      ], name: 'Hero');
      animators.update(1 / 60);
      for (var i = 0; i < 20 && animators.graphOf(figure) == null; i++) {
        await pumpEventQueue();
      }
      expect(animators.graphOf(figure), isNotNull);
      final model = service.models.get(heroPath)!;
      expect(model.clips.has(key), isTrue, reason: 'found before it played');
      expect(model.clips[key]!.duration, 1);
      animators.update(1 / 60);
      expect(player.playingClip, key);
      // A key it has no clip for is asked for once, then plays nothing.
      expect(model.clips['$animsPath#fly'], isNull);
      await pumpEventQueue();
      expect(model.clips.has('$animsPath#fly'), isFalse);
    });

    test('a source that changes is read again', () async {
      final model = service.models.get(heroPath)!;
      final sources = engine.world.getSystem<Animation3DSystem>()!.clipSources;
      await sources.preload(model, heroPath, const ['$animsPath#idle']);
      expect(model.clips.has('$animsPath#idle'), isTrue);
      sources.reload(animsPath);
      expect(model.clips.has('$animsPath#idle'), isFalse);
      model.clips['$animsPath#idle'];
      for (var i = 0; i < 20 && !model.clips.has('$animsPath#idle'); i++) {
        await pumpEventQueue();
      }
      expect(model.clips.has('$animsPath#idle'), isTrue);
    });
  });
}
