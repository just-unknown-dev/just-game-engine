import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:just_graphics_engine/renderer.dart'
    show WaterSurface, WaterWave;
import 'package:meta/meta.dart' show internal;

import '../../../ecs/ecs.dart';
import '../lighting/environment_component.dart';
import '../lighting/light_3d_component.dart';
import 'sun_path.dart';
import 'weather_look.dart';

/// The time of day, and what follows it: the sun's and the moon's way over
/// the sky and their light, the sky itself (blue, red, dark with stars),
/// the light from all round, and lights that shine by night
/// ([Light3DComponent.byNight]). The first enabled one in a world is used.
///
/// The scene's sun is this one's while there is one: a directional
/// [Light3DComponent] waits, as it was authored. The sky is that of
/// [EnvironmentComponent.atmosphere], asked for or not, unless the
/// environment has a skybox.
class TimeOfDayComponent extends Component {
  /// A time of day; the defaults are a midsummer morning that stands still.
  TimeOfDayComponent({
    this.hour = 10,
    this.dayMinutes = 0,
    this.day = 172,
    this.latitude = 40,
    this.north = 0,
    this.sunIntensity = 4,
    this.moonPhase = 0.5,
    this.moonIntensity = 0.2,
    this.nightBrightness = 4,
  });

  /// The hour, 0..24, noon at 12. Moves on by itself with [dayMinutes].
  double hour;

  /// How many minutes a whole day takes; 0: time stands still.
  double dayMinutes;

  /// The day of the year, 1..365: how high the sun gets.
  double day;

  /// How far north, degrees (south below 0).
  double latitude;

  /// Which way north is, radians: 0 along +Z, a quarter turn along +X.
  double north;

  /// The sun's brightness above the air; what is left of it by the time it
  /// is down here depends on its height.
  double sunIntensity;

  /// The moon's: 0 new, 0.5 full, 1 new again. A day a [day] when time
  /// moves.
  double moonPhase;

  /// How bright the full moon lights the ground.
  double moonIntensity;

  /// How much brighter than true a night without lights is: 1 is as dark
  /// as it gets.
  double nightBrightness;

  /// The way to the sun now (+Y is down), into [out].
  void sunInto(Vector3 out) =>
      SunPath.sun(hour, out, latitude: latitude, day: day, north: north);

  /// The way to the moon now, into [out].
  void moonInto(Vector3 out) => SunPath.moon(
    hour,
    out,
    phase: moonPhase,
    latitude: latitude,
    day: day,
    north: north,
  );
}

/// The weather, and what follows it: clouds and their shadows, fog, wind,
/// rain and snow, wet ground and puddles, lightning. The first enabled one
/// in a world is used. Changing [kind] turns one weather into the other
/// over [change] seconds.
///
/// Its fog, clouds and wind are over and above the environment's own.
class WeatherComponent extends Component {
  /// A weather; the default is a clear day that stays.
  WeatherComponent({
    this.kind = WeatherKind.clear,
    this.change = 20,
    this.automatic = false,
    this.changeEvery = 4,
    this.windDirection = 0,
    this.rainRate = 1,
    this.thunderSound = '',
    this.seed = 1,
    this.look,
  });

  /// The weather asked for.
  WeatherKind kind;

  /// How many seconds one weather takes to turn into another.
  double change;

  /// Whether [kind] changes by itself, to a likely next one.
  bool automatic;

  /// About how many minutes one stays, [automatic].
  double changeEvery;

  /// The way the wind blows, radians: 0 along +X, a quarter turn along +Z.
  double windDirection;

  /// How much of the drops is drawn, 0..1: less where it costs too much.
  double rainRate;

  /// What is heard when lightning strikes, as late as it is far; empty for
  /// nothing. [LightningEvent] is fired either way.
  String thunderSound;

  /// What [automatic] weather and lightning are drawn from.
  int seed;

  /// A weather of the game's own, in place of [kind]'s. Set from code: it
  /// is not saved with a scene.
  WeatherLook? look;
}

/// What the volume of an entity's sound follows.
enum WeatherSoundOf {
  /// How heavily it rains.
  rain,

  /// How strong the wind is.
  wind,

  /// Day: birds, traffic.
  day,

  /// Night: crickets.
  night,
}

/// Lets the weather set how loud the `AudioSourceComponent` on the same
/// entity is (make it loop): rain when it rains, crickets by night.
class WeatherSoundComponent extends Component {
  /// A sound that follows [of], as loud as [volume].
  WeatherSoundComponent({this.of = WeatherSoundOf.rain, this.volume = 1});

  /// What it follows.
  WeatherSoundOf of;

  /// Its volume at the loudest.
  double volume;
}

/// Water, its level at rest the entity's: a sea to the horizon, or a
/// rectangle turned with the entity (a lake, a pool). It mirrors the sky
/// and the lights, shows its bed where it is shallow, and foams along the
/// shore. [heightAt] says how high its waves are, for what floats.
class Water3DComponent extends Component {
  /// Water; the default is a sea with a breeze over it.
  Water3DComponent({
    this.width = 0,
    this.depth = 0,
    this.waves = 0.35,
    this.waveLength = 18,
    this.waveDirection = 0,
    this.choppiness = 0.6,
    this.windWaves = true,
    this.speed = 1,
    this.color = const Color(0xFF1A4249),
    this.clarity = 5,
    this.foam = 0.8,
    this.shore = 0.5,
    this.ripples = 0.45,
    this.roughness = 0.08,
    this.visible = true,
  });

