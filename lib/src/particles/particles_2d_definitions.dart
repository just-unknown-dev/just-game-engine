/// 2-D particles, as a scene saves them.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';

import '../ecs/ecs.dart';
import '../ecs/serialization/field_definitions.dart';
import '../foundation/dimensions.dart';
import 'particles_2d_component.dart';

/// The 2-D particle component.
abstract final class Particles2DDefinitions {
  static const _scrub = ScrubHint(step: 1, fractionDigits: 0);
  static const _fine = ScrubHint(step: 0.05, fractionDigits: 2);
  static const _angle = ScrubHint(step: 1, fractionDigits: 0);

  static FieldDefinition _number(
    String name,
    double Function(Particles2DComponent) read,
    void Function(Particles2DComponent, double) write, {
    double? min,
    double? max,
  }) => FieldDefinitions.decimal(
    name,
    (c) => read(c as Particles2DComponent),
    (c, v) => write(c as Particles2DComponent, v),
    min: min,
    max: max,
  );

  static FieldDefinition _color(
    String name,
    Color Function(Particles2DComponent) read,
    void Function(Particles2DComponent, Color) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.color,
    read: (c) => read(c as Particles2DComponent),
    write: (c, v) => write(c as Particles2DComponent, v as Color),
  );

  /// Definition of [Particles2DComponent], saved as `Particles2DComponent`;
  /// a new one is a gentle white spray upwards. 2-D only.
  static ComponentDefinition<Particles2DComponent> get particles =>
      ComponentDefinition<Particles2DComponent>(
        type: 'Particles2DComponent',
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Particles',
          group: 'Effects',
          description:
              'Sparks, dust, snow, a burst: particles born at the entity. '
              'Needs ParticleSystem in the world.',
          icon: Icons.grain,
          accentColor: Color(0xFFFFB74D),
          fieldGroups: {
            'Emission': [
              'rate',
              'burst',
              'duration',
              'prewarm',
              'maxParticles',
            ],
            'Particle': [
              'lifetime',
              'lifetimeVariation',
              'shape',
              'startSize',
              'endSize',
              'sizeVariation',
              'startColor',
              'endColor',
            ],
            'Motion': [
              'direction',
              'spread',
              'speed',
              'speedVariation',
              'spin',
              'spinVariation',
              'gravity',
              'drag',
            ],
            'Area': ['areaWidth', 'areaHeight'],
            'Entity': ['follow', 'removeWhenDone'],
          },
          fields: {
            'rate': FieldHint(
              label: 'Rate',
              description: 'Particles born a second.',
              scrub: _scrub,
            ),
            'burst': FieldHint(
              label: 'Burst',
              description: 'Particles sent out at once when it starts.',
              scrub: ScrubHint(integer: true),
            ),
            'duration': FieldHint(
              label: 'Duration',
              description: 'Seconds it emits for; 0 for as long as it is there.',
              scrub: ScrubHint(step: 0.1, fractionDigits: 1, suffix: 's'),
            ),
            'prewarm': FieldHint(
              label: 'Prewarm',
              description: 'Seconds run through before its first frame.',
              scrub: ScrubHint(step: 0.1, fractionDigits: 1, suffix: 's'),
            ),
            'maxParticles': FieldHint(
              label: 'Most alive',
              scrub: ScrubHint(integer: true),
            ),
            'lifetime': FieldHint(
              label: 'Lifetime',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 's'),
            ),
            'lifetimeVariation': FieldHint(label: 'Lifetime ±', scrub: _fine),
            'shape': FieldHint(label: 'Shape'),
            'startSize': FieldHint(
              label: 'Start size',
              scrub: ScrubHint(step: 0.5, fractionDigits: 1),
            ),
            'endSize': FieldHint(
              label: 'End size',
              scrub: ScrubHint(step: 0.5, fractionDigits: 1),
            ),
            'sizeVariation': FieldHint(
              label: 'Size ±',
              scrub: ScrubHint(step: 0.5, fractionDigits: 1),
            ),
            'startColor': FieldHint(label: 'Start colour'),
            'endColor': FieldHint(
              label: 'End colour',
              description: 'See-through to fade particles out.',
            ),
            'direction': FieldHint(
              label: 'Direction',
              description: '0° right, 90° down, -90° up.',
              unit: AngleUnit.degrees,
              scrub: _angle,
            ),
            'spread': FieldHint(
              label: 'Spread',
              description: 'How wide the fan is; 360° every way.',
              unit: AngleUnit.degrees,
              scrub: _angle,
            ),
            'speed': FieldHint(label: 'Speed', scrub: _scrub),
            'speedVariation': FieldHint(label: 'Speed ±', scrub: _scrub),
            'spin': FieldHint(
              label: 'Spin',
              description: 'How fast particles turn, a second.',
              unit: AngleUnit.degrees,
              scrub: ScrubHint(step: 5, fractionDigits: 0, suffix: '/s'),
            ),
            'spinVariation': FieldHint(
              label: 'Spin ±',
              unit: AngleUnit.degrees,
              scrub: ScrubHint(step: 5, fractionDigits: 0, suffix: '/s'),
            ),
            'gravity': FieldHint(
              label: 'Gravity',
              description: 'A pull on every particle; +Y is down.',
            ),
            'drag': FieldHint(
              label: 'Drag',
              description:
                  'How quickly particles slow: at 1 a third of the speed is '
                  'left after a second, at 4 a fiftieth.',
              scrub: _fine,
            ),
            'areaWidth': FieldHint(
              label: 'Width',
              description: 'Born anywhere in this area round the entity.',
              scrub: _scrub,
            ),
            'areaHeight': FieldHint(label: 'Height', scrub: _scrub),
            'follow': FieldHint(
              label: 'Follow entity',
              description: 'Born where the entity is as it moves.',
            ),
            'removeWhenDone': FieldHint(
              label: 'Remove when done',
              description:
                  'The entity goes once it has finished and its last '
                  'particle has.',
            ),
          },
        ),
        create: Particles2DComponent.new,
        fields: [
          _number('rate', (c) => c.rate, (c, v) => c.rate = v, min: 0),
          FieldDefinitions.integer(
            'burst',
            (c) => (c as Particles2DComponent).burst,
            (c, v) => (c as Particles2DComponent).burst = math.max(0, v),
          ),
          _number(
            'duration',
            (c) => c.duration,
            (c, v) => c.duration = v,
            min: 0,
          ),
          _number('prewarm', (c) => c.prewarm, (c, v) => c.prewarm = v, min: 0),
          FieldDefinitions.integer(
            'maxParticles',
            (c) => (c as Particles2DComponent).maxParticles,
            (c, v) => (c as Particles2DComponent).maxParticles = math.max(1, v),
          ),
          _number(
            'lifetime',
            (c) => c.lifetime,
            (c, v) => c.lifetime = v,
            min: 0.01,
          ),
          _number(
            'lifetimeVariation',
            (c) => c.lifetimeVariation,
            (c, v) => c.lifetimeVariation = v,
            min: 0,
          ),
          FieldDefinition(
            name: 'shape',
            kind: const EnumFieldType<Particle2DShape>(
              Particle2DShape.values,
              fallback: Particle2DShape.circle,
              id: 'particle2DShape',
            ),
            read: (c) => (c as Particles2DComponent).shape,
            write: (c, v) =>
                (c as Particles2DComponent).shape = v as Particle2DShape,
          ),
          _number(
            'startSize',
            (c) => c.startSize,
            (c, v) => c.startSize = v,
            min: 0.5,
          ),
          _number('endSize', (c) => c.endSize, (c, v) => c.endSize = v, min: 0),
          _number(
            'sizeVariation',
            (c) => c.sizeVariation,
            (c, v) => c.sizeVariation = v,
            min: 0,
          ),
          _color('startColor', (c) => c.startColor, (c, v) => c.startColor = v),
          _color('endColor', (c) => c.endColor, (c, v) => c.endColor = v),
          _number('direction', (c) => c.direction, (c, v) => c.direction = v),
          _number(
            'spread',
            (c) => c.spread,
            (c, v) => c.spread = v,
            min: 0,
            max: math.pi * 2,
          ),
          _number('speed', (c) => c.speed, (c, v) => c.speed = v),
          _number(
            'speedVariation',
            (c) => c.speedVariation,
            (c, v) => c.speedVariation = v,
            min: 0,
          ),
          _number('spin', (c) => c.spin, (c, v) => c.spin = v),
          _number(
            'spinVariation',
            (c) => c.spinVariation,
            (c, v) => c.spinVariation = v,
            min: 0,
          ),
          FieldDefinition(
            name: 'gravity',
            kind: FieldTypes.offset,
            read: (c) => (c as Particles2DComponent).gravity,
            write: (c, v) => (c as Particles2DComponent).gravity = v as Offset,
          ),
          _number('drag', (c) => c.drag, (c, v) => c.drag = v, min: 0),
          _number(
            'areaWidth',
            (c) => c.areaWidth,
            (c, v) => c.areaWidth = v,
            min: 0,
          ),
          _number(
            'areaHeight',
            (c) => c.areaHeight,
            (c, v) => c.areaHeight = v,
            min: 0,
          ),
          FieldDefinitions.boolean(
            'follow',
            (c) => (c as Particles2DComponent).syncPositionFromTransform,
            (c, v) =>
                (c as Particles2DComponent).syncPositionFromTransform = v,
          ),
          FieldDefinitions.boolean(
            'removeWhenDone',
            (c) => (c as Particles2DComponent).removeEntityWhenComplete,
            (c, v) => (c as Particles2DComponent).removeEntityWhenComplete = v,
          ),
        ],
        extent: const _AreaExtent(),
      );

  /// Every 2-D particle definition.
  static List<ComponentCodec> get all => [particles];
}

/// An editor's box round the area particles are born in; scaling it
/// scales the area.
class _AreaExtent extends ComponentExtent {
  const _AreaExtent();

  @override
  Size? sizeOf(Component c) {
    final p = c as Particles2DComponent;
    return Size(
      math.max(p.areaWidth, p.startSize),
      math.max(p.areaHeight, p.startSize),
    );
  }

  @override
  bool scale(Component c, double sx, double sy) {
    final p = c as Particles2DComponent;
    p
      ..areaWidth = (p.areaWidth * sx).abs()
      ..areaHeight = (p.areaHeight * sy).abs();
    return true;
  }
}
