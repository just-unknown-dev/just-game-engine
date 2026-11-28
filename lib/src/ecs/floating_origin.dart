/// A world's floating origin: where its (0, 0, 0) is, and moving it.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import 'transform/parent_component.dart';
import 'transform/transform_component.dart';
import 'world.dart';

/// Something that keeps world positions of its own — a physics world, a
/// particle effect's particles, a camera's smoothing, a cache — told when a
/// world's origin shifts so it moves them too ([FloatingOrigin.addListener]).
abstract interface class OriginShiftListener {
  /// Every position in the world moved by −[by]: move what you keep the same.
  void onOriginShift(Vector3 by);
}

/// A component holding world positions of its own — an authored respawn
/// point, a rail's waypoints, a start or a home remembered — moved with its
/// entity's transform when the world's origin shifts.
abstract interface class ShiftsWithOrigin {
  /// Every position in the world moved by −[by]: move yours the same.
  void shiftOrigin(Vector3 by);
}

/// Fired on a world's event bus once its origin has shifted: every position
/// moved by −[by]; [origin] is where the world's (0, 0, 0) now is in true
/// coordinates. Game code that keeps positions of its own (a waypoint, a
/// remembered spot) moves them by −[by].
final class OriginShiftedEvent extends GameEvent {
  /// The shift by [by], to [origin].
  OriginShiftedEvent(this.by, this.origin);

  /// How far the world moved back.
  final Vector3 by;

  /// Where the world's (0, 0, 0) is now, in true coordinates.
  final Vector3 origin;
}

/// A world's floating origin ([World.floatingOrigin]). Positions in the
/// world are kept near (0, 0, 0), where 32-bit floats (the GPU's,
/// physics', the navmesh's) are exact enough; [offset] is where that
/// (0, 0, 0) is in true coordinates, in 64-bit — a true position is a
/// world position plus [offset] ([toTrue]).
///
/// [shift] moves the world back by an amount: every transform (its previous
/// pose too) and every component that [ShiftsWithOrigin], then each
/// listener's own state (physics bodies, particles,
/// decals, cameras, kits' caches), then [OriginShiftedEvent] for game code.
/// While [automatic], `FloatingOriginSystem` shifts by the player's (or the
/// camera's) position, snapped to [snap] metres, once it is more than
/// [threshold] metres from the origin.
final class FloatingOrigin {
  /// [world]'s origin.
  FloatingOrigin(this.world);

  /// The world it shifts.
  final World world;

  /// Where the world's (0, 0, 0) is, in true coordinates.
  final Vector3 offset = Vector3.zero();

  /// Whether `FloatingOriginSystem` shifts on its own.
  bool automatic = true;

  /// How far from the origin, in metres, the player gets before it shifts.
  double threshold = 2000;

  /// The grid a shift is snapped to, in metres: shifts are whole cells of it,
  /// so what is aligned to a grid (a streaming cell, a terrain chunk) stays
  /// aligned.
  double snap = 256;

  /// Whether height shifts too (a flight game); off, only x and z do.
  bool vertical = false;

  /// Shifts so far, and how long the last one took (milliseconds).
  int shifts = 0;
  double lastShiftMs = 0;

  final List<OriginShiftListener> _listeners = [];

  /// Tells [listener] of every shift from now on.
  void addListener(OriginShiftListener listener) {
    if (!_listeners.contains(listener)) _listeners.add(listener);
  }

  /// Stops telling [listener].
  void removeListener(OriginShiftListener listener) => _listeners.remove(listener);

  /// [local] (a world position) in true coordinates, into [out] (a new
  /// vector when null).
  Vector3 toTrue(Vector3 local, [Vector3? out]) =>
      (out ?? Vector3.zero())..setValues(local.x + offset.x, local.y + offset.y, local.z + offset.z);

  /// [truePosition] as a world position, into [out] (a new vector when
  /// null).
  Vector3 toLocal(Vector3 truePosition, [Vector3? out]) => (out ?? Vector3.zero())
    ..setValues(truePosition.x - offset.x, truePosition.y - offset.y, truePosition.z - offset.z);

  /// Moves everything in the world by −[by] ([by] in metres), so that what
  /// was at [by] is at the origin: transforms, then listeners, then
  /// [OriginShiftedEvent]. Call between frames (`FloatingOriginSystem`
  /// does, first in the frame).
  void shift(Vector3 by) {
    if (by.x == 0 && by.y == 0 && by.z == 0) return;
    final clock = Stopwatch()..start();
    final step = Vector3.copy(by);
    offset.add(step);
    for (final archetype in world.queryArchetypes(const [TransformComponent])) {
      final column = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final t = column[row] as TransformComponent;
        t.position.sub(step);
        t.prevPosition.sub(step);
      }
    }
    // what the hierarchy last saw moved too: no child looks moved by hand
    for (final archetype in world.queryArchetypes(const [ParentComponent])) {
      final column = archetype.getColumn(ParentComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        (column[row] as ParentComponent).seenPosition.sub(step);
      }
    }
    for (final e in world.entities) {
      for (final c in e.components) {
        if (c is ShiftsWithOrigin) (c as ShiftsWithOrigin).shiftOrigin(step);
      }
    }
    for (final listener in [..._listeners]) {
      listener.onOriginShift(step);
    }
    world.events.fire(OriginShiftedEvent(step, Vector3.copy(offset)));
    shifts++;
    lastShiftMs = clock.elapsedMicroseconds / 1000;
  }

  /// Shifts, when [automatic], so that [focus] (the player, the camera)
  /// comes back near the origin once it is more than [threshold] metres
  /// from it: by [focus] snapped to [snap]. True when it shifted.
  bool keepNear(Vector3 focus) {
    if (!automatic) return false;
    final far = focus.x.abs() > threshold || focus.z.abs() > threshold || (vertical && focus.y.abs() > threshold);
    if (!far) return false;
    double snapped(double v) => snap > 0 ? (v / snap).roundToDouble() * snap : v;
    shift(Vector3(snapped(focus.x), vertical ? snapped(focus.y) : 0, snapped(focus.z)));
    return true;
  }
}
