// Pose modifiers: steps that change a model's pose after its clips and
// layers — run once per sample at the top (never inside a layer), forcing a
// fresh pose while active, told where the model stands, kept in step by
// model-space matrices; what the renderer draws and sockets ride. And the
// animator waiting for its target to get ready (`AnimationTarget.prepare`).
@Tags(['graphics3d'])
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show GpuModel, NullGpuDevice, Pose, gltfToEngine, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _barPath = 'assets/models/bar.glb';

/// Turns [node] [degrees] about +Z (glTF axes), counting its runs.
final class _Turn implements PoseModifier3D {
  _Turn(this.node, this.degrees);

  final int node;
  double degrees;
  bool active = true;
  int runs = 0;
  final List<double> rootX = [];

  @override
  bool get isActive => active;

  @override
  void apply(PoseModifier3DContext context) {
    runs++;
    rootX.add(context.modelRoot.storage[12]);
    final half = degrees * math.pi / 360;
    context.pose.rotations
      ..[node * 4] = 0
      ..[node * 4 + 1] = 0
      ..[node * 4 + 2] = math.sin(half)
      ..[node * 4 + 3] = math.cos(half);
    context.changed(node);
  }
}

/// Lengthens [node]'s bone: its local translation's y becomes [y].
final class _Stretch implements PoseModifier3D {
  _Stretch(this.node, this.y);

  final int node;
  final double y;

  @override
  bool get isActive => true;

  @override
  void apply(PoseModifier3DContext context) {
    context.pose.translations[node * 3 + 1] = y;
    context.changed(node);
  }
}

/// Drives entities called "Gated", ready once [ready] completes.
final class _GatedTarget extends AnimationTarget {
  final Completer<void> ready = Completer<void>();
  int asked = 0;

  @override
  bool drives(Entity entity) => entity.name == 'Gated';

