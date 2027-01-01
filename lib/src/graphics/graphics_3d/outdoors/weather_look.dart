import 'dart:math' as math;

/// The weathers a `WeatherComponent` can be asked for.
enum WeatherKind {
  /// A few small clouds.
  clear,

  /// Half the sky under clouds.
  cloudy,

  /// No sun through the clouds.
  overcast,

  /// Thick fog, hardly a wind.
  fog,

  /// Steady rain; the ground gets wet, then puddles.
  rain,

  /// Heavy rain, strong wind, lightning.
  storm,

  /// Falling snow.
  snow,
}

/// What a weather is made of. One of [of]'s, or a game's own; two of them
/// mix ([lerp]) as one turns into the other.
final class WeatherLook {
  /// A look; the defaults are a clear day's.
  WeatherLook({
    this.cloudCover = 0.16,
    this.wisps = 0.25,
    this.cloudDensity = 0.9,
    this.fog = 0.0002,
    this.wind = 0.12,
    this.gusts = 0.5,
    this.rain = 0,
    this.snow = 0,
    this.wetness = 0,
    this.puddles = 0,
    this.lightning = 0,
  });

  /// What [kind] is made of, a new one each call.
  factory WeatherLook.of(WeatherKind kind) => switch (kind) {
    WeatherKind.clear => WeatherLook(),
    WeatherKind.cloudy => WeatherLook(
      cloudCover: 0.5,
      wisps: 0.35,
      cloudDensity: 1.1,
      fog: 0.0004,
      wind: 0.25,
      gusts: 0.6,
    ),
    WeatherKind.overcast => WeatherLook(
      cloudCover: 0.95,
      wisps: 0.4,
      cloudDensity: 1.6,
      fog: 0.001,
      wind: 0.3,
      gusts: 0.6,
    ),
    WeatherKind.fog => WeatherLook(
      cloudCover: 0.7,
      wisps: 0.3,
      cloudDensity: 1.2,
      fog: 0.022,
      wind: 0.04,
      gusts: 0.3,
      wetness: 0.25,
    ),
    WeatherKind.rain => WeatherLook(
      cloudCover: 1,
      wisps: 0.5,
      cloudDensity: 2,
      fog: 0.003,
      wind: 0.4,
      gusts: 0.7,
      rain: 0.6,
      wetness: 1,
      puddles: 0.4,
    ),
    WeatherKind.storm => WeatherLook(
      cloudCover: 1,
      wisps: 0.6,
      cloudDensity: 3,
      fog: 0.005,
      wind: 0.95,
      gusts: 0.8,
      rain: 1,
      wetness: 1,
      puddles: 0.6,
      lightning: 5,
    ),
    WeatherKind.snow => WeatherLook(
      cloudCover: 0.95,
      wisps: 0.4,
      cloudDensity: 1.4,
      fog: 0.006,
      wind: 0.18,
      gusts: 0.5,
      snow: 0.8,
      wetness: 0.2,
    ),
  };

  /// The share of the sky clouds cover, 0..1.
  double cloudCover;

  /// The share high wisps cover, 0..1.
  double wisps;

  /// How thick the clouds are: 1 white, 3 a storm's.
  double cloudDensity;

  /// How thick the fog is, per metre.
  double fog;

  /// How strong the wind is: 0.2 a breeze, 1 a storm.
  double wind;

  /// How much the wind comes and goes, 0..1.
  double gusts;

  /// How heavily it rains, 0..1.
  double rain;

  /// How heavily it snows, 0..1.
  double snow;

  /// How wet the ground gets in time, 0..1.
  double wetness;

  /// The share of level ground that ends up under puddles, 0..1.
  double puddles;

  /// How many times a minute lightning strikes.
  double lightning;

  /// Becomes a copy of [other].
  void copyFrom(WeatherLook other) => lerp(other, other, 1);

  /// Becomes the mix of [from] and [to], [share] (0..1) of the way.
  void lerp(WeatherLook from, WeatherLook to, double share) {
    final t = share.clamp(0.0, 1.0);
    double mix(double a, double b) => a + (b - a) * t;
    cloudCover = mix(from.cloudCover, to.cloudCover);
    wisps = mix(from.wisps, to.wisps);
    cloudDensity = mix(from.cloudDensity, to.cloudDensity);
    // Fog is seen by its thickness's order: 0.0002 to 0.02 passes 0.002
    // half way.
    fog = math.exp(
      mix(math.log(math.max(from.fog, 1e-5)), math.log(math.max(to.fog, 1e-5))),
    );
    wind = mix(from.wind, to.wind);
    gusts = mix(from.gusts, to.gusts);
    // The clouds gather before it falls, and it has stopped before they go.
    final falling = to.rain + to.snow > from.rain + from.snow
        ? ((t - 0.45) / 0.55).clamp(0.0, 1.0)
        : (t / 0.55).clamp(0.0, 1.0);
    rain = from.rain + (to.rain - from.rain) * falling;
    snow = from.snow + (to.snow - from.snow) * falling;
    wetness = from.wetness + (to.wetness - from.wetness) * falling;
    puddles = from.puddles + (to.puddles - from.puddles) * falling;
    lightning = from.lightning + (to.lightning - from.lightning) * falling;
  }
}
