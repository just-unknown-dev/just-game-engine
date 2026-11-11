/// Where 2-D skeleton files are read, once each.
library;

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../assets/text_reader.dart';
import '../ecs/ecs.dart';
import 'skeleton_2d_data.dart';

/// Reads `.skeleton2d.json` files through [readText] — the bundle, or an
/// editor's project files — compiling each once. [reload] forgets one, so
/// what plays it reads it again.
final class Skeletons2D {
  /// Skeletons read through [readText].
  Skeletons2D(this.readText);

  /// How a file's text is read.
  TextReader readText;

  final Map<String, Future<Skeleton2DData>> _loads = {};
  final Map<String, Future<BoneMaskFile?>> _maskLoads = {};
  final Map<String, BoneMaskFile?> _masks = {};
  final Map<String, Skeleton2DData> _ready = {};
  int _version = 0;

  /// Bumped by [reload]: what holds a skeleton compares it to know to read
  /// it again.
  int get version => _version;

  /// The skeleton at [path], read and compiled once; throws a
  /// [FormatException] (or the reader's error) when it can't be.
  Future<Skeleton2DData> load(String path) => _loads[path] ??= () async {
    final data = Skeleton2DData.of(Skeleton2DFile.parse(await readText(path)));
    _ready[path] = data;
    return data;
  }();

  /// The skeleton at [path] once [load] has read it; null before.
  Skeleton2DData? ready(String path) => _ready[path];

  /// The bone mask at [path], read once; null when it can't be.
  Future<BoneMaskFile?> loadMask(String path) => _maskLoads[path] ??= () async {
    try {
      return _masks[path] = BoneMaskFile.parse(await readText(path));
    } catch (_) {
      return _masks[path] = null;
    }
  }();

  /// The bone mask at [path] once [loadMask] has read it; null before (or
  /// when it can't be read).
  BoneMaskFile? maskReady(String path) => _masks[path];

  /// Forgets [path] — a skeleton or a mask: it is read again when next
  /// asked for.
  void reload(String path) {
    _loads.remove(path);
    _ready.remove(path);
    _maskLoads.remove(path);
    _masks.remove(path);
    _version++;
  }

  /// Forgets every skeleton.
  void clear() {
    _loads.clear();
    _ready.clear();
    _maskLoads.clear();
    _masks.clear();
    _version++;
  }
}

/// An engine's 2-D skeletons, on its [EngineContext].
extension ContextSkeletons2D on EngineContext {
  /// Where 2-D skeletons are read: the bundle unless an editor points it
  /// at the project's files.
  Skeletons2D get skeletons2D => slot(
    _key,
    () => Skeletons2D((path) => bundle.loadString(path, cache: false)),
  );
}

final Object _key = Object();
