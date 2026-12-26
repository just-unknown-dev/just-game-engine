import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/renderer.dart';
import 'package:meta/meta.dart' show internal;

import '../../../ecs/ecs.dart';
import '../lighting/environment_component.dart';
import 'outdoor_components.dart';
import 'outdoors_3d.dart';
import 'sun_path.dart';

/// Writes the sky, the weather and the light they give into the scene drawn,
/// from the world's components, which keep what they were authored with.
@internal
final class OutdoorLight {
  /// For what [renderer] draws.
  OutdoorLight(this.renderer);

  /// What draws it.
  final Renderer3D renderer;

  final Vector3 _sun = Vector3(0, -1, 0), _moon = Vector3(0, 1, 0);
  final Float32List _seen = Float32List(3);

  // The surroundings last built, and for what.
  bool _building = false;
  bool _own = false;
  int _asked = 0;
  final Vector3 _builtSun = Vector3.zero(), _builtMoon = Vector3.zero();
  double _builtCover = 0, _builtDensity = 0, _builtLight = 0, _builtHaze = 0;
  double _builtNight = 0, _builtSunLight = 0;
  bool _disposed = false;

  // What the sky's colours were last read for.
  final Float64List _readFor = Float64List(12)..fillRange(0, 12, double.nan);
  final Float64List _reading = Float64List(12);
  (double, double, double) _above = (0, 0, 0), _level = (0, 0, 0);

  /// How far, in cosine, the sun moves before the surroundings are built
  /// anew: a degree, or three where that is done on the main thread.
  static const double _turned = kIsWeb ? 0.99862953 : 0.99984770;

  /// Whether the scene's surroundings are this sky's.
  bool get ownsMap => _own;

  /// Its renderer is no longer drawn with.
  void dispose() => _disposed = true;

  /// Writes [world]'s sky, weather and sun into [scene], over what its
  /// [environment] and lights already wrote, [alpha] of the way through
  /// the step.
  void write(
    World world,
    Render3DScene scene,
    EnvironmentComponent? environment,
    Outdoors3D outdoors,
    double alpha,
  ) {
    final env = scene.environment;
    final time = Outdoors3D.firstOf<TimeOfDayComponent>(world);
    final weather = Outdoors3D.firstOf<WeatherComponent>(world);
    final look = outdoors.weather;
    _writeWeather(env, environment, weather, outdoors, alpha);

    final skybox = environment?.skybox.isNotEmpty ?? false;
    final air = env.atmosphere
      ..enabled =
          !skybox && (time != null || (environment?.atmosphere ?? false))
      ..haze = environment?.haze ?? 1;
    outdoors.night = 0;
    if (time != null) {
      _writeSky(time, air);
      outdoors.night = Outdoors3D.nightOf(-_sun.y);
    } else if (air.enabled) {
      // The scene's own sun lights the sky.
      final sun = scene.sun;
      _sun
        ..setValues(-sun.direction.x, -sun.direction.y, -sun.direction.z)
        ..normalize();
      final light = sun.enabled ? sun.intensity : 0.0;
      air
        ..sun.setFrom(_sun)
        ..sunLight = (light, light, light)
        ..moonSize = 0
        ..moonLight = (0, 0, 0);
      outdoors.night = Outdoors3D.nightOf(-_sun.y);
    }
    env.night = time == null && !air.enabled ? 1 : outdoors.night;

    final tables = air.enabled || time != null ? renderer.air : null;
    if ((air.enabled || time != null) &&
        (tables == null || (!renderer.hdr && tables.haze != air.haze))) {
      unawaited(renderer.prepareWorld(haze: air.haze));
    }
    if (time != null) {
      _writeSun(time, scene.sun, tables, env);
    } else if (look.cloudCover > 0 && scene.sun.enabled && weather != null) {
      scene.sun.intensity *= 1 - 0.35 * look.cloudCover * look.cloudCover;
    }
    if (air.enabled && tables != null) {
      _readSky(env, tables, environment);
      _writeMap(env, tables, environment?.reflections ?? true);
    } else if (_own) {
      _own = false;
      _asked++;
      env
        ..map = null
        ..mapBrightness = 1;
    }
    _writeFog(env, environment, look.fog * (weather == null ? 0 : 1), scene);
    if (outdoors.flash > 0) {
      env.mapBrightness *= 1 + outdoors.flash * 6;
      final f = outdoors.flash;
      final (r, g, b) = env.ambientSky;
      env.ambientSky = (r + f * 0.5, g + f * 0.55, b + f * 0.7);
      final (nr, ng, nb) = air.night;
      air.night = (nr + f * 0.35, ng + f * 0.4, nb + f * 0.55);
    }
  }

