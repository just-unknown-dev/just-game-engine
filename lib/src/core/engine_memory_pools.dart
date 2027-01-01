import 'package:just_audio_engine/just_audio_engine.dart' show AudioEngine;
import 'package:meta/meta.dart';

import '../assets/assets.dart';
import '../memory/memory.dart';

/// The decoded sounds an [AudioEngine] holds: those nothing plays, and
/// nobody asked for in the last half minute, may go.
@internal
final class SoundMemoryPool extends MemoryPool {
  /// The sounds of [audio].
  SoundMemoryPool(this.audio) : super('sounds', priority: 20);

  /// Whose sounds.
  final AudioEngine audio;

  @override
  int get bytes => audio.sources.fold(0, (n, s) => n + (s.bytes ?? 0));

  @override
  int free(int? bytes) => audio.unloadUnused(bytes: bytes);

  @override
  List<MemoryUse> largest(int count) => (([
    for (final s in audio.sources)
      if (!s.stream) MemoryUse(s.path, s.bytes ?? 0, used: s.playing),
  ])..sort((a, b) => b.bytes.compareTo(a.bytes))).take(count).toList();
}

/// What the [AssetManager] holds — pictures, texts — which whoever loaded
/// it releases: counted, never let go of here.
@internal
final class AssetMemoryPool extends MemoryPool {
  /// The assets of [assets].
  AssetMemoryPool(this.assets) : super('images and files', priority: 100);

  /// Whose assets.
  final AssetManager assets;

  @override
  int get bytes => assets.totalMemoryUsage;

  @override
  int free(int? bytes) => 0;

  @override
  List<MemoryUse> largest(int count) => (([
    for (final MapEntry(:key, :value) in assets.sizes.entries) MemoryUse(key, value),
  ])..sort((a, b) => b.bytes.compareTo(a.bytes))).take(count).toList();
}
