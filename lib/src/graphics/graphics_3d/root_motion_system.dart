import 'package:just_dart/just_dart.dart' show Quaternion, Vector3;
import 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show AnimatorRootMotionMode;

import '../../ecs/ecs.dart';
import 'model_components.dart';

/// Moves 3-D characters by their clips' own travel: for each model whose
/// player measures its root ([AnimationPlayerComponent.rootMotionBone] —
/// an animator applying its graph's root motion), how far the root bone
/// travelled in the last animation update moves the entity: through the
/// first of the context's root motion movers that moves it (3-D physics
/// gives a character body the travel as its velocity, so it still
/// collides and falls), or else its transform.
///
/// The travel is in the model's space; the entity's scale and rotation
/// turn it into the world's (a character at the top of its hierarchy, as
/// one moved by its clips is). Runs between the player's controls and
/// physics ([SystemPriorities.rootMotion]); added to the world with
/// `Graphics3D`.
final class RootMotionSystem extends System {
  /// The system.
  RootMotionSystem() {
    priority = SystemPriorities.rootMotion;
  }

  @override
  List<Type> get requiredComponents => const [
    AnimationPlayerComponent,
    TransformComponent,
  ];

  final Quaternion _rotation = Quaternion.identity();
  final Vector3 _move = Vector3.zero();

  @override
  void update(double deltaTime) {
    forEach((entity) {
      final player = entity.getComponent<AnimationPlayerComponent>()!;
      final seconds = player.rootDeltaSeconds;
      if (player.rootMotionBone == null || seconds <= 0) return;
      final transform = entity.getComponent<TransformComponent>()!;
      final d = player.rootDelta;
      final s = transform.scale;
      // The model's axes (glTF: +Y up, +Z forward) are the engine's with Y
      // and Z turned round; then the entity's own scale and turn.
      _move.setValues(d.x * s.x, -d.y * s.y, -d.z * s.z);
      transform.rotationInto(_rotation);
      _rotation.rotate(_move);
      d.setZero();
      player.rootDeltaSeconds = 0;
      final vertical = player.rootMotionMode == AnimatorRootMotionMode.full;
      for (final mover in world.context.rootMotionMovers.all) {
        if (mover.move(entity, _move, seconds, vertical: vertical)) return;
      }
      transform.translate(_move);
    });
  }
}
