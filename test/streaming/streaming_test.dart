// Streaming a level: cut into an always-loaded part and cells (the sun,
// the camera and moving bodies stay; small things go in 64 m cells, big
// ones in 256 m cells; persisting entities get keys), then streamed as a
// camera moves: cells within range load (a hierarchy a frame when the
// budget is tight), those beyond the unload range go, an entity marked to
// persist comes back as the game left it (or stays destroyed), and
// loadAround waits for a place to be loaded.
import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

Map<String, dynamic> _entry(String name, List<Map<String, dynamic>> components, {String? parent}) => {
  'name': name,
  'components': components,
  'parentName': ?parent,
};

final _codecs = BuiltInComponents.registry();

Map<String, dynamic> _transform(double x, double z) => _codecs.encode(TransformComponent(position: Vector3(x, 0, z)))!;

Map<String, dynamic> _streaming({bool persist = false, String mode = 'auto', String layer = ''}) => {
  'type': 'StreamingComponent',
  'fields': {'mode': mode, 'layer': layer, 'persist': persist, 'key': ''},
};

StreamingGroup _prop(String name, double x, double z, {double size = 1, List<Map<String, dynamic>> extra = const []}) =>
    StreamingGroup(
      [
        _entry(name, [_transform(x, z), ...extra]),
      ],
      bounds: Aabb3.minMax(Vector3(x - size / 2, -size, z - size / 2), Vector3(x + size / 2, 0, z + size / 2)),
    );