  /// Its size along the entity's x, metres; 0 for a sea without end.
  double width;

  /// Its size along the entity's z, metres; 0 for a sea without end.
  double depth;

  /// How high its waves are, 0 (flat) to 1 (a storm).
  double waves;

  /// The longest wave, metres from crest to crest.
  double waveLength;

  /// The way they go, radians: 0 along +X, a quarter turn along +Z.
  double waveDirection;

  /// How sharp the crests are, 0..1.
  double choppiness;

  /// Whether a [WeatherComponent]'s wind makes them higher.
  bool windWaves;

  /// How fast they go.
  double speed;

  /// Its own colour.
  Color color;

  /// How many metres you see into it.
  double clarity;

  /// How much foam there is, 0..1.
  double foam;

  /// How deep it is where the shore's foam ends, metres.
  double shore;

  /// How strong the ripples on it are, 0..1.
  double ripples;

  /// How rough its mirror is, 0..1.
  double roughness;

  /// Whether it is drawn.
  bool visible;

  /// What is drawn and asked, where the entity last was.
  @internal
  final WaterSurface surface = WaterSurface(waves: const []);

  /// The time its waves are at, before the last step and after it.
  @internal
  double before = 0, now = 0;

  (double, double, double, double)? _wavesFor;

  /// Makes [surface]'s waves what they are in a wind of [wind].
  @internal
  void raise(double wind) {
    // In twentieths: waves are made again only when they differ.
    final strength =
        ((waves + (windWaves ? wind * 0.6 : 0)).clamp(0.0, 1.0) * 200).round() /
        200;
    final wanted = (strength, waveDirection, waveLength, choppiness);
    if (wanted == _wavesFor) return;
    _wavesFor = wanted;
    surface.waves = strength <= 0
        ? const []
        : WaterWave.ofWind(
            strength: strength,
            direction: waveDirection,
            length: math.max(waveLength, 0.5),
            choppiness: choppiness.clamp(0.0, 1.0),
          );
  }

  /// The height (world y; +Y is down) of the surface at ([x], [z]) as of
  /// the last step, and the way off it into [normal].
  double heightAt(double x, double z, {Vector3? normal}) {
    final drawn = surface.time;
    surface.time = now;
    final y = normal == null
        ? surface.heightAt(x, z)
        : surface.surfaceAt(x, z, normal);
    surface.time = drawn;
    return y;
  }

  /// Whether ([x], [z]) lies in it.
  bool covers(double x, double z) => surface.covers(x, z);
}

/// Has a model or shape lean with the wind, its foot (the entity's origin)
/// still: trees, grass, flags on a pole. Its shadow leans too; its collider
/// does not.
class Sway3DComponent extends Component {
  /// Leaning by [amount].
  Sway3DComponent({this.amount = 0.1});

  /// How many metres each metre of its height leans in a storm: a tree
  /// 0.05, tall grass 0.4.
  double amount;
}

/// Grass over a rectangle of ground round the entity, drawn near the camera
/// only: blades thin out with distance. On level ground at the entity's
/// height, or on what [ground] says.
class Grass3DComponent extends Component {
  /// Grass over [width] by [depth] metres.
  Grass3DComponent({
    this.width = 40,
    this.depth = 40,
    this.density = 5,
    this.height = 0.35,
    this.unevenness = 0.4,
    this.reach = 45,
    this.color = const Color(0xFF3E5A22),
    this.tipColor = const Color(0xFF8FA84A),
    this.sway = 0.45,
    this.seed = 1,
    this.visible = true,
  });

  /// Its size along the entity's x, metres.
  double width;

  /// Its size along the entity's z, metres.
  double depth;

  /// How many tufts stand on a square metre.
  double density;

  /// How high the blades are, metres.
  double height;

  /// How much they differ, 0..1.
  double unevenness;

  /// How far from the camera the last are drawn, metres.
  double reach;

  /// Their colour at the foot.
  Color color;

  /// Their colour at the tip.
  Color tipColor;

  /// How far they lean in the wind, as [Sway3DComponent.amount].
  double sway;

  /// Where they stand is drawn from this.
  int seed;

  /// Whether it is drawn.
  bool visible;

  double? Function(double x, double z)? _ground;
  int _revision = 0;

  /// The ground's height (world y; +Y is down) at a place in the world, or
  /// null where no grass grows (a road, a house). Null for level ground.
  /// Set from code (a terrain): it is not saved with a scene.
  double? Function(double x, double z)? get ground => _ground;
  set ground(double? Function(double x, double z)? value) {
    if (value == _ground) return;
    _ground = value;
    _revision++;
  }

  /// Has the grass stand anew: [ground] now says something else.
  void groundChanged() => _revision++;

  /// Moves on when it must stand anew.
  @internal
  int get revision => _revision;
}
