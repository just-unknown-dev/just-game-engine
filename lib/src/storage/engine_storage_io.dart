/// The engine's store on desktop and mobile: a file of its own — not
/// exported.
///
/// The one file in the engine that imports `dart:io` (and
/// `package:path_provider`). `engine_storage.dart` reaches it only through
/// a conditional import on `dart.library.io`, so web builds never see it.
library;

import 'dart:io';

import 'package:just_storage/just_storage.dart';
import 'package:meta/meta.dart' show internal;
import 'package:path_provider/path_provider.dart';

/// The folder, in the app's support directory, that holds the engine's
/// `just_storage.json`.
@internal
const String engineStorageFolder = 'just_game_engine';

/// `<application support>/just_game_engine/just_storage.json`.
@internal
Future<JustStandardStorage> openEngineStorage() async =>
    JustStorage.standard(await _folder());

/// `<application support>/just_game_engine/saves/just_storage.json`.
@internal
Future<JustStandardStorage> openSaves() async =>
    JustStorage.standard(await _folder('saves'));

/// [use] with `<application support>/just_game_engine/saves/<slot>/`'s
/// store, which holds no memory once it is done.
@internal
Future<T> withSave<T>(
  String slot,
  Future<T> Function(JustStandardStorage storage) use,
) async {
  final storage = FileStorage(
    await _folder('saves${Platform.pathSeparator}$slot'),
  );
  try {
    return await use(storage);
  } finally {
    await storage.dispose();
  }
}

Future<Directory> _folder([String? within]) async {
  final support = await getApplicationSupportDirectory();
  final s = Platform.pathSeparator;
  return Directory(
    '${support.path}$s$engineStorageFolder${within == null ? '' : '$s$within'}',
  );
}
