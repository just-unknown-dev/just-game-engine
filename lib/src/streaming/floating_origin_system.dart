/// Keeps a world near its origin as the player goes far.
library;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import 'streaming_components.dart';

/// Shifts the world's [FloatingOrigin] first thing each frame, while it is
/// automatic: once the player — the first [StreamingSourceComponent], or
/// the [camera] when there is none — is more than its threshold from the
/// origin, everything moves back by the player's position (snapped to the
/// origin's grid), so positions stay where 32-bit floats are exact.
///
/// The engine's [camera] is a 3-D game's: none without 3-D graphics, nor in
/// a scene whose file says it is 2-D (`World.sceneMode`).
///
/// The engine adds it with its default systems (`DefaultSystem.floatingOrigin`).
class FloatingOriginSystem extends System {
  /// A system following [camera] when nothing streams.
  FloatingOriginSystem({this.camera}) {
    priority = SystemPriorities.floatingOrigin;
  }

  /// Where the camera is.
  Vector3? Function()? camera;

  @override
  List<Type> get requiredComponents => const [];

  @override
  Iterable<Entity> get entities => const [];

  @override
  void update(double deltaTime) {
    final origin = world.floatingOrigin;
    if (!origin.automatic) return;
    Vector3? focus;
    for (final e in world.query(const [StreamingSourceComponent, TransformComponent])) {
      if (!e.getComponent<StreamingSourceComponent>()!.enabled || !e.isActiveInHierarchy) continue;
      focus = e.getComponent<TransformComponent>()!.position;
      break;
    }
    focus ??= camera?.call();
    if (focus != null) origin.keepNear(Vector3.copy(focus));
  }
}
