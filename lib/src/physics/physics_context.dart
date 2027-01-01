/// What physics keeps per engine: the project's collision layers.
library;

import 'dart:convert' show jsonDecode;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show AssetManifest;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import 'physics_layers.dart';

/// The physics state of one [EngineContext]; read it through
/// [ContextPhysics].
final class PhysicsContextState {
  PhysicsContextState._();

  /// [context]'s state, made the first time it is asked for.
  static PhysicsContextState of(EngineContext context) =>
      context.slot(_key, PhysicsContextState._);

  static final Object _key = Object();

  /// See [ContextPhysics.physicsLayers].
  PhysicsLayers layers = PhysicsLayers.defaults;

  /// See [ContextPhysics.physics3DAccess].
  Physics3DAccess? access3D;
}

/// What 3-D physics does for a feature that works in 2-D games too and so
/// does not import it: a character's eyes look through it, and its feet
/// walk by it.
abstract interface class Physics3DAccess {
  /// The first entity whose body lies between [from] and [to] in [world],
  /// null for none.
  Entity? firstBetween(World world, Vector3 from, Vector3 to, {Entity? ignore});

  /// Has [entity]'s character body walk at this speed; false when it has
  /// none.
  bool walk(Entity entity, double x, double z);
}

/// An engine's collision layers, on its [EngineContext].
extension ContextPhysics on EngineContext {
  /// The project's collision layers: their names and which collide. Every
  /// `Physics2DSystem` on this context filters its bodies by it, and refilters
  /// them when it is replaced — so an editor changing the grid changes a
  /// running 2-D game. A 3-D world takes the grid as it is made, and keeps
  /// it: just_physics_engine's 3-D world cannot change its grid later.
  ///
  /// [PhysicsLayers.defaults] until [loadPhysicsLayers] reads the project's
  /// file, which `Engine.initialize` does.
  PhysicsLayers get physicsLayers => PhysicsContextState.of(this).layers;
  set physicsLayers(PhysicsLayers value) =>
      PhysicsContextState.of(this).layers = value;

  /// The 3-D physics of its worlds, for features that do not import it;
  /// null in a game without.
  Physics3DAccess? get physics3DAccess => PhysicsContextState.of(this).access3D;
  set physics3DAccess(Physics3DAccess? value) =>
      PhysicsContextState.of(this).access3D = value;

  /// Reads [path] from [bundle] into [physicsLayers]. A project without the
  /// file keeps the defaults; one whose file cannot be read keeps them too,
  /// and says why in the log.
  Future<void> loadPhysicsLayers([
    String path = PhysicsLayers.defaultPath,
  ]) async {
    // The manifest first, where there is one: on the web, asking for a
    // file the app does not bundle is a failed request the browser reports.
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(bundle);
      if (!manifest.listAssets().contains(path)) return;
    } catch (_) {
      // No manifest (a bundle of a test's own): ask for the file itself.
    }
    final String text;
    try {
      text = await bundle.loadString(path, cache: false);
    } catch (_) {
      return; // Not bundled: the project has not set any up.
    }
    try {
      physicsLayers = PhysicsLayers.fromJson(jsonDecode(text));
    } catch (e) {
      debugPrint('Could not read the physics layers in $path: $e');
    }
  }
}