  @override
  Future<void>? prepare(Entity entity, AnimatorGraph graph, World world) {
    asked++;
    return ready.future;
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
      context: EngineContext(bundle: TestBundle({_barPath: skinnedBarGlb()})),
    );
    await engine.initialize();
    await service.models.load(_barPath);
  });
  tearDown(() => engine.dispose());

  GpuModel model() => service.models.get(_barPath)!;
  int node(String name) => model().data.nodes.indexWhere((n) => n.name == name);
  Animation3DSystem system() =>
      engine.world.systems.whereType<Animation3DSystem>().single;

  /// The tip's turn about z in [pose], in degrees.
  double tipTurn(Pose pose) {
    final o = node('tip') * 4;
    return 2 *
        math.atan2(pose.rotations[o + 2], pose.rotations[o + 3]) *
        180 /
        math.pi;
  }

  test('runs once per sample, after the layers, never inside one', () {
    final turn = _Turn(node('tip'), 30);
    final player = AnimationPlayerComponent(clip: 'bend')
      ..modifiers = (PoseModifierStack3D()..modifiers.add(turn));
    final upper = AnimationLayerPlayback('Upper')
      ..weight = 1
      ..presence = 1
      ..presenceTarget = 1;
    upper.player.play('bend', fade: 0);
    player.layers.add(upper);
    final m = model();
    final pose = Pose.rest(m.data);
    samplePlayer(player, m, pose, PlayerScratch(m.data.nodes.length));
    expect(turn.runs, 1);
    expect(tipTurn(pose), closeTo(30, 1e-4), reason: 'over the layer');
  });

  test('an active step always resamples; an idle one does not', () {
    final turn = _Turn(node('tip'), 30);
    final player = AnimationPlayerComponent(clip: 'bend', playing: false)
      ..modifiers = (PoseModifierStack3D()..modifiers.add(turn));
    final m = model();
    final pose = Pose.rest(m.data);
    final scratch = PlayerScratch(m.data.nodes.length);
    expect(samplePlayer(player, m, pose, scratch, skipUnchanged: true), isTrue);
    expect(samplePlayer(player, m, pose, scratch, skipUnchanged: true), isTrue);
    turn.active = false;
    expect(samplePlayer(player, m, pose, scratch, skipUnchanged: true), isTrue);
    expect(
      samplePlayer(player, m, pose, scratch, skipUnchanged: true),
      isFalse,
    );
    expect(turn.runs, 2);
  });

  test('model-space matrices follow a change below the changed node', () {
    final m = model();
    final root = node('root'), tip = node('tip');
    final seen = <double>[];
    final player = AnimationPlayerComponent(playing: false)
      ..modifiers = (PoseModifierStack3D()
        ..modifiers.add(_Probe((c) => seen.add(c.modelSpace[tip * 16 + 13])))
        ..modifiers.add(_Turn(root, 90))
        ..modifiers.add(_Probe((c) => seen.add(c.modelSpace[tip * 16 + 12]))));
    samplePlayer(
      player,
      m,
      Pose.rest(m.data),
      PlayerScratch(m.data.nodes.length),
    );
    expect(seen[0], closeTo(1, 1e-6), reason: 'tip 1 m up at rest');
    expect(seen[1], closeTo(-1, 1e-6), reason: 'turned to -X with the root');
  });

  test('told where the model stands; the identity on no entity', () {
    final turn = _Turn(node('tip'), 10);
    final player = AnimationPlayerComponent(clip: 'bend')
      ..modifiers = (PoseModifierStack3D()..modifiers.add(turn));
    final m = model();
    final pose = Pose.rest(m.data);
    final scratch = PlayerScratch(m.data.nodes.length);
    samplePlayer(player, m, pose, scratch);
    samplePlayer(
      player,
      m,
      pose,
      scratch,
      modelRoot: Matrix4.translationValues(4, 0, 0)..multiply(gltfToEngine),
    );
    expect(turn.rootX, [0, 4]);
  });

  test('the renderer draws the changed pose, from the entity\'s place', () {
    final turn = _Turn(node('tip'), 90);
    final player = AnimationPlayerComponent(clip: 'hop', playing: false)
      ..modifiers = (PoseModifierStack3D()..modifiers.add(turn));
    final bar = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _barPath),
      player,
    ], name: 'Bar');
    bar.getComponent<TransformComponent>()!.position.setValues(3, 0, 0);
    system().update(0.1);
    final renderer = service.sceneRenderer
      ..renderWithoutGpu = true
      ..pixelRatio = 1;
    final view = frameView(eye: Vector3(3, -1, -5), target: Vector3(3, -1, 0));
    renderer.render(ui.Canvas(ui.PictureRecorder()), view);
    final palette = renderer.scene.instances.single.skin!;
    // The tip's joint matrix turns +Y into -X (90° about +Z, glTF axes).
    expect(palette.rows[12 + 1], closeTo(-1, 1e-5));
    expect(turn.rootX.last, closeTo(3, 1e-9));
    // Drawn again while it is active, though nothing else moved.
    final runs = turn.runs;
    renderer.render(ui.Canvas(ui.PictureRecorder()), view);
    expect(turn.runs, greaterThan(runs));
  });

  test('a socket rides the changed pose', () {
    final player = AnimationPlayerComponent(clip: 'hop', playing: false)
      ..modifiers = (PoseModifierStack3D()
        ..modifiers.add(_Stretch(node('tip'), 2)));
    final bar = engine.world.createEntityWithComponents([
      TransformComponent(),
      ModelComponent(model: _barPath),
      player,
    ], name: 'Bar');
    final hat = engine.world.createEntityWithComponents([
      TransformComponent(),
      ParentComponent(parentId: bar.id),
      Socket3DComponent(node: 'tip'),
    ], name: 'Hat');
    system().update(0.1);
    // 2 m up the bar (glTF +Y) is -Y in the engine.
    expect(
      hat.getComponent<TransformComponent>()!.position.y,
      closeTo(-2, 1e-6),
    );
  });

  test('an animator waits for its target to be ready', () async {
    final target = _GatedTarget();
    engine.context.animationTargets.register(target);
    final animators = AnimatorSystem(
      loader: (_) async => const AnimatorGraph(
        states: [AnimatorState(name: 'idle', clip: 'idle')],
        entry: 'idle',
      ),
    );
    engine.world.addSystem(animators);
    final gated = engine.world.createEntityWithComponents([
      TransformComponent(),
      AnimatorComponent(graphPath: 'gated.animator.json'),
    ], name: 'Gated');
    animators.update(1 / 60);
    await pumpEventQueue();
    expect(target.asked, 1);
    expect(animators.graphOf(gated), isNull, reason: 'not ready yet');
    target.ready.complete();
    await pumpEventQueue();
    expect(animators.graphOf(gated), isNotNull);
  });
}

/// Calls [read] on every run.
final class _Probe implements PoseModifier3D {
  _Probe(this.read);

  final void Function(PoseModifier3DContext context) read;

  @override
  bool get isActive => true;

  @override
  void apply(PoseModifier3DContext context) => read(context);
}
