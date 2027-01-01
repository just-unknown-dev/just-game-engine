// Post-process volumes: which reach a camera, how far, and in what order.
import 'dart:math' as math;

import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

void main() {
  late World world;
  late PostProcessVolumes volumes;
  final base = PostSettings3D()..contrast = 1.1;

  setUp(() {
    world = World();
    volumes = PostProcessVolumes();
  });

  void add(
    PostProcessVolumeComponent volume, {
    Vector3? at,
    Vector3? euler,
    bool active = true,
  }) {
    final e = world.createEntityWithComponents([
      TransformComponent(position: at, euler: euler),
      volume,
    ]);
    e.isActive = active;
  }

  test('without a volume the renderer\'s own settings go', () {
    expect(volumes.settingsAt(world, Vector3.zero(), base), same(base));
    add(PostProcessVolumeComponent());
    expect(volumes.settingsAt(world, Vector3.zero(), base), same(base));
    add(
      PostProcessVolumeComponent(setsLens: true, vignette: 1),
      active: false,
    );
    expect(volumes.settingsAt(world, Vector3.zero(), base), same(base));
  });

  test('a volume changes only the parts it sets', () {
    add(
      PostProcessVolumeComponent(
        setsColors: true,
        saturation: 0.5,
        contrast: 1.3,
        vignette: 1,
        focusBlur: 1,
        exposure: 3,
      ),
    );
    final s = volumes.settingsAt(world, Vector3(9, 9, 9), base);
    expect(s.saturation, 0.5);
    expect(s.contrast, 1.3);
    expect((s.vignette, s.focusBlur, s.exposure), (0, 0, 0));
    expect(base.saturation, 1, reason: 'the renderer\'s are left alone');
  });

  test('a box is felt inside it, less through its blend, turned with it', () {
    add(
      PostProcessVolumeComponent(
        everywhere: false,
        size: Vector3(20, 4, 4),
        blend: 2,
        setsExposure: true,
        exposure: 2,
      ),
      at: Vector3(100, 0, 0),
      euler: Vector3(0, math.pi / 2, 0),
    );
    double at(double x, double z) =>
        volumes.settingsAt(world, Vector3(x, 0, z), base).exposure;
    expect(at(100, 9), 2);
    expect(at(109, 0), 0, reason: 'its long side is along z');
    expect(at(103, 0), closeTo(1, 1e-9), reason: 'half way through');
    expect(at(103.9, 0), inExclusiveRange(0, 0.05));
  });

  test('later ones go over earlier ones, as far as their weight', () {
    add(PostProcessVolumeComponent(priority: 5, weight: 0.25, setsLens: true, vignette: 1));
    add(PostProcessVolumeComponent(priority: 1, setsLens: true, vignette: 0.2));
    final s = volumes.settingsAt(world, Vector3.zero(), base);
    expect(s.vignette, closeTo(0.4, 1e-9));
  });

  test('greys leave the colours, others lean them', () {
    add(PostProcessVolumeComponent(setsColors: true, contrast: 1));
    expect(volumes.settingsAt(world, Vector3.zero(), base).grades, isFalse);
    add(
      PostProcessVolumeComponent(
        priority: 1,
        setsColors: true,
        shadows: const Color(0xFF8080FF),
        highlights: const Color(0xFFFF8080),
      ),
    );
    final s = volumes.settingsAt(world, Vector3.zero(), base);
    expect(s.lift.$3, greaterThan(0.15));
    expect(s.lift.$1, 0);
    expect(s.gain.$1, greaterThan(1.4));
    expect(s.gamma, (1, 1, 1));
  });
}
