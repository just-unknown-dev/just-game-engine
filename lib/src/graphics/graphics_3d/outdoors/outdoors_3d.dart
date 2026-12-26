import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Matrix4, Vector3;

import '../../../audio/audio.dart';
import '../../../ecs/ecs.dart';
import 'outdoor_components.dart';
import 'weather_look.dart';

/// Lightning has struck, [distance] metres off. Its thunder is heard
/// [delay] seconds later.
final class LightningEvent extends GameEvent {
  /// Lightning [distance] metres off.
  LightningEvent(this.distance);

  /// How far off, metres.
  final double distance;

  /// Seconds until it is heard.
  double get delay => distance / 343;
}

/// How the world outdoors is now: what the time of day and the weather have
/// come to. `Graphics3D` makes it, a system moves it each step, and the
/// renderer draws from it. On the world's context, as `context.outdoors3D`.
final class Outdoors3D {
  /// Nothing yet: no weather, midday.
  Outdoors3D();

  /// The weather now, one turning into another mixed.
  final WeatherLook weather = WeatherLook(
    cloudCover: 0,
    wisps: 0,
    fog: 0,
    wind: 0,
  );

  /// Whether a `WeatherComponent` is in the world.
  bool get hasWeather => _weather != null;

  /// How wet the ground is now, 0..1.
  double wetness = 0;

  /// The share of level ground under puddles now, 0..1.
  double puddles = 0;

  /// How bright a flash of lightning is now, 0..1.
  double flash = 0;

  /// How much of a night it is, 0 by day to 1.
  double night = 0;

  /// Seconds since the world began, moved with its steps.
  double seconds = 0;

  double _before = 0;
  final Vector3 _toSun = Vector3.zero();

  /// Seconds, [alpha] (0..1) of the way through the last step.
  double secondsAt(double alpha) => _before + (seconds - _before) * alpha;

  /// Where the wind has carried the clouds, metres.
  double cloudsX = 0, cloudsZ = 0;

  WeatherComponent? _weather;
  WeatherKind? _kind;
  WeatherLook? _look;
  final WeatherLook _from = WeatherLook();
  double _turned = 1;
  double _stays = 0;
  math.Random _random = math.Random(1);
  final List<(double, double)> _thunder = [];
  double _strikeIn = double.infinity;
  double _flashLeft = 0;

