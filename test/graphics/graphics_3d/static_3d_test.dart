// Entities that say they stay as they are (Static3DComponent): drawn from
// the scene's stills, looked at when they come and when they are touched,
// and otherwise left alone; still so when their components change, when they
// are switched off, moved with the world's origin, batched or drawn by a
// kit; an editor looks at them anyway.
@Tags(['graphics3d'])
library;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart' show MeshLayer, NullGpuDevice, rendererNullShaders;
import 'package:just_graphics_engine/testing.dart';

import 'fixtures.dart';

const _cube = cubePath, _bar = 'assets/models/bar.glb';

/// Draws a cube for each of its components, again when told.
class _Kit extends Component {
  int version = 0;
  int count = 1;
}

class _KitProvider extends RenderProvider<_Kit> {
  int built = 0;

  @override
  Object? revisionOf(_Kit component) => component.version;

  @override
  void build(RenderProviderContext context, Entity entity, _Kit component, RenderProviderOutput out) {
    built++;
    final shape = Cube3DComponent();
    for (var i = 0; i < component.count; i++) {
      out.addMesh(
        context.shapes.meshFor(shape, Vector3(1, 1, 1))!,
        context.shapes.materialFor(shape),
        local: Matrix4.translationValues(0, -i.toDouble(), 0),
      );
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;
  late Graphics3DSceneRenderer renderer;
  final view = frameView(eye: Vector3(0, -2, -10));

  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({_cube: cubeGlb(), _bar: skinnedBarGlb()})),
    );
    await engine.initialize();
    renderer = service.sceneRenderer;
  });
  tearDown(() => engine.dispose());

  Entity add(Component drawn, {Vector3? at, bool still = true, List<Component> more = const []}) =>
      engine.world.createEntityWithComponents([
        TransformComponent(position: at ?? Vector3.zero()),
        drawn,
        if (still) Static3DComponent(),
        ...more,
      ]);

  TransformComponent placeOf(Entity e) => e.getComponent<TransformComponent>()!;
  void touch(Entity e) => e.getComponent<Static3DComponent>()!.touch();

  test('a static shape is drawn from the stills, and moves when touched', () {
    final box = add(Cube3DComponent(), at: Vector3(1, 0, 0));
    final loose = add(Cube3DComponent(), at: Vector3(-1, 0, 0), still: false);
    renderer.update(view);
    final scene = renderer.scene;
    expect(scene.stills, hasLength(1));
    expect(scene.instances, hasLength(1));
    final instance = scene.stills.single;
    expect(instance.world.storage[12], 1);

    // moved, but nobody said so
    placeOf(box).position.x = 5;
    placeOf(loose).position.x = -5;
    renderer.update(view);
    expect(instance.world.storage[12], 1);
    expect(scene.instances.single.world.storage[12], -5);
    final version = scene.stills.version;
    renderer.update(view);
    expect(scene.stills.version, version, reason: 'nothing is done for it');

    touch(box);
    renderer.update(view);
    expect(identical(scene.stills.single, instance), isTrue);
    expect(instance.world.storage[12], 5);
    expect(instance.bounds.min.x, 4.5);
    // and found where it is now
    final found = <MeshInstance>[];
    scene.stills.queryBox(Aabb3.minMax(Vector3(4, -1, -1), Vector3(6, 1, 1)), found.add);
    expect(found, [same(instance)]);
  });

  test('its colour and size follow a touch too', () {
    final shape = Cube3DComponent(color: const Color(0xFFFF0000));
    final box = add(shape);
    renderer.update(view);
    final instance = renderer.scene.stills.single;
    shape
      ..color = const Color(0xFF00FF00)
      ..width = 4;
    renderer.update(view);
    expect(instance.bounds.max.x, 0.5);
    touch(box);
    renderer.update(view);
    expect(instance.bounds.max.x, 2);
    expect(instance.visible, isTrue);
    shape.visible = false;
    touch(box);
    renderer.update(view);
    expect(instance.visible, isFalse);
  });

  test('components, switches and ends need no touch', () {
    final a = add(Cube3DComponent(), at: Vector3(1, 0, 0));
    final b = add(Cube3DComponent(), at: Vector3(2, 0, 0));
    final c = add(Cube3DComponent(), at: Vector3(3, 0, 0));
    renderer.update(view);
    final scene = renderer.scene;
    final ofB = scene.stills.singleWhere((i) => i.world.storage[12] == 2);

    a.isActive = false;
    renderer.update(view);
    expect(scene.stills, hasLength(2));
    a.isActive = true;
    engine.world.destroyEntity(c);
    renderer.update(view);
    expect(scene.stills.map((i) => i.world.storage[12]).toSet(), {1.0, 2.0});
    expect(scene.stills, contains(same(ofB)), reason: 'left as it was');

    // no longer static: followed as any other, the same instance
    b.removeComponent<Static3DComponent>();
    placeOf(b).position.x = 7;
    renderer.update(view);
    expect(scene.stills, hasLength(1));
    expect(scene.instances.single, same(ofB));
    expect(ofB.world.storage[12], 7);
    // and static again
    b.addComponent(Static3DComponent());
    renderer.update(view);
    expect(scene.instances, isEmpty);
    expect(scene.stills, hasLength(2));

    // another shape in its place
    a.addComponent(Sphere3DComponent());
    renderer.update(view);
    expect(scene.stills, hasLength(2));
    engine.world.destroyAllEntities();
    renderer.update(view);
    expect(scene.stills, isEmpty);
  });

  test('a static model: loaded, changed for another, hidden; an animated one is followed', () async {
    final model = ModelComponent(model: _cube);
    final crate = add(model, at: Vector3(2, 0, 0));
    final bar = add(ModelComponent(model: _bar), more: [AnimationPlayerComponent(clip: 'bend')]);
    renderer.update(view);
    await renderer.models.load(_cube);
    await renderer.models.load(_bar);
    renderer.update(view);
    final scene = renderer.scene;
    expect(scene.stills, hasLength(1));
    expect(scene.instances, isNotEmpty, reason: 'its pose moves it');
    expect(scene.stills.single.world.storage[12], 2);

    model.model = _bar;
    touch(crate);
    renderer.update(view);
    expect(renderer.debugInstances[_cube], isNull);
    expect(scene.stills, isNotEmpty);
    model.visible = false;
    touch(crate);
    renderer.update(view);
    expect(scene.stills.every((i) => !i.visible), isTrue);

    // held in the view's hands, it is no part of the world that stays
    model
      ..visible = true
      ..layer = Model3DLayer.viewmodel;
    touch(crate);
    renderer.update(view);
    expect(scene.stills, isEmpty);
    expect(scene.instances.where((i) => i.layer == MeshLayer.viewmodel), isNotEmpty);
    model.layer = Model3DLayer.world;
    touch(crate);
    renderer.update(view);
    expect(scene.stills, isNotEmpty);
    expect(scene.instances.where((i) => i.layer == MeshLayer.viewmodel), isEmpty);
    engine.world.destroyEntity(bar);
    renderer.update(view);
    expect(scene.instances, isEmpty);
  });

  test('what a kit draws for one stays too, and is built again when it says so', () {
    final provider = _KitProvider();
    engine.context.renderProviders.register(provider);
    final kit = _Kit();
    final thing = add(kit, at: Vector3(3, 0, 0));
    renderer.update(view);
    final scene = renderer.scene;
    expect(scene.stills, hasLength(1));
    renderer.update(view);
    expect(provider.built, 1);
    kit
      ..count = 3
      ..version = 1;
    renderer.update(view);
    expect(provider.built, 2);
    expect(scene.stills, hasLength(3));
    expect(scene.stills.map((i) => i.world.storage[12]).toSet(), {3.0});
    placeOf(thing).position.x = 4;
    touch(thing);
    renderer.update(view);
    expect(provider.built, 2);
    expect(scene.stills.map((i) => i.world.storage[12]).toSet(), {4.0});
  });

  test('the world\'s origin moves: so do they, and their entities agree', () {
    final box = add(Cube3DComponent(), at: Vector3(1000, 0, 0));
    renderer.update(view);
    final instance = renderer.scene.stills.single;
    engine.world.floatingOrigin.shift(Vector3(1024, 0, 0));
    renderer.update(view);
    expect(instance.world.storage[12], -24);
    expect(placeOf(box).position.x, -24);
    final version = renderer.scene.stills.version;
    touch(box);
    renderer.update(view);
    expect(renderer.scene.stills.version, version, reason: 'already where it is');
  });

  test('batched at once, and out of the batch when moved', () {
    renderer.staticBatching = true;
    final boxes = [for (var i = 0; i < 5; i++) add(Cube3DComponent(), at: Vector3(i.toDouble(), 0, 0))];
    renderer.update(view);
    expect(renderer.staticBatchedShapes, 5);
    final merged = renderer.scene.stills.singleWhere((i) => i.visible);
    expect(merged.primitive.indexCount, 5 * 36);
    renderer.update(view);
    expect(renderer.scene.stills.where((i) => i.visible), [same(merged)]);

    // moved within the same square: its old place is not drawn any more
    placeOf(boxes[2]).position.y = -3;
    touch(boxes[2]);
    renderer.update(view);
    expect(renderer.staticBatchedShapes, 4);
    expect(merged.primitive.indexCount, 4 * 36);
    expect(merged.primitive.data!.vertices.length, 5 * 24 * 16, reason: 'its vertices are kept');
    expect(renderer.scene.stills.where((i) => i.visible), hasLength(2));
    // and joins again once things have settled
    for (var i = 0; i < 40; i++) {
      renderer.update(view);
    }
    expect(renderer.staticBatchedShapes, 5);
    expect(renderer.scene.stills.where((i) => i.visible), hasLength(1));

    engine.world.destroyEntity(boxes[0]);
    renderer.update(view);
    expect(renderer.staticBatchedShapes, 4);
    renderer.staticBatching = false;
    renderer.update(view);
    expect(renderer.scene.stills.where((i) => i.visible), hasLength(4));
  });

  test('an editor showing the world looks at them every frame', () {
    final box = add(Cube3DComponent());
    renderer.aids = SceneEditorAids();
    renderer.update(view);
    placeOf(box).position.x = 2;
    renderer.update(view);
    expect(renderer.scene.stills.single.world.storage[12], 2);
  });

  test('a Level of Detail component is still told what was seen', () async {
    final near = Lod3DComponent(), behind = Lod3DComponent();
    add(Cube3DComponent(), more: [near]);
    add(Cube3DComponent(), at: Vector3(0, 0, -40), more: [behind]);
    renderer.renderWithoutGpu = true;
    for (var i = 0; i < 2; i++) {
      renderer.update(view);
      service.renderer.render(renderer.scene, renderer.view, service.renderer.device.createSurface(64, 64));
    }
    renderer.update(view);
    expect(near.inView, isTrue);
    expect(near.screenSize, inExclusiveRange(0, 1));
    expect(behind.inView, isFalse);
  });

  test('ten thousand of them cost a frame next to nothing', () {
    for (var i = 0; i < 10000; i++) {
      add(Cube3DComponent(), at: Vector3((i % 100) * 3.0, 0, (i ~/ 100) * 3.0));
    }
    renderer.update(view);
    expect(renderer.scene.stills, hasLength(10000));
    for (var i = 0; i < 30; i++) {
      renderer.update(view);
    }
    final clock = Stopwatch()..start();
    for (var i = 0; i < 200; i++) {
      renderer.update(view);
    }
    final each = clock.elapsedMicroseconds / 200;
    // ignore: avoid_print
    print('10,000 static shapes: ${each.toStringAsFixed(1)} µs a frame');
    expect(each, lessThan(500));

    // one more comes: the others are not made (or placed) again
    final version = renderer.scene.stills.version;
    add(Cube3DComponent(), at: Vector3(-5, 0, 0));
    clock.reset();
    renderer.update(view);
    // ignore: avoid_print
    print('one more: ${clock.elapsedMicroseconds} µs');
    expect(renderer.scene.stills.version, version + 1);
  });
}
