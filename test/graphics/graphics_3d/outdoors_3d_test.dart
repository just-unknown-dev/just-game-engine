// The world outdoors on the CPU: where the sun and moon stand, one weather
// turning into another and what it does to the ground, lightning, lights
// that shine by night, water asked for its height, grass growing round the
// camera, and what leans in the wind.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show NullGpuDevice, rendererNullShaders;

import 'fixtures.dart';

const _step = 1 / 60;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Engine engine;
  late Graphics3D service;

  // Tests run as if on Android, where the grass is thinner.
  setUp(() async {
    service = Graphics3D(device: NullGpuDevice(shaders: rendererNullShaders));
    engine = Engine(
      config: EngineConfig(services: [service]),
      context: EngineContext(bundle: TestBundle({cubePath: cubeGlb()})),
    );
    await engine.initialize();
    service.sceneRenderer.grassQuality = 1;
  });
  tearDown(() => engine.dispose());

  final view = frameView(eye: Vector3(0, -3, -8));

  Entity add(String name, List<Component> components, {Vector3? at}) {
    final entity = engine.world.createEntity(name: name)
      ..addComponent(TransformComponent(position: at ?? Vector3.zero()));
    components.forEach(entity.addComponent);
    return entity;
  }

  void run(double seconds) {
    for (var i = 0; i < (seconds / _step).round(); i++) {
      engine.world.update(_step);
    }
  }

  group('the sun', () {
    final out = Vector3.zero();

    test('stands south at noon, as high as the latitude and day say', () {
      SunPath.sun(12, out, latitude: 40, day: 172);
      expect(out.x, closeTo(0, 1e-9));
      expect(out.z, lessThan(0), reason: 'south: -Z with north along +Z');
      final height = math.asin(-out.y) * 180 / math.pi;
      expect(height, closeTo(90 - 40 + 23.4, 0.3));
      SunPath.sun(12, out, latitude: 40, day: 355);
      expect(
        math.asin(-out.y) * 180 / math.pi,
        closeTo(90 - 40 - 23.4, 0.3),
        reason: 'midwinter',
      );
    });

    test('rises in the east, sets in the west, is under us at midnight', () {
      SunPath.sun(6, out, latitude: 0, day: 81);
      expect(out.x, closeTo(1, 0.01));
      expect(out.y, closeTo(0, 0.01));
      SunPath.sun(18, out, latitude: 0, day: 81);
      expect(out.x, closeTo(-1, 0.01));
      SunPath.sun(0, out, latitude: 40, day: 81);
      expect(out.y, greaterThan(0.5));
    });

    test('is up between the rise and the set daylight gives', () {
      for (final (latitude, day) in [
        (0.0, 81.0),
        (40.0, 172.0),
        (-35.0, 20.0),
      ]) {
        final (:rise, :set) = SunPath.daylight(latitude: latitude, day: day)!;
        for (final hour in [rise, set]) {
          SunPath.sun(hour, out, latitude: latitude, day: day);
          expect(out.y, closeTo(0, 1e-6), reason: '$latitude, day $day');
        }
        expect(rise, lessThan(12));
        expect(set, greaterThan(12));
      }
      expect(SunPath.daylight(latitude: 80, day: 172), isNull);
    });

    test('and the full moon stands across from it', () {
      final moon = Vector3.zero();
      for (final hour in [3.0, 11.0, 20.0]) {
        SunPath.sun(hour, out);
        SunPath.moon(hour, moon);
        expect(out.dot(moon), closeTo(-1, 1e-6), reason: '$hour');
      }
      expect(SunPath.moonLit(0.5), 1);
      expect(SunPath.moonLit(0), 0);
    });

    test('north turns the whole sky', () {
      SunPath.sun(12, out, north: math.pi / 2);
      expect(out.x, lessThan(-0.2), reason: 'south is now -X');
      expect(out.z, closeTo(0, 1e-9));
    });

    test('moves on, a day in as many minutes as asked', () {
      final time = TimeOfDayComponent(hour: 23, dayMinutes: 0.5, day: 100);
      add('time', [time]);
      // A sixtieth of half a minute is 24 minutes: 2.5 s are two hours.
      run(2.5);
      expect(time.hour, closeTo(1, 0.02));
      expect(time.day, 101);
      time.dayMinutes = 0;
      final still = time.hour;
      run(1);
      expect(time.hour, still);
    });
  });

  group('the sun drawn', () {
    test('is the hour\'s, whatever the scene\'s own light, unchanged', () {
      final own = Light3DComponent(kind: Light3DKind.directional, intensity: 7);
      add('sun', [own]);
      final time = TimeOfDayComponent(hour: 12, day: 172);
      final clock = add('time', [time]);
      final scene = service.sceneRenderer.scene;
      service.sceneRenderer.update(view);
      expect(scene.sun.direction.y, greaterThan(0.9), reason: 'shines down');
      expect(scene.environment.atmosphere.enabled, isTrue);
      expect(scene.environment.night, 0);
      time.hour = 0;
      service.sceneRenderer.update(view);
      expect(scene.environment.night, 1);
      expect(scene.sun.intensity, lessThan(0.3), reason: 'the moon');
      expect(scene.sun.direction.y, greaterThan(0), reason: 'from above');
      expect(own.intensity, 7);
      engine.world.destroyEntity(clock);
      engine.world.update(_step);
      service.sceneRenderer.update(view);
      expect(scene.sun.intensity, 7, reason: 'its own again');
      expect(scene.environment.atmosphere.enabled, isFalse);
    });

    test('street lights come on as it goes', () {
      add('lamp', [Light3DComponent(intensity: 20, byNight: true)]);
      add('always', [Light3DComponent(intensity: 5)]);
      final time = TimeOfDayComponent(hour: 12);
      add('time', [time]);
      final renderer = service.sceneRenderer;
      renderer
        ..update(view)
        ..update(view);
      expect([for (final l in renderer.scene.lights) l.intensity], [5]);
      time.hour = 23;
      renderer
        ..update(view)
        ..update(view);
      expect([
        for (final l in renderer.scene.lights) l.intensity,
      ], unorderedEquals([20, 5]));
    });
  });

  group('the weather', () {
    test('a level begins in the weather it says', () {
      add('weather', [WeatherComponent(kind: WeatherKind.rain)]);
      run(_step);
      final now = service.outdoors;
      expect(now.weather.rain, closeTo(0.6, 1e-9));
      expect(now.wetness, 1);
      service.sceneRenderer.update(view);
      final env = service.sceneRenderer.scene.environment;
      expect(env.precipitation.amount, closeTo(0.6, 1e-9));
      expect(env.precipitation.snow, isFalse);
      expect(env.clouds.cover, 1);
      expect(env.fogDensity, greaterThan(0));
    });

    test('turns into another: clouds first, rain after, wet ground last', () {
      final c = WeatherComponent(change: 10);
      add('weather', [c]);
      run(1);
      final now = service.outdoors;
      expect(now.weather.cloudCover, closeTo(0.16, 1e-9));
      expect(now.wetness, 0);
      c.kind = WeatherKind.rain;
      run(4);
      expect(now.weather.cloudCover, inExclusiveRange(0.3, 0.7));
      expect(now.weather.rain, 0, reason: 'the clouds gather first');
      run(7);
      expect(now.weather.rain, closeTo(0.6, 1e-6));
      expect(now.wetness, inExclusiveRange(0.05, 0.9));
      run(25);
      expect(now.wetness, 1);
      c.kind = WeatherKind.clear;
      run(12);
      expect(now.weather.rain, 0);
      expect(now.wetness, greaterThan(0.8), reason: 'it dries slowly');
    });

    test('storms strike, seen before they are heard', () {
      add('weather', [WeatherComponent(kind: WeatherKind.storm, seed: 4)]);
      final strikes = <LightningEvent>[];
      engine.world.events.on<LightningEvent>(strikes.add);
      var brightest = 0.0;
      for (var i = 0; i < 60 * 90; i++) {
        engine.world.update(_step);
        brightest = math.max(brightest, service.outdoors.flash);
      }
      // Five a minute.
      expect(strikes.length, inInclusiveRange(4, 14));
      expect(brightest, greaterThan(0.8));
      for (final s in strikes) {
        expect(s.distance, inInclusiveRange(300, 3500));
        expect(s.delay, closeTo(s.distance / 343, 1e-9));
      }
    });

    test('by itself it goes from one to a likely next, the same each time', () {
      List<WeatherKind> week() {
        final c = WeatherComponent(
          automatic: true,
          changeEvery: 0.05,
          change: 0,
          seed: 9,
        );
        final entity = add('weather', [c]);
        final seen = [c.kind];
        for (var i = 0; i < 60 * 60; i++) {
          engine.world.update(_step);
          if (c.kind != seen.last) seen.add(c.kind);
        }
        engine.world.destroyEntity(entity);
        engine.world.update(_step);
        return seen;
      }

      final first = week();
      expect(first.length, greaterThan(8));
      expect(first.toSet().length, greaterThan(3));
      expect(week(), first);
    });

    test('taken away, the sky is as it was', () {
      final entity = add('weather', [
        WeatherComponent(kind: WeatherKind.storm),
      ]);
      run(1);
      engine.world.destroyEntity(entity);
      run(0.1);
      service.sceneRenderer.update(view);
      final env = service.sceneRenderer.scene.environment;
      expect(env.clouds.cover, 0);
      expect(env.precipitation.amount, 0);
      expect(env.wetness, 0);
      expect(env.fogDensity, 0);
    });

    test('sets how loud the sound on an entity is', () {
      final rain = AudioSourceComponent(clipPath: 'rain.ogg', loop: true);
      final crickets = AudioSourceComponent(clipPath: 'night.ogg', loop: true);
      add('rain', [rain, WeatherSoundComponent(volume: 0.8)]);
      add('crickets', [
        crickets,
        WeatherSoundComponent(of: WeatherSoundOf.night),
      ]);
      final time = TimeOfDayComponent(hour: 12);
      add('time', [time]);
      run(_step);
      expect(rain.volume, 0);
      expect(crickets.volume, 0);
      add('weather', [WeatherComponent(kind: WeatherKind.storm)]);
      time.hour = 0;
      run(_step);
      expect(rain.volume, closeTo(0.8, 1e-9));
      expect(crickets.volume, 1);
    });
  });

  test('a level at rest shows its weather, moves its water, saves nothing '
      'new', () {
    final time = TimeOfDayComponent(hour: 9, dayMinutes: 1);
    final weather = WeatherComponent(
      kind: WeatherKind.rain,
      automatic: true,
      changeEvery: 0.05,
    );
    final water = Water3DComponent();
    add('Sky', [time, weather]);
    add('Sea', [water]);
    final outdoors = service.outdoors;
    for (var i = 0; i < 1200; i++) {
      outdoors.showAtRest(engine.world, _step);
    }
    expect(time.hour, 9);
    expect(weather.kind, WeatherKind.rain);
    expect(outdoors.weather.rain, WeatherLook.of(WeatherKind.rain).rain);
    expect(outdoors.wetness, 1);
    expect(outdoors.seconds, closeTo(20, 1e-6));
    expect(outdoors.secondsAt(0.3), outdoors.seconds);
    expect(outdoors.cloudsX, greaterThan(0));
    final heights = <double>{};
    for (var i = 0; i < 5; i++) {
      outdoors.showAtRest(engine.world, 0.5);
      heights.add(water.heightAt(3, 4));
    }
    expect(heights.length, 5, reason: 'the sea moves');

    // Another weather is there at once, and gone with its component.
    weather.kind = WeatherKind.clear;
    outdoors.showAtRest(engine.world, _step);
    expect(outdoors.weather.rain, 0);
    expect(outdoors.wetness, 0);
    engine.world.destroyEntity(engine.world.findEntityByName('Sky')!);
    outdoors.showAtRest(engine.world, _step);
    expect(outdoors.hasWeather, isFalse);
    expect(outdoors.weather.cloudCover, 0);
  });

  group('water', () {
    test('is drawn where it is asked for its height', () {
      final water = Water3DComponent(waves: 0.5, waveLength: 12);
      add('sea', [water], at: Vector3(0, 2, 0));
      run(1);
      final outdoors = service.outdoors;
      final heights = [
        for (var x = 0; x < 24; x++)
          outdoors.waterHeightAt(engine.world, x.toDouble(), 3)!,
      ];
      expect(heights.reduce(math.max), greaterThan(2.03));
      expect(heights.reduce(math.min), lessThan(1.97));
      service.sceneRenderer.update(view);
      final drawn = service.sceneRenderer.scene.waters.single;
      for (var x = 0; x < 24; x++) {
        expect(drawn.heightAt(x.toDouble(), 3), closeTo(heights[x], 1e-9));
      }
      final before = heights.first;
      run(0.5);
      expect(
        (outdoors.waterHeightAt(engine.world, 0, 3)! - before).abs(),
        greaterThan(1e-3),
        reason: 'its waves move on',
      );
    });

    test('a pool ends where it ends, turned as its entity is', () {
      final pool = Water3DComponent(width: 10, depth: 2, waves: 0);
      add(
        'pool',
        [pool],
        at: Vector3(100, -1, 0),
      ).getComponent<TransformComponent>()!.setEuler(0, math.pi / 2, 0);
      run(_step);
      final o = service.outdoors;
      expect(o.waterHeightAt(engine.world, 100, 4), closeTo(-1, 1e-9));
      expect(o.waterHeightAt(engine.world, 104, 0), isNull);
      final normal = Vector3.zero();
      o.waterHeightAt(engine.world, 100, 0, normal: normal);
      expect(normal.y, closeTo(-1, 1e-9));
    });

    test('a storm raises it, unless told not to', () {
      final sea = Water3DComponent(), lake = Water3DComponent(windWaves: false);
      add('sea', [sea]);
      add('lake', [lake], at: Vector3(0, 50, 0));
      run(_step);
      final calm = sea.surface.waves.first.height;
      add('weather', [WeatherComponent(kind: WeatherKind.storm)]);
      run(2 * _step);
      expect(sea.surface.waves.first.height, greaterThan(calm * 1.8));
      expect(lake.surface.waves.first.height, calm);
    });
  });

  group('grass', () {
    test('grows round the camera and goes as it leaves', () {
      final grass = Grass3DComponent(width: 400, depth: 400, reach: 30);
      add('field', [grass]);
      final renderer = service.sceneRenderer;
      renderer.update(view);
      final standing = renderer.grassTufts;
      // Five a square metre within about thirty metres.
      expect(standing, inInclusiveRange(12000, 24000));
      final far = frameView(eye: Vector3(120, -3, 90));
      for (var i = 0; i < 40; i++) {
        renderer.update(far);
      }
      expect(renderer.grassTufts, inInclusiveRange(12000, 24000));
      for (final batch in renderer.scene.batches) {
        final c = batch.bounds.min + batch.bounds.max;
        final d = (c * 0.5 - Vector3(120, 0, 90)).length;
        expect(d, lessThan(50));
      }
      grass.visible = false;
      renderer.update(far);
      expect(renderer.grassTufts, 0);
      expect(renderer.scene.batches, isEmpty);
    });

    test('stands on the ground given, not where there is none', () {
      final grass = Grass3DComponent(width: 32, depth: 32)
        ..ground = (x, z) => x > 0 ? null : -0.5 * x;
      add('slope', [grass]);
      final renderer = service.sceneRenderer..update(view);
      final all = renderer.grassTufts;
      expect(all, inInclusiveRange(1500, 3500), reason: 'half of it');
      for (final batch in renderer.scene.batches) {
        for (var i = 0; i < batch.count; i++) {
          final o = i * 28;
          expect(batch.data[o + 12], lessThanOrEqualTo(0));
          expect(batch.data[o + 13], closeTo(-0.5 * batch.data[o + 12], 1e-4));
          expect(batch.data[o + 3], closeTo(grass.sway, 1e-6));
        }
      }
      renderer.grassQuality = 0.5;
      renderer.update(view);
      expect(renderer.grassTufts, closeTo(all / 2, all * 0.06));
    });
  });

  test('what sways is told to, still or moving, and is not merged', () {
    final renderer = service.sceneRenderer..staticBatching = true;
    final sway = Sway3DComponent(amount: 0.2);
    add('flag', [Cube3DComponent(), sway, Static3DComponent()]);
    add('post', [Cube3DComponent(), Static3DComponent()], at: Vector3(3, 0, 0));
    add('post 2', [
      Cube3DComponent(),
      Static3DComponent(),
    ], at: Vector3(5, 0, 0));
    for (var i = 0; i < 80; i++) {
      renderer.update(view);
    }
    expect([
      for (final i in renderer.debugShapeInstances) i!.sway,
    ], unorderedEquals([0.2, 0, 0]));
    expect(renderer.staticBatchedShapes, 2);
  });

  test('every outdoor component is saved and read back', () {
    final time = TimeOfDayComponent(hour: 17.5, north: 0.4, moonPhase: 0.2);
    final weather = WeatherComponent(
      kind: WeatherKind.snow,
      automatic: true,
      thunderSound: 'boom.wav',
    );
    final json = sceneJson(engine.context, {
      'Outdoors': [TransformComponent(), time, weather],
      'Rain': [
        TransformComponent(),
        WeatherSoundComponent(of: WeatherSoundOf.wind),
      ],
      'Sea': [
        TransformComponent(),
        Water3DComponent(width: 12, color: const Color(0xFF102030)),
      ],
      'Field': [TransformComponent(), Grass3DComponent(density: 3, seed: 8)],
      'Tree': [TransformComponent(), Sway3DComponent(amount: 0.07)],
      'Lamp': [TransformComponent(), Light3DComponent(byNight: true)],
      'Sky': [
        EnvironmentComponent(atmosphere: true, clouds: 0.4, fogHeight: 30),
      ],
    });
    SceneLoader.load(engine.world, json);
    T of<T extends Component>() =>
        engine.world.query([T]).single.getComponent<T>()!;
    expect(of<TimeOfDayComponent>().hour, 17.5);
    expect(of<TimeOfDayComponent>().north, 0.4);
    expect(of<WeatherComponent>().kind, WeatherKind.snow);
    expect(of<WeatherComponent>().automatic, isTrue);
    expect(of<WeatherComponent>().thunderSound, 'boom.wav');
    expect(of<WeatherSoundComponent>().of, WeatherSoundOf.wind);
    expect(of<Water3DComponent>().width, 12);
    expect(of<Water3DComponent>().color, const Color(0xFF102030));
    expect(of<Grass3DComponent>().seed, 8);
    expect(of<Sway3DComponent>().amount, 0.07);
    expect(of<Light3DComponent>().byNight, isTrue);
    expect(of<EnvironmentComponent>().atmosphere, isTrue);
    expect(of<EnvironmentComponent>().clouds, 0.4);
    expect(of<EnvironmentComponent>().fogHeight, 30);
  });
}
