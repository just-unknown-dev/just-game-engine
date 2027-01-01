import 'dart:math' as math;

import 'package:just_dart/just_dart.dart' show Quaternion, Vector3;

/// Where the sun, the moon and the stars stand at a time and place. +Y is
/// down; with [north] 0 the engine's +Z is north and +X east.
abstract final class SunPath {
  /// The way to the sun at [hour] (0..24, noon at 12) of day [day] of the
  /// year (1..365) at [latitude] (degrees, south below 0), into [out].
  static void sun(
    double hour,
    Vector3 out, {
    double latitude = 40,
    double day = 172,
    double north = 0,
  }) => _toward(
    (hour - 12) / 24 * 2 * math.pi,
    _tilt(day),
    latitude * math.pi / 180,
    north,
    out,
  );

  /// The way to the moon, [phase] of its round behind the sun: 0 new, 0.5
  /// full, opposite the sun.
  static void moon(
    double hour,
    Vector3 out, {
    double phase = 0.5,
    double latitude = 40,
    double day = 172,
    double north = 0,
  }) => _toward(
    (hour - 12) / 24 * 2 * math.pi - phase * 2 * math.pi,
    _tilt(day) * math.cos(phase * 2 * math.pi),
    latitude * math.pi / 180,
    north,
    out,
  );

  /// How the stars have turned about the pole at [hour], into [out].
  static void stars(
    double hour,
    Quaternion out, {
    double latitude = 40,
    double north = 0,
  }) {
    final phi = latitude * math.pi / 180;
    final half = -hour / 24 * math.pi;
    final s = math.sin(half), flat = math.cos(phi);
    out
      ..x = flat * math.sin(north) * s
      ..y = -math.sin(phi) * s
      ..z = flat * math.cos(north) * s
      ..w = math.cos(half);
  }

  /// When the sun rises and sets on day [day] of the year at [latitude], in
  /// hours; null where it does neither that day (a polar day or night).
  static ({double rise, double set})? daylight({
    double latitude = 40,
    double day = 172,
  }) {
    final c = -math.tan(latitude * math.pi / 180) * math.tan(_tilt(day));
    if (c.abs() >= 1) return null;
    final half = math.acos(c) * 12 / math.pi;
    return (rise: 12 - half, set: 12 + half);
  }

  /// How much of the moon's face is lit, 0..1.
  static double moonLit(double phase) =>
      (1 - math.cos(phase * 2 * math.pi)) / 2;

  // How far over the equator the sun stands.
  static double _tilt(double day) =>
      23.44 * math.pi / 180 * math.sin(2 * math.pi * (284 + day) / 365);

  static void _toward(
    double turn,
    double tilt,
    double latitude,
    double north,
    Vector3 out,
  ) {
    final sinLat = math.sin(latitude), cosLat = math.cos(latitude);
    final sinTilt = math.sin(tilt), cosTilt = math.cos(tilt);
    final up = sinLat * sinTilt + cosLat * cosTilt * math.cos(turn);
    final east = -cosTilt * math.sin(turn);
    final ahead = cosLat * sinTilt - sinLat * cosTilt * math.cos(turn);
    final c = math.cos(north), s = math.sin(north);
    out
      ..setValues(east * c + ahead * s, -up, ahead * c - east * s)
      ..normalize();
  }
}
