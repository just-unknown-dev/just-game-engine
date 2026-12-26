import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_graphics_engine/assets.dart' show buildMips, decodeImage;
import 'package:just_graphics_engine/gpu.dart';

import '../../../memory/memory.dart';

/// Project images particle effects are drawn with
/// ([ParticleRenderSpec.texture]): each read, decoded and mipped once (the
/// mips on another isolate), then kept.
final class ParticleTextures3D {
  /// Images read through [read], made on [device].
  ParticleTextures3D(this.device, this.read);

  /// Where textures are made.
  final GpuDevice device;

  /// Reads a project file's bytes.
  final Future<Uint8List> Function(String path) read;

  final Map<String, GpuTexture> _made = {};
  final Map<String, Duration> _asked = {};
  final Stopwatch _clock = Stopwatch()..start();
  final Set<String> _loading = {};
  final Map<String, Object> _failed = {};

  /// The texture for [path]; null while it loads (started the first time
  /// asked) or when it could not be ([errorOf]).
  GpuTexture? textureOf(String path) {
    final made = _made[path];
    if (made != null) _asked[path] = _clock.elapsed;
    if (made != null || _failed.containsKey(path)) return made;
    if (_loading.add(path)) _load(path);
    return null;
  }

  /// Why [path] could not be made, or null.
  Object? errorOf(String path) => _failed[path];

  Future<void> _load(String path) async {
    try {
      final image = await decodeImage(await read(path));
      final levels = await buildMips(
        image,
        srgb: true,
        maxLevels: device.maxMipLevels(image.width, image.height),
      );
      final texture = device.createTexture(
        GpuTextureDesc(
          width: image.width,
          height: image.height,
          format: GpuFormat.rgba8Srgb,
          storage: GpuStorage.host,
          mipLevels: levels.length,
        ),
      );
      for (var level = 0; level < levels.length; level++) {
        final pixels = levels[level].pixels;
        texture.upload(
          pixels.buffer.asByteData(pixels.offsetInBytes, pixels.lengthInBytes),
          mipLevel: level,
        );
      }
      _made[path] = texture;
      _asked[path] = _clock.elapsed;
    } on Object catch (e) {
      _failed[path] = e;
      debugPrint('just_game_engine: particle texture "$path": $e');
    } finally {
      _loading.remove(path);
    }
  }

  /// What each holds on the GPU; used: drawn with in the last ten seconds.
  List<MemoryUse> get memoryUse => [
    for (final MapEntry(:key, :value) in _made.entries) MemoryUse(key, value.desc.bytes, used: !_idle(key)),
  ];

  bool _idle(String path) => _clock.elapsed - (_asked[path] ?? Duration.zero) > const Duration(seconds: 10);

  /// Lets go of textures nothing drew with in the last ten seconds, until
  /// about [bytes] are free (all of them when null). Returns how much went.
  int release(int? bytes) {
    final idle = _made.keys.where(_idle).toList()..sort((a, b) => _asked[a]!.compareTo(_asked[b]!));
    var freed = 0;
    for (final path in idle) {
      if (bytes != null && freed >= bytes) break;
      freed += _made.remove(path)!.desc.bytes;
      _asked.remove(path);
    }
    return freed;
  }

  /// Forgets [path], so it is read again the next time asked.
  void reload(String path) {
    _made.remove(path);
    _failed.remove(path);
  }
}
