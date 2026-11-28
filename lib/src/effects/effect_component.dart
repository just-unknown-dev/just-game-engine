library;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/ecs.dart';
import 'effect_player.dart';

/// ECS component that attaches an [EffectPlayer] to an entity.
///
/// Add this component to any entity you want to drive with [DeterministicEffect]s.
/// [EffectSystem] queries for this component every tick and advances the
/// [player] with the current absolute tick number.
///
/// You usually never create this manually — [EffectRuntime.scheduleEffect]
/// creates and attaches it automatically if the target entity does not already
/// have one.
///
/// ```dart
/// // Attach manually if you prefer:
/// entity.addComponent(EffectComponent());
/// entity.getComponent<EffectComponent>()!.player.add(
///   MoveEffect(to: Vector3(100, 0, 0), durationTicks: 30),
///   effectSystem.currentTick,
/// );
/// ```
class EffectComponent extends Component implements ShiftsWithOrigin {
  /// The per-entity effect queue. Do not replace this reference.
  final EffectPlayer player = EffectPlayer();

  /// The world moved back by [by]: its effects' world positions with it.
  @override
  void shiftOrigin(Vector3 by) => player.shiftOrigin(by);

  /// A component with an empty [player].
  EffectComponent();

  @override
  String toString() => 'EffectComponent(active: ${player.activeCount})';
}
