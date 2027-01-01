// Markers, the way there and the maps that show them: on both kinds of
// level, through a shift of the world, and in a saved game.
import 'dart:convert' show utf8;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Transform;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart'
    show ByteData, CachingAssetBundle, Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/widgets.dart';
import 'package:just_game_engine/src/world_map/world_map_painter.dart'
    show WorldMapPainter;

/// Ways that go along x first, then z.
final class _Corner implements MapRouter {
  int asked = 0;
  Vector3? going;
  bool none = false;

  @override
  List<Vector3>? routeBetween(Vector3 from, Vector3 to, {Vector3? going}) {
    asked++;
    this.going = going;
    if (none) return null;
    return [from, Vector3(to.x, from.y, from.z), to];
  }
}

Future<ui.Image> _picture(Color color, [int size = 4]) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  return recorder.endRecording().toImage(size, size);
}

void main() {
  late World world;
  late Entity player;

  setUp(() {
    world = World(extensions: [BuiltInComponents.extension])
      ..initialize()
      ..sceneMode = SceneMode.threeD
      ..addSystem(WorldMapSystem());
    player = world.createEntityWithComponents([
      TransformComponent(),
      TagComponent('player'),
    ], name: 'Player');
  });
  tearDown(() => world.dispose());

  TransformComponent at(Entity e) => e.getComponent<TransformComponent>()!;

  void walkTo(double x, double z) {
    at(player).position.setValues(x, 0, z);
    world.update(1 / 60);
  }

  group('markers', () {
    test('at a place, on an entity, and by a component', () {
      final car = world.createEntityWithComponents([
        TransformComponent(position: Vector3(5, 0, 5)),
      ]);
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(9, 0, 9)),
        MapMarkerComponent(icon: 'house', label: 'Home'),
      ]);
      var told = 0;
      world.markers
        ..addListener(() => told++)
        ..add(WorldMarker('a', at: Vector3(1, 0, 1)))
        ..add(WorldMarker('car', entity: car));
      Map<String, double> xs() => {
        for (final (m, p) in world.markers.placed)
          m.label.isEmpty ? m.id : m.label: p.x,
      };
      expect(xs(), {'Home': 9.0, 'a': 1.0, 'car': 5.0});
      at(car).position.x = 6;
      expect(xs()['car'], 6);
      world.destroyEntity(car);
      expect(xs().keys, ['Home', 'a']);
      world.markers.remove('a');
      expect(told, 3);
      expect(xs().keys, ['Home']);
    });

    test('stay where they are when the world shifts', () {
      world.markers.add(WorldMarker('a', at: Vector3(1000, 0, 0)));
      world.floatingOrigin.shift(Vector3(900, 0, 0));
      final marker = world.markers['a']!;
      expect(world.markers.placeOf(marker)!.x, closeTo(100, 1e-6));
      expect(MapSpace(world).toMap(Vector3(100, 0, 0)).dx, 1000);
      expect(MapSpace(world).toWorld(const Offset(1000, 3)).x, 100);
    });
  });

  group('the guide', () {
    test('follows the one of the player and their car that is on', () {
      final player = world.allTagged('player').first;
      final car = world.createEntityWithComponents([
        TransformComponent(position: Vector3(500, 0, 0)),
        TagComponent('player'),
      ])..isActive = false;
      final space = MapSpace(world);
      expect(space.find('player'), player);
      player.isActive = false;
      expect(space.find('player'), isNull);
      car.isActive = true;
      expect(space.find('player'), car);
      world.markers.setWaypoint(Vector3(560, 0, 0));
      world.update(1 / 60);
      expect(world.guide.distance, closeTo(60, 0.1));
    });

    test('goes to the waypoint, and takes it away on arrival', () {
      final router = _Corner();
      world.guide.router = router;
      world.update(1 / 60);
      expect(world.guide.destination, isNull);
      world.markers.setWaypoint(Vector3(100, 0, 50));
      world.update(1 / 60);
      expect(world.guide.destination!.id, 'waypoint');
      expect(world.guide.distance, closeTo(150, 0.01));
      // Along it: no other is asked for.
      for (var x = 0.0; x <= 100; x += 2) {
        walkTo(x, 1);
      }
      expect(router.asked, 1);
      expect(world.guide.distance, closeTo(49, 0.5));
      expect(world.guide.path.first.x, closeTo(100, 0.01));
      for (var z = 0.0; z <= 45; z += 2) {
        walkTo(100, z);
      }
      expect(world.markers['waypoint'], isNull);
      world.update(1 / 60);
      expect(world.guide.hasPath, isFalse);
      expect(world.guide.distance, 0);
    });

    test('another way when the player strays, not at every step', () {
      final router = _Corner();
      world.guide.router = router;
      world.markers.setWaypoint(Vector3(100, 0, 0));
      walkTo(0, 0);
      expect(router.going, isNull);
      for (var z = 0.0; z < 60; z += 0.25) {
        walkTo(0, z);
      }
      expect(router.asked, inInclusiveRange(2, 5));
      expect(router.going!.z, closeTo(1, 0.01));
      router
        ..none = true
        ..asked = 0;
      world.guide.refresh();
      for (var i = 0; i < 180; i++) {
        world.update(1 / 60);
      }
      expect(router.asked, inInclusiveRange(2, 4));
      expect(world.guide.hasPath, isFalse);
      expect(
        world.guide.distance,
        closeTo(math.sqrt(100 * 100 + 59.75 * 59.75), 0.1),
      );
    });

    test('to the last marker that asks, and it follows', () {
      world.guide.router = _Corner();
      final van = world.createEntityWithComponents([
        TransformComponent(position: Vector3(50, 0, 0)),
      ]);
      world.markers
        ..add(WorldMarker('a', at: Vector3(10, 0, 0), route: true))
        ..add(WorldMarker('van', entity: van, route: true))
        ..add(WorldMarker('b', at: Vector3(20, 0, 0)));
      world.update(1 / 60);
      expect(world.guide.destination!.id, 'van');
      at(van).position.x = 80;
      world.update(1 / 60);
      expect(world.guide.distance, closeTo(80, 0.01));
    });

    test('through a shift of the world', () {
      final router = _Corner();
      world.guide.router = router;
      world.markers.setWaypoint(Vector3(2000, 0, 0));
      walkTo(1000, 0);
      world.floatingOrigin.shift(Vector3(1000, 0, 0));
      at(player).position.x = 10;
      world.update(1 / 60);
      expect(world.guide.distance, closeTo(990, 0.1));
      expect(router.asked, 1);
    });

    test('a saved game keeps the waypoint', () async {
      world.context.saves
        ..world = world
        ..store = MemorySaveStore()
        ..openLevel = (world, level) async {};
      world.markers.setWaypoint(Vector3(7, 0, 8));
      await world.context.saves.save('a', picture: false);
      world.markers.setWaypoint(null);
      await world.context.saves.load('a');
      final own = world.markers['waypoint']!;
      expect(world.markers.placeOf(own)!.z, 8);
      world.context.saves.newGame();
      expect(world.markers['waypoint'], isNull);
    });
  });

  group('the map', () {
    const file = WorldMapFile(
      left: -200,
      top: -200,
      tileSize: 100,
      columns: 4,
      rows: 4,
      pixels: 4,
      tiles: 'm',
      overview: 'm_all.png',
      missing: ['0_0'],
    );

    testWidgets('reads what is in view, and lets go of the rest', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final read = <String>[];
        final map = WorldMapPicture(
          file,
          keep: 3,
          readPicture: (path) async {
            read.add(path);
            if (path.contains('3_3')) throw StateError('gone');
            return _picture(const Color(0xFF00FF00));
          },
        );
        var told = 0;
        map.addListener(() => told++);
        expect(map.tile(0, 0), isNull);
        expect(map.tile(1, 1), isNull);
        expect(map.tile(1, 1), isNull);
        expect(map.tile(3, 3), isNull);
        Future<void> settle() =>
            Future<void>.delayed(const Duration(milliseconds: 60));
        await settle();
        expect(read, ['m_1_1.png', 'm_3_3.png']);
        expect(told, 1);
        expect(map.tile(1, 1), isNotNull);
        expect(map.tile(3, 3), isNull);
        for (final x in [0, 2, 3]) {
          map.tile(x, 1);
          await settle();
        }
        expect(map.tilesKept, 3);
        expect(map.tile(1, 1), isNull, reason: 'it was looked at longest ago');
        expect(read.where((p) => p == 'm_3_3.png'), hasLength(1));
        await settle();
        map.dispose();
      });
    });

    testWidgets('the level says which is its map', (tester) async {
      await tester.runAsync(() async {
        final picture = await _picture(const Color(0xFF204020));
        final png = (await picture.toByteData(format: ui.ImageByteFormat.png))!;
        final world =
            World(
                context: EngineContext(
                  bundle: _Files({
                    'm.worldmap.json': utf8.encode(file.encode()),
                    'm_all.png': png.buffer.asUint8List(),
                  }),
                ),
              )
              ..initialize()
              ..addSystem(WorldMapSystem());
        final level = WorldMapComponent(map: 'm.worldmap.json');
        final entity = world.createEntityWithComponents([level]);
        Future<void> settle() async {
          world.update(1 / 60);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }

        expect(world.guide.map, isNull);
        await settle();
        expect(world.guide.map!.file.columns, file.columns);
        expect(world.guide.map!.overview, isNotNull);
        // One that is not there: none, and the game goes on.
        level.map = 'gone.worldmap.json';
        await settle();
        expect(world.guide.map, isNull);
        level.map = 'm.worldmap.json';
        await settle();
        expect(world.guide.map, isNotNull);
        world.destroyEntity(entity);
        await settle();
        expect(world.guide.map, isNull);
        world.dispose();
      });
    });

    test('turns with the camera, and knows which way someone faces', () {
      final camera = OutputCamera(viewportSize: const Size(800, 600))
        ..z = -10
        ..pitch = 0.2;
      final space = MapSpace(world, camera);
      // It looks along +z: north, with +x on its right.
      expect(space.heading, closeTo(0, 1e-3));
      expect(space.toMap(Vector3(3, 0, 4)), const Offset(3, -4));
      expect(space.toWorld(const Offset(3, -4)), Vector3(3, 0, 4));
      camera.yaw = math.pi;
      expect(space.heading.abs(), closeTo(math.pi, 1e-3));
      // A camera's right is to the right on a map turned with it.
      camera
        ..yaw = 0.7
        ..pitch = 0.3;
      final right = Vector3.zero(), left = Vector3.zero();
      final ray = Ray3D();
      camera
        ..screenToWorldRay(const Offset(700, 300), ray)
        ..lens = const CameraLens.perspective();
      camera.screenToWorldRay(const Offset(700, 300), ray);
      ray.atInto(50, right);
      camera.screenToWorldRay(const Offset(100, 300), ray);
      ray.atInto(50, left);
      final across = space.toMap(right) - space.toMap(left);
      final turned = -space.heading;
      expect(
        across.dx * math.cos(turned) - across.dy * math.sin(turned),
        greaterThan(1),
      );
      // It faces −z: south. A quarter turn takes it west or east.
      expect(space.facingOf(player).abs(), closeTo(math.pi, 1e-6));
      at(player).setEuler(0, -math.pi / 2, 0);
      expect(space.facingOf(player).abs(), closeTo(math.pi / 2, 1e-6));
    });

    test('keeps markers at its edge', () {
      const size = Size(200, 100);
      Offset keep(Offset at, {bool round = false}) =>
          WorldMapPainter.keepInside(at, size, 10, round: round);
      expect(keep(const Offset(120, 60)), const Offset(120, 60));
      expect(keep(const Offset(1100, 50)), const Offset(190, 50));
      expect(keep(const Offset(100, -500)), const Offset(100, 10));
      final corner = keep(const Offset(1100, 1050), round: true);
      final dx = (corner.dx - 100) / 90, dy = (corner.dy - 50) / 40;
      expect(dx * dx + dy * dy, closeTo(1, 1e-9));
    });

    testWidgets('the minimap draws the picture, the way and the player', (
      tester,
    ) async {
      final map = (await tester.runAsync(() async {
        final all = await _picture(const Color(0xFF204020));
        final tile = await _picture(const Color(0xFF408040));
        final map = WorldMapPicture(
          file,
          readPicture: (path) async =>
              path.contains('all') ? all.clone() : tile.clone(),
        );
        for (var y = 0; y < 4; y++) {
          for (var x = 0; x < 4; x++) {
            map.tile(x, y);
          }
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return map;
      }))!;
      world.guide.router = _Corner();
      world.markers
        ..setWaypoint(Vector3(60, 0, 40))
        ..add(
          WorldMarker(
            'far',
            at: Vector3(5000, 0, 0),
            color: const Color(0xFFFF0000),
          ),
        );
      world.update(1 / 60);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox.square(
                dimension: 200,
                child: MiniMap(
                  world: world,
                  map: map,
                  shape: BoxShape.rectangle,
                  border: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final image = await tester.runAsync(
        () => (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
            .toImage(),
      );
      final data = (await tester.runAsync(
        () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      Color pixel(int x, int y) {
        final i = (y * 200 + x) * 4;
        return Color.fromARGB(
          255,
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        );
      }

      // One pixel a unit: 100 to an edge.
      expect(pixel(20, 150), const Color(0xFF408040), reason: 'a tile');
      expect(pixel(100, 100), const Color(0xFFFFFFFF), reason: 'the player');
      expect(pixel(140, 100), const Color(0xFFB07CFF), reason: 'the way');
      expect(pixel(160, 80), const Color(0xFFB07CFF), reason: 'round');
      expect(pixel(188, 100), const Color(0xFFFF0000), reason: 'at the edge');
      map.dispose();
    });

    testWidgets('the big map: a tap puts the waypoint, a drag moves it', (
      tester,
    ) async {
      final controller = WorldMapController();
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 400,
              child: WorldMapView(world: world, controller: controller),
            ),
          ),
        ),
      );
      final middle = tester.getCenter(find.byType(WorldMapView));
      final scale = controller.scale!;
      expect(controller.center, Offset.zero);
      world.guide.router = _Corner();
      await tester.tapAt(middle + const Offset(80, -40));
      await tester.pump();
      await tester.pump();
      expect(world.guide.hasPath, isTrue, reason: 'the game stands still');
      Vector3? own() => switch (world.markers['waypoint']) {
        null => null,
        final m => world.markers.placeOf(m),
      };
      expect(own()!.x, closeTo(80 / scale, 0.01));
      expect(own()!.z, closeTo(40 / scale, 0.01));
      // On it again: away.
      await tester.tapAt(middle + const Offset(82, -41));
      await tester.pump();
      expect(own(), isNull);

      await tester.dragFrom(middle, const Offset(100, 0));
      await tester.pump();
      expect(controller.center!.dx, lessThan(-60 / scale));
      final before = controller.scale!;
      final mouse = TestPointer(1, PointerDeviceKind.mouse)
        ..hover(middle + const Offset(50, 0));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
      await tester.pump();
      expect(controller.scale!, greaterThan(before));
      controller.zoom(0.0001);
      await tester.pump();
      expect(controller.scale!, lessThan(before));
      expect(tester.takeException(), isNull);
    });

    testWidgets('markers over the game, and at its edge when behind', (
      tester,
    ) async {
      final drawn = <String, Offset>{};
      for (final name in ['ahead', 'behind']) {
        world.context.markerIcons.add(name, (canvas, radius, color) {
          final m = canvas.getTransform();
          drawn[name] = Offset(m[12], m[13]);
        });
      }
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final camera =
          OutputCamera(
              viewportSize: const Size(400, 300),
              lens: const CameraLens.perspective(),
            )
            ..z = -10
            ..pitch = 0.0001;
      world.markers
        ..add(WorldMarker('a', at: Vector3(0, 0, 10), icon: 'ahead', lift: 0))
        ..add(
          WorldMarker('b', at: Vector3(30, 0, -60), icon: 'behind', lift: 0),
        );
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: MarkerLayer(world: world, camera: camera),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(drawn['ahead']!.dx, closeTo(200, 1));
      expect(drawn['ahead']!.dy, closeTo(150, 1));
      final behind = drawn['behind']!;
      expect(
        behind.dx == 28 || behind.dx == 372 || behind.dy == 272,
        isTrue,
        reason: '$behind',
      );
    });
  });
}

final class _Files extends CachingAssetBundle {
  _Files(this.files);

  final Map<String, List<int>> files;

  @override
  Future<ByteData> load(String key) async {
    final bytes = files[key];
    if (bytes == null) throw StateError('no $key');
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}