  /// The height (world y; +Y is down) of the water at ([x], [z]) in
  /// [world], the highest where several meet, or null where there is none:
  /// for what swims and floats. The way off it goes into [normal].
  double? waterHeightAt(World world, double x, double z, {Vector3? normal}) {
    Water3DComponent? top;
    double? y;
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Water3DComponent,
    ])) {
      final waters = archetype.getColumn(Water3DComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final water = waters[row] as Water3DComponent;
        if (!archetype.entityAt(row).isActiveInHierarchy) continue;
        if (!water.covers(x, z)) continue;
        final at = water.heightAt(x, z);
        if (y == null || at < y) {
          y = at;
          top = water;
        }
      }
    }
    if (normal != null) top?.heightAt(x, z, normal: normal);
    return y;
  }

  /// Has the weather be what [component] asks for now, with no turning into
  /// it (a level begun in the rain, a cutscene): wet ground too.
  void settle(WeatherComponent component) {
    _weather = component;
    _kind = component.kind;
    _look = component.look;
    weather.copyFrom(component.look ?? WeatherLook.of(component.kind));
    _turned = 1;
    wetness = weather.wetness;
    puddles = weather.puddles;
    _strikeIn = double.infinity;
    _random = math.Random(component.seed);
    _stays = _next(component);
  }

  double _next(WeatherComponent c) =>
      math.max(c.changeEvery, 0.05) * 60 * (0.6 + 0.8 * _random.nextDouble());

  /// Moves on by [dt] seconds in [world]; [thunder] plays a sound at a
  /// volume.
  void step(
    World world,
    double dt, {
    void Function(String sound, double volume)? thunder,
  }) {
    _before = seconds;
    seconds += dt;
    _stepTime(world, dt);
    _stepWeather(world, dt, thunder);
    _stepWater(world);
  }

  /// Shows [world] as it stands, [dt] seconds on, for an editor whose level
  /// is not running: the weather is what its component asks for at once, the
  /// wind, the clouds, the rain and the water move, and nothing a scene
  /// saves does — the hour stays, and automatic weather too.
  void showAtRest(World world, double dt) {
    _before = seconds += dt;
    final c = firstOf<WeatherComponent>(world);
    if (c == null) {
      _noWeather();
    } else {
      if (!identical(c, _weather) ||
          c.kind != _kind ||
          !identical(c.look, _look) ||
          _turned < 1) {
        settle(c);
      }
      _blow(c, dt);
    }
    flash = 0;
    _thunder.clear();
    _stepWater(world);
  }

  void _blow(WeatherComponent c, double dt) {
    final wind = weather.wind * 22;
    cloudsX += math.cos(c.windDirection) * wind * dt;
    cloudsZ += math.sin(c.windDirection) * wind * dt;
  }

  void _noWeather() {
    if (_weather == null) return;
    // Taken away: as if there had been none.
    _weather = null;
    weather.copyFrom(WeatherLook(cloudCover: 0, wisps: 0, fog: 0, wind: 0));
    wetness = puddles = flash = 0;
    _thunder.clear();
  }

  /// How much of a night it is when the sun is [up] (its height's sine).
  static double nightOf(double up) {
    final t = ((0.07 - up) / 0.13).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  void _stepTime(World world, double dt) {
    final time = firstOf<TimeOfDayComponent>(world);
    if (time == null) return;
    time.sunInto(_toSun);
    night = nightOf(-_toSun.y);
    if (time.dayMinutes <= 0) return;
    final days = dt / (time.dayMinutes * 60);
    time.hour += days * 24;
    if (time.hour >= 24) {
      time.hour -= 24;
      time.day = time.day >= 365 ? 1 : time.day + 1;
    }
    time.moonPhase = (time.moonPhase + days / 29.5) % 1;
  }

  void _stepWeather(
    World world,
    double dt,
    void Function(String sound, double volume)? thunder,
  ) {
    final c = firstOf<WeatherComponent>(world);
    if (c == null) return _noWeather();
    if (!identical(c, _weather)) settle(c);
    if (c.automatic) {
      _stays -= dt;
      if (_stays <= 0) {
        c.kind = _likelyAfter(c.kind, _random.nextDouble());
        _stays = _next(c);
      }
    }
    if (c.kind != _kind || !identical(c.look, _look)) {
      _kind = c.kind;
      _look = c.look;
      _from.copyFrom(weather);
      _turned = 0;
    }
    if (_turned < 1) {
      _turned = c.change <= 0 ? 1 : math.min(1, _turned + dt / c.change);
      final t = _turned * _turned * (3 - 2 * _turned);
      weather.lerp(_from, c.look ?? WeatherLook.of(c.kind), t);
    } else if (c.look != null) {
      weather.copyFrom(c.look!);
    }
    // Ground wets in half a minute and dries in some; puddles fill later
    // and stand longer.
    wetness = _toward(wetness, weather.wetness, dt, 25, 110);
    puddles = _toward(puddles, weather.puddles, dt, 80, 220);
    _blow(c, dt);
    _stepLightning(world, c, dt, thunder);
  }

  static double _toward(
    double now,
    double wanted,
    double dt,
    double rise,
    double fall,
  ) => now < wanted
      ? math.min(wanted, now + dt / rise)
      : math.max(wanted, now - dt / fall);

  void _stepLightning(
    World world,
    WeatherComponent c,
    double dt,
    void Function(String sound, double volume)? thunder,
  ) {
    if (weather.lightning <= 0.05) {
      _strikeIn = double.infinity;
    } else {
      if (_strikeIn == double.infinity) {
        _strikeIn = 60 / weather.lightning * _random.nextDouble();
      }
      _strikeIn -= dt;
      if (_strikeIn <= 0) {
        _strikeIn = 60 / weather.lightning * (0.3 + 1.4 * _random.nextDouble());
        final strike = LightningEvent(300 + 3200 * _random.nextDouble());
        _flashLeft = 0.45;
        _thunder.add((strike.delay, strike.distance));
        world.events.fire(strike);
      }
    }
    if (_flashLeft > 0) {
      _flashLeft -= dt;
      // Two or three strokes, one dying away after the other.
      final t = 0.45 - _flashLeft;
      final stroke = t % 0.15;
      flash = _flashLeft <= 0
          ? 0
          : math.exp(-math.max(stroke - 0.02, 0) * 22) * (1 - t / 0.45 * 0.6);
    } else {
      flash = 0;
    }
    for (var i = _thunder.length - 1; i >= 0; i--) {
      final (left, distance) = _thunder[i];
      if (left > dt) {
        _thunder[i] = (left - dt, distance);
        continue;
      }
      _thunder.removeAt(i);
      if (c.thunderSound.isNotEmpty) {
        thunder?.call(c.thunderSound, (1.1 - distance / 4000).clamp(0.15, 1));
      }
    }
  }

  static WeatherKind _likelyAfter(WeatherKind kind, double chance) {
    WeatherKind of(List<(WeatherKind, double)> next) {
      var left = chance;
      for (final (k, share) in next) {
        if (left < share) return k;
        left -= share;
      }
      return next.last.$1;
    }

    return switch (kind) {
      WeatherKind.clear => of([
        (WeatherKind.cloudy, 0.8),
        (WeatherKind.fog, 0.2),
      ]),
      WeatherKind.cloudy => of([
        (WeatherKind.clear, 0.5),
        (WeatherKind.overcast, 0.5),
      ]),
      WeatherKind.overcast => of([
        (WeatherKind.rain, 0.6),
        (WeatherKind.cloudy, 0.4),
      ]),
      WeatherKind.fog => WeatherKind.clear,
      WeatherKind.rain => of([
        (WeatherKind.storm, 0.3),
        (WeatherKind.overcast, 0.4),
        (WeatherKind.cloudy, 0.3),
      ]),
      WeatherKind.storm => WeatherKind.rain,
      WeatherKind.snow => WeatherKind.overcast,
    };
  }

  void _stepWater(World world) {
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Water3DComponent,
    ])) {
      final waters = archetype.getColumn(Water3DComponent)!;
      final transforms = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final water = waters[row] as Water3DComponent;
        water
          ..before = _before
          ..now = seconds;
        place(water, transforms[row] as TransformComponent);
      }
    }
  }

  final Matrix4 _matrix = Matrix4.identity();

  /// Puts [water]'s surface where its entity is, with its waves now.
  void place(Water3DComponent water, TransformComponent transform) {
    transform.localToWorldInto(_matrix);
    final m = _matrix.storage;
    final surface = water.surface
      ..width = water.width
      ..depth = water.depth
      ..speed = water.speed
      ..turn = math.atan2(m[2], m[0]);
    surface.centre.setValues(m[12], m[13], m[14]);
    water.raise(weather.wind);
  }

  /// The first enabled [T] in [world].
  static T? firstOf<T extends Component>(World world) {
    for (final archetype in world.queryArchetypes([T])) {
      final column = archetype.getColumn(T)!;
      for (var row = 0; row < archetype.length; row++) {
        if (archetype.entityAt(row).isActiveInHierarchy) {
          return column[row] as T;
        }
      }
    }
    return null;
  }
}