  void _writeWeather(
    Environment env,
    EnvironmentComponent? c,
    WeatherComponent? weather,
    Outdoors3D outdoors,
    double alpha,
  ) {
    final look = outdoors.weather;
    final cover = math.max(c?.clouds ?? 0, look.cloudCover);
    env.clouds
      ..cover = cover
      ..wisps = math.max(c?.wisps ?? 0, look.wisps)
      ..density = weather == null ? 1 : look.cloudDensity
      ..height = c?.cloudHeight ?? 1500
      ..x = outdoors.cloudsX
      ..z = outdoors.cloudsZ
      ..shadows =
          (c?.cloudShadows ?? 0.65) +
          (1 - (c?.cloudShadows ?? 0.65)) * 0.85 * cover * cover * cover;
    final own = c?.wind ?? 0.15, ownWay = c?.windDirection ?? 0;
    final blows = weather == null ? own : look.wind;
    final way = weather?.windDirection ?? ownWay;
    env.wind
      ..x = math.cos(way) * blows
      ..z = math.sin(way) * blows
      ..gusts = weather == null ? 0.6 : look.gusts
      ..time = outdoors.secondsAt(alpha);
    env.precipitation
      ..amount =
          math.max(look.rain, look.snow) * (weather?.rainRate ?? 1).clamp(0, 1)
      ..snow = look.snow > look.rain;
    env
      ..wetness = math.max(c?.wetness ?? 0, outdoors.wetness)
      ..puddles = math.max(c?.puddles ?? 0, outdoors.puddles);
  }

  void _writeSky(TimeOfDayComponent time, AtmosphereSettings air) {
    time
      ..sunInto(_sun)
      ..moonInto(_moon);
    final light = math.max(time.sunIntensity, 0.0);
    final lit = SunPath.moonLit(time.moonPhase);
    final night = math.max(time.nightBrightness, 0.0);
    air
      ..sun.setFrom(_sun)
      ..sunLight = (light, light, light)
      ..moon.setFrom(_moon)
      ..moonSize = 0.022
      // Its light in the sky fades into the day by itself.
      ..moonLight = (0.012 * lit * night, 0.014 * lit * night, 0.02 * lit * night)
      ..night = (0.0011 * night, 0.0015 * night, 0.0028 * night);
    SunPath.stars(
      time.hour,
      air.starTurn,
      latitude: time.latitude,
      north: time.north,
    );
  }

  /// The one light with shadows: the sun, or by night the moon. Faint where
  /// one gives way to the other, as its shadows turn.
  void _writeSun(
    TimeOfDayComponent time,
    Directional3DLight out,
    AtmosphereTables? tables,
    Environment env,
  ) {
    final light = math.max(time.sunIntensity, 0.0);
    final up = math.max(-_sun.y, 0.0);
    final (double r, double g, double b) = tables == null
        ? (light * math.sqrt(up), light * up, light * up * 0.9)
        : env.atmosphere.lightOf(tables, _sun, (light, light, light));
    final bySun = math.max(r, math.max(g, b));
    final moonUp = math.max(-_moon.y, 0.0);
    final byMoon =
        time.moonIntensity *
        SunPath.moonLit(time.moonPhase) *
        math.min(moonUp * 5, 1.0);
    final most = math.max(bySun, byMoon);
    out.enabled = most > 1e-4;
    if (!out.enabled) return;
    final share = ((bySun - byMoon).abs() / most * 2).clamp(0.0, 1.0);
    if (bySun >= byMoon) {
      out
        ..color = (r / bySun, g / bySun, b / bySun)
        ..intensity = bySun * share;
      out.direction.setValues(-_sun.x, -_sun.y, -_sun.z);
    } else {
      out
        ..color = (0.62, 0.76, 1)
        ..intensity = byMoon * share;
      out.direction.setValues(-_moon.x, -_moon.y, -_moon.z);
    }
  }

  SkyLight _skyLight(
    Environment env,
    AtmosphereTables tables,
    EnvironmentComponent? c,
  ) => env.atmosphere.skyLight(tables, env.clouds);

