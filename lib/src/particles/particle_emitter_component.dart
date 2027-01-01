library;

import 'package:flutter/foundation.dart' show protected;

import '../ecs/ecs.dart';
import 'particle_emitter.dart';

/// ECS component that attaches a [ParticleEmitter] to an entity.
///
/// When used with [ParticleSystem], the emitter is updated every frame and
/// can optionally track the entity's [TransformComponent] position.
///
/// When the component leaves its entity — removed, replaced, or the
/// entity destroyed — it disposes its emitter ([ParticleEmitter.dispose]),
/// releasing the images its renderer made.
///
/// ## Example
/// ```dart
/// world.createEntityWithComponents([
///   TransformComponent(position: Vector3(100, 200, 0)),
///   ParticleEmitterComponent(
///     emitter: ParticleEffects.fire(position: Vector3.zero()),
///     syncPositionFromTransform: true,
///     removeEntityWhenComplete: true,
///   ),
/// ]);
/// ```
class ParticleEmitterComponent extends Component {
  /// Create a [ParticleEmitterComponent].
  ParticleEmitterComponent({
    required ParticleEmitter emitter,
    this.syncPositionFromTransform = true,
    this.removeEntityWhenComplete = false,
  }) : _emitter = emitter;

  /// For a subclass that makes its emitter itself, from settings it keeps
  /// (as [Particles2DComponent] does): [buildEmitter] makes it the first
  /// time [emitter] is read, and again after [rebuildEmitter].
  @protected
  ParticleEmitterComponent.built({
    this.syncPositionFromTransform = true,
    this.removeEntityWhenComplete = false,
  });

  /// Filed as a [ParticleEmitterComponent] whatever its subclass, so
  /// [ParticleSystem] runs it and `RenderSystem` draws it; read it back with
  /// `entity.getComponent<ParticleEmitterComponent>()`.
  @override
  Type get componentType => ParticleEmitterComponent;

  /// The particle emitter managed by this component.
  ParticleEmitter get emitter => _emitter ??= buildEmitter();
  ParticleEmitter? _emitter;

  /// Makes the emitter of a component made with [ParticleEmitterComponent.built].
  @protected
  ParticleEmitter buildEmitter() => throw StateError(
    '$runtimeType was made with ParticleEmitterComponent.built and does '
    'not override buildEmitter.',
  );

  /// Lets go of the emitter (disposing it, its particles with it); the next
  /// read of [emitter] makes a new one with [buildEmitter]. For a component
  /// whose settings changed.
  @protected
  void rebuildEmitter() {
    _emitter?.dispose();
    _emitter = null;
  }

  /// When `true`, [ParticleSystem] copies the entity's [TransformComponent]
  /// world position to `emitter.position` each frame before calling
  /// [advance].
  ///
  /// Set to `false` if you want to position the emitter manually or if the
  /// emitter position is driven by game logic unrelated to the entity transform.
  bool syncPositionFromTransform;

  /// When `true` and the emitter has finished (no more emissions and no live
  /// particles), [ParticleSystem] destroys the entity via
  /// `world.commands.destroy(entity)`.
  ///
  /// Useful for one-shot effects like explosions that should be cleaned up
  /// automatically.
  bool removeEntityWhenComplete;

  /// Moves the emitter on by [deltaTime] seconds: [ParticleSystem] calls it
  /// once a step, after placing the emitter at its entity.
  void advance(double deltaTime) => emitter.update(deltaTime);

  @override
  void onDetach(EntityId entityId) => _emitter?.dispose();

  @override
  String toString() =>
      '$runtimeType(particles=${_emitter?.particleCount ?? 0}, '
      'emitting=${_emitter?.isEmitting ?? false})';
}