/// Moves the time of day, the weather and the water on, a step at a time,
/// and sets how loud the sounds are that follow them. `Graphics3D` adds it.
class Outdoors3DSystem extends System {
  /// Moves [outdoors].
  Outdoors3DSystem(this.outdoors);

  /// What it moves.
  final Outdoors3D outdoors;

  @override
  int get priority => SystemPriorities.outdoors;

  @override
  List<Type> get requiredComponents => const [];

  @override
  void update(double deltaTime) {
    outdoors.step(
      world,
      deltaTime,
      thunder: (sound, volume) => world.getSystem<AudioSystem>()?.playOneShot(
        sound,
        volume: volume,
        channel: AudioChannel.ambient,
      ),
    );
    for (final archetype in world.queryArchetypes(const [
      WeatherSoundComponent,
      AudioSourceComponent,
    ])) {
      final follows = archetype.getColumn(WeatherSoundComponent)!;
      final sources = archetype.getColumn(AudioSourceComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final c = follows[row] as WeatherSoundComponent;
        (sources[row] as AudioSourceComponent).volume =
            (c.volume *
                    switch (c.of) {
                      WeatherSoundOf.rain => math.sqrt(outdoors.weather.rain),
                      WeatherSoundOf.wind => outdoors.weather.wind,
                      WeatherSoundOf.day => 1 - outdoors.night,
                      WeatherSoundOf.night => outdoors.night,
                    })
                .clamp(0.0, 1.0);
      }
    }
  }
}

/// The world outdoors, on its engine's [EngineContext].
extension ContextOutdoors3D on EngineContext {
  /// The time of day and the weather as they are now; null without
  /// `Graphics3D`.
  Outdoors3D? get outdoors3D => slot(_key, _Held.new).outdoors;

  set outdoors3D(Outdoors3D? value) => slot(_key, _Held.new).outdoors = value;
}

final class _Held {
  Outdoors3D? outdoors;
}

final Object _key = Object();