  /// The sky's colours above and at eye level, worked out again when what
  /// they come from has changed: for fog, the ambient light, and the
  /// gradient a device without HDR draws.
  void _readSky(
    Environment env,
    AtmosphereTables tables,
    EnvironmentComponent? c,
  ) {
    final air = env.atmosphere, clouds = env.clouds;
    _reading
      ..[0] = air.sun.x
      ..[1] = air.sun.y
      ..[2] = air.sun.z
      ..[3] = air.moon.x
      ..[4] = air.moon.y
      ..[5] = air.sunLight.$1
      ..[6] = air.moonLight.$1
      ..[7] = air.night.$1
      ..[8] = clouds.cover
      ..[9] = clouds.density
      ..[10] = tables.haze
      ..[11] = air.moon.z;
    var same = true;
    for (var i = 0; i < 12; i++) {
      if (!((_reading[i] - _readFor[i]).abs() < 1e-4)) {
        same = false;
        break;
      }
    }
    if (!same) {
      _readFor.setAll(0, _reading);
      final light = _skyLight(env, tables, c);
      _above = _look(tables, light, 0, -1, 0);
      // Level, across from the sun and away from it.
      final flat = math.sqrt(air.sun.x * air.sun.x + air.sun.z * air.sun.z);
      final x = flat < 1e-3 ? 1.0 : air.sun.x / flat;
      final z = flat < 1e-3 ? 0.0 : air.sun.z / flat;
      final side = _look(tables, light, -z, -0.05, x);
      final back = _look(tables, light, -x, -0.05, -z);
      _level = (
        (side.$1 + back.$1) / 2,
        (side.$2 + back.$2) / 2,
        (side.$3 + back.$3) / 2,
      );
    }
    final (r, g, b) = _level;
    env
      ..zenith = _above
      ..horizon = _level
      ..ground = (r * 0.3, g * 0.3, b * 0.3)
      ..ambientSky = (
        (_above.$1 + r) / 2,
        (_above.$2 + g) / 2,
        (_above.$3 + b) / 2,
      )
      ..ambientGround = (r * 0.25, g * 0.24, b * 0.22);
  }

  (double, double, double) _look(
    AtmosphereTables tables,
    SkyLight light,
    double x,
    double y,
    double z,
  ) {
    final n = 1 / math.sqrt(x * x + y * y + z * z);
    tables.skyInto(x * n, y * n, z * n, light, _seen);
    return (_seen[0], _seen[1], _seen[2]);
  }

  static double _bright((double, double, double) c) =>
      c.$1 * 0.21 + c.$2 * 0.72 + c.$3 * 0.07;

  void _writeMap(Environment env, AtmosphereTables tables, bool wanted) {
    if (!wanted) {
      if (_own) {
        _own = false;
        _asked++;
        env.map = null;
      }
      env.mapBrightness = 1;
      return;
    }
    final air = env.atmosphere, clouds = env.clouds;
    final light = _bright(_above) + _bright(_level);
    final stale =
        !_own ||
        env.map == null ||
        _builtSun.dot(air.sun) < _turned ||
        (air.moonLight.$1 > 0 && _builtMoon.dot(air.moon) < _turned) ||
        (_builtCover - clouds.cover).abs() > 0.04 ||
        (_builtDensity - clouds.density).abs() > 0.15 ||
        _builtHaze != tables.haze ||
        _builtSunLight != air.sunLight.$1 ||
        (_builtNight - air.night.$1).abs() > 1e-6;
    if (stale && !_building) _build(env, tables, light);
    // Between two of them the last is dimmed or brightened.
    env.mapBrightness = _own && _builtLight > 1e-9
        ? (light / _builtLight).clamp(0.05, 20.0)
        : 1;
  }

  void _build(Environment env, AtmosphereTables tables, double light) {
    _building = true;
    final air = env.atmosphere, clouds = env.clouds;
    final asked = ++_asked;
    final sky = _skyLight(env, tables, null);
    final sun = Vector3.copy(air.sun), moon = Vector3.copy(air.moon);
    final cover = clouds.cover, density = clouds.density;
    final night = air.night.$1, sunLight = air.sunLight.$1;
    unawaited(
      AtmosphereTables.environment(tables, sky, size: kIsWeb ? 16 : 32).then(
        (data) {
          _building = false;
          if (_disposed || asked != _asked) return;
          env.map = GpuEnvironmentMap.upload(renderer.device, data);
          _own = true;
          _builtSun.setFrom(sun);
          _builtMoon.setFrom(moon);
          _builtCover = cover;
          _builtDensity = density;
          _builtHaze = tables.haze;
          _builtNight = night;
          _builtSunLight = sunLight;
          _builtLight = light;
        },
        onError: (Object _) => _building = false,
      ),
    );
  }

  void _writeFog(
    Environment env,
    EnvironmentComponent? c,
    double weather,
    Render3DScene scene,
  ) {
    env
      ..fogThinning = c == null || c.fogHeight <= 0 ? 0 : 1 / c.fogHeight
      ..fogBase = (c?.fogBase ?? 0) - scene.origin.y
      ..fogSun = c != null && c.fogSun > 0 ? c.fogSun : (weather > 0 ? 0.6 : 0);
    if (weather > 0) {
      // The weather's is all round, whatever the scene's own starts at.
      final own = env.fogDensity;
      if (own < weather) env.fogStart = 0;
      env.fogDensity = own + weather;
    }
    if (env.fogDensity > 0 && env.atmosphere.enabled && _readFor[1].isFinite) {
      env.fogColor = _level;
    }
  }
}
