import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_dart/just_dart.dart';
import 'package:just_graphics_engine/assets.dart' show decodeImage;
import 'package:just_graphics_engine/gpu.dart';
import 'package:just_graphics_engine/renderer.dart' show PostSettings3D;

import '../../../ecs/ecs.dart';
import '../materials/linear_color.dart';
import 'post_process_volume_component.dart';

/// Works out how a camera's picture is finished: a base, and over it every
/// [PostProcessVolumeComponent] of the world that reaches the camera.
final class PostProcessVolumes {
  /// Lookup tables read through [read], made on [device] (none are, when
  /// it is null).
  PostProcessVolumes({this.device, this.read});

  /// Where textures are made.
  final GpuDevice? device;

  /// Reads a project file's bytes.
  final Future<Uint8List> Function(String path)? read;

  final List<(PostProcessVolumeComponent, TransformComponent, double)> _reach =
      [];
  PostSettings3D _now = PostSettings3D(), _next = PostSettings3D();
  final PostSettings3D _aim = PostSettings3D();
  final Map<String, GpuTexture?> _tables = {};

  /// The settings for a camera at [eye] in [world]: [base] itself where no
  /// volume reaches it. What is returned is good until the next call.
  PostSettings3D settingsAt(World world, Vector3 eye, PostSettings3D base) {
    _reach.clear();
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      PostProcessVolumeComponent,
    ])) {
      final volumes = archetype.getColumn(PostProcessVolumeComponent)!;
      final places = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final v = volumes[row] as PostProcessVolumeComponent;
        if (v.weight <= 0 ||
            !(v.setsExposure || v.setsColors || v.setsFocus || v.setsLens) ||
            !archetype.entityAt(row).isActiveInHierarchy) {
          continue;
        }
        final at = places[row] as TransformComponent;
        final share = v.weight.clamp(0.0, 1.0) * reachOf(v, at, eye);
        if (share > 0) _reach.add((v, at, share));
      }
    }
    if (_reach.isEmpty) return base;
    if (_reach.length > 1) {
      _reach.sort((a, b) => a.$1.priority.compareTo(b.$1.priority));
    }
    _now.copyFrom(base);
    for (final (v, _, share) in _reach) {
      _aim.copyFrom(_now);
      _apply(v, _aim);
      _next.blend(_now, _aim, share);
      final last = _now;
      _now = _next;
      _next = last;
    }
    return _now;
  }

  final Quaternion _turn = Quaternion.identity();

  /// How much of [v], placed by [at], a camera at [eye] is in, 0..1.
  double reachOf(
    PostProcessVolumeComponent v,
    TransformComponent at,
    Vector3 eye,
  ) {
    if (v.everywhere) return 1;
    final p = at.position, s = at.scale;
    final local = Vector3(eye.x - p.x, eye.y - p.y, eye.z - p.z);
    at.rotationInto(_turn);
    (_turn..conjugate()).rotate(local);
    double out(double v, double size, double scale) =>
        math.max(v.abs() - size * scale.abs() / 2, 0);
    final dx = out(local.x, v.size.x, s.x);
    final dy = out(local.y, v.size.y, s.y);
    final dz = out(local.z, v.size.z, s.z);
    final away = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (away <= 0) return 1;
    if (away >= v.blend) return 0;
    final t = 1 - away / v.blend;
    return t * t * (3 - 2 * t);
  }

  void _apply(PostProcessVolumeComponent v, PostSettings3D to) {
    if (v.setsExposure) {
      to
        ..exposure = v.exposure
        ..autoExposure = v.autoExposure
        ..autoMin = v.autoMin
        ..autoMax = v.autoMax
        ..autoSpeedUp = v.autoSpeedUp
        ..autoSpeedDown = v.autoSpeedDown;
    }
    if (v.setsColors) {
      to
        ..temperature = v.temperature
        ..tint = v.tint
        ..saturation = v.saturation
        ..contrast = v.contrast
        ..filter = LinearColor.of(v.filter)
        // A grey leaves things as they are, whichever grey it is.
        ..lift = _lean(v.shadows, (x) => x * 0.4)
        ..gamma = _lean(v.midtones, (x) => math.pow(4, x).toDouble())
        ..gain = _lean(v.highlights, (x) => 1 + x)
        ..lut = v.lookup.isEmpty ? null : _table(v.lookup)
        ..lutStrength = v.lookupStrength;
    }
    if (v.setsFocus) {
      to
        ..focusBlur = v.focusBlur
        ..focusDistance = v.focusDistance
        ..focusRange = v.focusRange
        ..focusNear = v.focusNear
        ..focusFar = v.focusFar
        ..focusSize = v.focusSize;
    }
    if (v.setsLens) {
      to
        ..vignette = v.vignette
        ..vignetteStart = v.vignetteStart
        ..grain = v.grain
        ..motionBlur = v.motionBlur
        ..bloom = v.bloom;
    }
  }

  static (double, double, double) _lean(
    Color c,
    double Function(double off) of,
  ) {
    const middle = 128 / 255;
    return (of(c.r - middle), of(c.g - middle), of(c.b - middle));
  }

  GpuTexture? _table(String path) {
    final read = this.read, device = this.device;
    if (_tables.containsKey(path) || read == null || device == null) {
      return _tables[path];
    }
    _tables[path] = null;
    () async {
      try {
        final image = await decodeImage(await read(path));
        if (image.width != image.height * image.height) {
          throw FormatException(
            'a lookup table is as wide as its height squared (256 x 16), '
            'this one is ${image.width} x ${image.height}',
          );
        }
        final pixels = image.pixels;
        _tables[path] =
            device.createTexture(
              GpuTextureDesc(
                width: image.width,
                height: image.height,
                storage: GpuStorage.host,
              ),
            )..upload(
              pixels.buffer.asByteData(
                pixels.offsetInBytes,
                pixels.lengthInBytes,
              ),
            );
      } on Object catch (e) {
        debugPrint('just_game_engine: lookup table "$path": $e');
      }
    }();
    return null;
  }

  /// Forgets [path], so it is read again.
  void reload(String path) => _tables.remove(path);
}
