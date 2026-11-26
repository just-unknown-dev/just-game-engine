import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:just_graphics_engine/assets.dart' show buildMips, decodeImage;
import 'package:just_graphics_engine/gpu.dart';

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
  final Set<String> _loading = {};
  final Map<String, Object> _failed = {};

  /// The texture for [path]; null while it loads (started the first time
  /// asked) or when it could not be ([errorOf]).
  GpuTexture? textureOf(String path) {
    final made = _made[path];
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
    } on Object catch (e) {
      _failed[path] = e;
      debugPrint('just_game_engine: particle texture "$path": $e');
    } finally {
      _loading.remove(path);
    }
  }

  /// Forgets [path], so it is read again the next time asked.
  void reload(String path) {
    _made.remove(path);
    _failed.remove(path);
  }
}
