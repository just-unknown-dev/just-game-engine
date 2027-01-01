/// Text in a 2-D scene, as a scene saves it.
library;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';

import '../../../ecs/ecs.dart';
import '../../../ecs/serialization/field_definitions.dart';
import '../../../foundation/dimensions.dart';
import 'text_2d_component.dart';

/// The 2-D text component.
abstract final class Text2DDefinitions {
  /// Definition of [Text2DComponent], saved as `Text2DComponent`; a new one
  /// says "Text" 24 units high, in white. 2-D only.
  static ComponentDefinition<Text2DComponent> get text =>
      ComponentDefinition<Text2DComponent>(
        type: 'Text2DComponent',
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Text',
          group: 'Rendering',
          description:
              'Words in the world: on a tile, over a head, a question.',
          icon: Icons.text_fields,
          accentColor: Color(0xFF42A5F5),
          fieldGroups: {
            'Text': ['text', 'size', 'color', 'weight', 'font'],
            'Layout': ['align', 'width'],
            'Outline': ['outlineColor', 'outlineWidth'],
          },
          fields: {
            'text': FieldHint(label: 'Text'),
            'size': FieldHint(
              label: 'Size',
              description: 'How high a line is, in world units.',
              scrub: ScrubHint(step: 0.5, fractionDigits: 1),
            ),
            'color': FieldHint(label: 'Colour'),
            'weight': FieldHint(
              label: 'Weight',
              description: '100 to 900: 400 regular, 700 bold.',
              scrub: ScrubHint(integer: true),
            ),
            'font': FieldHint(
              label: 'Font',
              description:
                  'A font family the game declares; empty for the default.',
            ),
            'align': FieldHint(label: 'Align'),
            'width': FieldHint(
              label: 'Wrap width',
              description: 'Lines wrap at this width; 0 for no wrapping.',
              scrub: ScrubHint(step: 1, fractionDigits: 0),
            ),
            'outlineColor': FieldHint(label: 'Outline colour'),
            'outlineWidth': FieldHint(
              label: 'Outline width',
              scrub: ScrubHint(step: 0.25, fractionDigits: 2),
            ),
          },
        ),
        create: Text2DComponent.new,
        fields: [
          FieldDefinitions.text(
            'text',
            (c) => (c as Text2DComponent).text,
            (c, v) => (c as Text2DComponent).text = v,
          ),
          FieldDefinitions.decimal(
            'size',
            (c) => (c as Text2DComponent).size,
            (c, v) => (c as Text2DComponent).size = v,
            min: 1,
          ),
          FieldDefinition(
            name: 'color',
            kind: FieldTypes.color,
            read: (c) => (c as Text2DComponent).color,
            write: (c, v) => (c as Text2DComponent).color = v as Color,
          ),
          FieldDefinitions.integer(
            'weight',
            (c) => (c as Text2DComponent).weight,
            (c, v) => (c as Text2DComponent).weight = v.clamp(100, 900),
          ),
          FieldDefinitions.text(
            'font',
            (c) => (c as Text2DComponent).font,
            (c, v) => (c as Text2DComponent).font = v,
          ),
          FieldDefinition(
            name: 'align',
            kind: const EnumFieldType<Text2DAlign>(
              Text2DAlign.values,
              fallback: Text2DAlign.center,
              id: 'text2DAlign',
            ),
            read: (c) => (c as Text2DComponent).align,
            write: (c, v) => (c as Text2DComponent).align = v as Text2DAlign,
          ),
          FieldDefinitions.decimal(
            'width',
            (c) => (c as Text2DComponent).width,
            (c, v) => (c as Text2DComponent).width = v,
            min: 0,
          ),
          FieldDefinition(
            name: 'outlineColor',
            kind: FieldTypes.color,
            read: (c) => (c as Text2DComponent).outlineColor,
            write: (c, v) => (c as Text2DComponent).outlineColor = v as Color,
          ),
          FieldDefinitions.decimal(
            'outlineWidth',
            (c) => (c as Text2DComponent).outlineWidth,
            (c, v) => (c as Text2DComponent).outlineWidth = v,
            min: 0,
          ),
        ],
        extent: const _TextExtent(),
      );

  /// Every text definition.
  static List<ComponentCodec> get all => [text];
}

/// An editor's box round the text; scaling it scales the letters (and the
/// wrap width across).
class _TextExtent extends ComponentExtent {
  const _TextExtent();

  @override
  Size? sizeOf(Component c) => (c as Text2DComponent).extent;

  @override
  bool scale(Component c, double sx, double sy) {
    final t = c as Text2DComponent;
    final k = (sx.abs() < sy.abs() ? sx : sy).abs();
    t.size = (t.size * k).clamp(1, double.infinity);
    t.outlineWidth *= k;
    if (t.width > 0) t.width = (t.width * sx.abs()).clamp(1, double.infinity);
    return true;
  }
}
