import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';

import '../../../ecs/ecs.dart';
import '../../../foundation/dimensions.dart';
import 'particle_effect_3d_component.dart';

/// How the 3-D particle components are saved and shown in an editor.
abstract final class Particles3DDefinitions {
  /// [ParticleEffect3DComponent].
  static ComponentDefinition<ParticleEffect3DComponent> get effect =>
      ComponentDefinition<ParticleEffect3DComponent>(
        type: 'ParticleEffect3DComponent',
        id: 'particle_effect_3d_4e8a1c2f',
        create: ParticleEffect3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Particle Effect',
          group: '3D',
          description:
              'Plays a particle effect (.particles.json) where the entity is: '
              'fire, smoke, a fountain.',
          icon: Icons.auto_awesome,
          accentColor: Color(0xFFFFB74D),
          fields: {
            'effect': FieldHint(
              label: 'Effect',
              fileExtensions: ['particles.json'],
            ),
            'playing': FieldHint(
              label: 'Playing',
              description: 'Off stops it; on starts it again once it ended.',
            ),
            'scale': FieldHint(label: 'Scale'),
            'speed': FieldHint(label: 'Speed', description: '1 as made.'),
            'destroyWhenDone': FieldHint(
              label: 'Destroy when done',
              description:
                  'Destroys the entity once an effect that does not loop '
                  'has played out.',
            ),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'effect',
            kind: FieldTypes.assetRef,
            read: (c) => (c as ParticleEffect3DComponent).effect,
            write: (c, v) =>
                (c as ParticleEffect3DComponent).effect = v as String? ?? '',
          ),
          FieldDefinition(
            name: 'playing',
            kind: FieldTypes.boolean,
            read: (c) => (c as ParticleEffect3DComponent).playing,
            write: (c, v) =>
                (c as ParticleEffect3DComponent).playing = v as bool,
          ),
          FieldDefinition(
            name: 'scale',
            kind: FieldTypes.decimal,
            read: (c) => (c as ParticleEffect3DComponent).scale,
            write: (c, v) =>
                (c as ParticleEffect3DComponent).scale = (v as num).toDouble(),
          ),
          FieldDefinition(
            name: 'speed',
            kind: FieldTypes.decimal,
            read: (c) => (c as ParticleEffect3DComponent).speed,
            write: (c, v) =>
                (c as ParticleEffect3DComponent).speed = (v as num).toDouble(),
          ),
          FieldDefinition(
            name: 'destroyWhenDone',
            kind: FieldTypes.boolean,
            read: (c) => (c as ParticleEffect3DComponent).destroyWhenDone,
            write: (c, v) =>
                (c as ParticleEffect3DComponent).destroyWhenDone = v as bool,
          ),
        ],
      );

  /// Every 3-D particle component.
  static List<ComponentDefinition> get all => [effect];
}