void main() {
  final codecs = _codecs;

  /// A level: a sun and a camera (always loaded), a moving crate (always
  /// loaded), props every 50 m along x from 0 to 1000, a big hall at 600,
  /// a persisting barrel at 300 with a lid under it.
  List<StreamingGroup> level() => [
    StreamingGroup([
      _entry('Sun', [
        {
          'type': 'TransformComponent',
          'fields': <String, dynamic>{},
        },
        {
          'type': 'Light3DComponent',
          'fields': {'kind': 'directional'},
        },
      ]),
    ], position: Vector3.zero()),
    StreamingGroup([
      _entry('Camera', [
        _transform(0, 0),
        {'type': 'VirtualCameraComponent', 'fields': <String, dynamic>{}},
      ]),
    ], position: Vector3.zero()),
    StreamingGroup([
      _entry('Crate', [
        _transform(5, 5),
        {
          'type': 'RigidBody3DComponent',
          'fields': {'bodyType': 'dynamic'},
        },
      ]),
    ], position: Vector3(5, 0, 5)),
    for (var i = 0; i <= 20; i++) _prop('Prop $i', i * 50.0 + 1, 1),
    _prop('Hall', 600, 40, size: 30),
    StreamingGroup(
      [
        _entry('Barrel', [_transform(301, 20), _streaming(persist: true)]),
        _entry('Lid', [_transform(301, 20), _streaming(persist: true)], parent: 'Barrel'),
      ],
      bounds: Aabb3.minMax(Vector3(300, -1, 19), Vector3(302, 0, 21)),
    ),
    StreamingGroup([
      _entry('Pinned', [_transform(900, 0), _streaming(mode: 'alwaysLoaded')]),
    ], position: Vector3(900, 0, 0)),
  ];

  StreamingCut cut() => StreamingBuild.cut(scene: 'test', header: const {'name': 'test'}, groups: level(), codecs: codecs);

  test('cut: kept, in 64 m cells, in 256 m cells, with keys and groups', () {
    final c = cut();
    final kept = [for (final e in c.world['entities'] as List) (e as Map)['name']];
    expect(kept, containsAll(['Sun', 'Camera', 'Crate', 'Pinned', 'World Streaming']));
    expect(kept, isNot(contains('Prop 0')));
    final streaming = codecs.decode(
      ((c.world['entities'] as List).last['components'] as List).first as Map<String, dynamic>,
    )! as WorldStreamingComponent;
    expect(streaming.cells, hasLength(c.cells.length));
    final hall = streaming.cells.singleWhere((i) => i.layer == 1);
    expect(hall.path, StreamingBuild.cellPathFor('test', 'far', 2, 0));
    expect(hall.entities, 1);
    // 21 props in 64 m cells along x (two share none: 50 m apart, some do)
    expect(streaming.cells.where((i) => i.layer == 0).length, greaterThan(10));
    final barrelCell = c.cells[StreamingBuild.cellPathFor('test', 'near', 4, 0)]!;
    expect(barrelCell['groups'], [1, 2], reason: 'a prop, then the barrel and its lid');
    final keys = [
      for (final e in barrelCell['entities'] as List)
        for (final comp in (e as Map)['components'] as List)
          if ((comp as Map)['type'] == 'StreamingComponent') comp['fields']['key'],
    ];
    expect(keys, ['test/near.4.0/0', 'test/near.4.0/1']);
    // ignore: avoid_print
    print('CUT $c');
  });

  group('streaming', () {
    late World world;
    late StreamingCut built;
    late Vector3 eye;
    late WorldStreamingSystem system;

    setUp(() {
      world = World(extensions: [BuiltInComponents.extension]);
      built = cut();
      eye = Vector3.zero();
      system = WorldStreamingSystem(
        read: (path) async => jsonEncode(built.cells[path] ?? (throw StateError('no $path'))),
        camera: () => eye,
      );
      world.addSystem(system);
      // a world without 3-D: what it does not know is left out
      const threeD = {'Light3DComponent', 'RigidBody3DComponent'};
      SceneLoader.load(world, {
        ...built.world,
        'entities': [
          for (final e in built.world['entities'] as List)
            {
              ...(e as Map).cast<String, dynamic>(),
              'components': [
                for (final c in e['components'] as List)
                  if (!threeD.contains((c as Map)['type'])) c,
              ],
            },
        ],
      });
    });

    WorldStreamingState state() => world.query([WorldStreamingComponent]).single.getComponent<WorldStreamingComponent>()!.state!;

    Future<void> run(int frames) async {
      for (var i = 0; i < frames; i++) {
        world.update(1 / 60);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);
      }
    }

    bool has(String name) => world.findEntityByName(name) != null;

    test('near cells load, far ones do not; moving away unloads them', () async {
      await run(20);
      expect(has('Prop 0'), isTrue);
      expect(has('Prop 3'), isTrue, reason: '151 m: within 160 m');
      expect(has('Prop 5'), isFalse, reason: '251 m: beyond');
      expect(has('Hall'), isTrue, reason: 'the far grid: 600 m, within 640 m');
      expect(has('Sun') && has('Crate') && has('Pinned'), isTrue);
      eye.setValues(1000, 0, 0);
      await run(40);
      expect(has('Prop 0'), isFalse);
      expect(has('Prop 20'), isTrue);
      expect(state().unloads, greaterThan(0));
      expect(has('Sun') && has('Pinned'), isTrue, reason: 'always loaded');
    });

    test('a tight budget makes one hierarchy a frame', () async {
      world.query([WorldStreamingComponent]).single.getComponent<WorldStreamingComponent>()!.frameBudgetMs = 0.000001;
      eye.setValues(301, 0, 20);
      await run(3); // read
      final before = state().made;
      world.update(1 / 60);
      expect(state().made - before, lessThanOrEqualTo(2), reason: 'one hierarchy (the barrel and its lid)');
    });

    test('a persisting entity comes back as left, or stays destroyed', () async {
      eye.setValues(301, 0, 20);
      await run(20);
      final barrel = world.findEntityByName('Barrel')!;
      barrel.getComponent<TransformComponent>()!.position.y = -7;
      eye.setValues(-2000, 0, 0);
      await run(30);
      expect(has('Barrel'), isFalse);
      expect(state().saved.keys, containsAll(['test/near.4.0/0', 'test/near.4.0/1']));
      eye.setValues(301, 0, 20);
      await run(30);
      expect(world.findEntityByName('Barrel')!.getComponent<TransformComponent>()!.position.y, -7, reason: 'as it was left');
      world.destroyEntity(world.findEntityByName('Lid')!);
      eye.setValues(-2000, 0, 0);
      await run(30);
      expect(state().saved['test/near.4.0/1'], isNull);
      // saved with a game and read back
      final kept = jsonDecode(jsonEncode(state().toJson())) as Map<String, dynamic>;
      state().restore(kept);
      eye.setValues(301, 0, 20);
      await run(30);
      expect(has('Barrel'), isTrue);
      expect(has('Lid'), isFalse, reason: 'destroyed, it stays destroyed');
    });

    test('across a shift of the origin: cells by their true place, kept state where it truly was', () async {
      eye.setValues(301, 0, 20);
      await run(20);
      world.findEntityByName('Barrel')!.getComponent<TransformComponent>()!.position.y = -7;
      eye.setValues(-2000, 0, 0);
      await run(30);
      expect(has('Barrel'), isFalse);
      // the world moves back 1,024 m; the same true place is 1,024 m nearer
      world.floatingOrigin.shift(Vector3(1024, 0, 0));
      eye.setValues(301 - 1024, 0, 20);
      await run(30);
      final barrel = world.findEntityByName('Barrel')!.getComponent<TransformComponent>()!.position;
      expect([barrel.x, barrel.y], [301 - 1024, -7], reason: 'where it truly was, as left');
      expect(world.findEntityByName('Prop 6')!.getComponent<TransformComponent>()!.position.x, 301 - 1024);
      expect(world.findEntityByName('Lid')!.getComponent<TransformComponent>()!.position.x, closeTo(301 - 1024, 1e-9));
    });

    test('a place waited on fast is read many cells at a time, otherwise as many as the level says', () async {
      final read = system.read;
      var open = 0, most = 0;
      system.read = (path) async {
        most = math.max(most, ++open);
        await Future<void>.delayed(const Duration(milliseconds: 1));
        open--;
        return read(path);
      };
      await run(60);
      expect(most, 2);
      most = 0;
      var done = false;
      unawaited(state().loadAround(Vector3(700, 0, 0), fast: true).then((_) => done = true));
      for (var i = 0; i < 100 && !done; i++) {
        await run(1);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(done, isTrue);
      expect(most, greaterThan(4));
    });

    test('loadAround completes once a far place has loaded', () async {
      await run(5);
      var done = false;
      unawaited(state().loadAround(Vector3(1000, 0, 0), fast: true).then((_) => done = true));
      await run(10);
      expect(done, isTrue);
      expect(has('Prop 20'), isTrue);
      // the camera moved there: it stays
      eye.setValues(1000, 0, 0);
      await run(60);
      expect(has('Prop 20'), isTrue);
      expect(state().pins, isEmpty);
    });
  });
}
