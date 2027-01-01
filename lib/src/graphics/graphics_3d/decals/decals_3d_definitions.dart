import 'dart:math' as math;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart' show Aabb3;

import '../../../ecs/ecs.dart';
import '../../../foundation/dimensions.dart';
import 'decal_3d_component.dart';

/// How the 3-D decal components are saved and shown in an editor.
abstract final class Decals3DDefinitions {
  /// [Decal3DComponent].
  static ComponentDefinition<Decal3DComponent> get decal =>
      ComponentDefinition<Decal3DComponent>(
        type: 'Decal3DComponent',
        id: 'decal_3d_9b3f6d21',
        create: Decal3DComponent.new,
        extent: const _DecalExtent(),
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Decal',
          group: '3D',
          description:
              'Lays a decal (.decal.json) on what is in front of the entity '
              '(along its +Z): a road arrow, a poster, a stain.',
          icon: Icons.layers,
          accentColor: Color(0xFF90A4AE),
          fields: {
            'decal': FieldHint(label: 'Decal', fileExtensions: ['decal.json']),
            'scale': FieldHint(label: 'Scale'),
            'reach': FieldHint(
              label: 'Reach',
              description:
                  'How far ahead (+Z) it lays itself on surfaces, metres.',
            ),
            'visible': FieldHint(label: 'Visible'),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'decal',
            kind: FieldTypes.assetRef,
            read: (c) => (c as Decal3DComponent).decal,
            write: (c, v) => (c as Decal3DComponent).decal = v as String? ?? '',
          ),
          FieldDefinition(
            name: 'scale',
            kind: FieldTypes.decimal,
            read: (c) => (c as Decal3DComponent).scale,
            write: (c, v) =>
                (c as Decal3DComponent).scale = (v as num).toDouble(),
          ),
          FieldDefinition(
            name: 'reach',
            kind: FieldTypes.decimal,
            read: (c) => (c as Decal3DComponent).reach,
            write: (c, v) =>
                (c as Decal3DComponent).reach = (v as num).toDouble(),
          ),
          FieldDefinition(
            name: 'visible',
            kind: FieldTypes.boolean,
            read: (c) => (c as Decal3DComponent).visible,
            write: (c, v) => (c as Decal3DComponent).visible = v as bool,
          ),
        ],
      );

  /// Every 3-D decal component.
  static List<ComponentDefinition> get all => [decal];
}

/// A decal component's box about its entity: as wide and tall as the decal
/// it laid (half a metre square until it has laid one), reaching [reach]
/// ahead along +Z. What an editor picks and frames it by.
final class _DecalExtent extends ComponentExtent {
  const _DecalExtent();

  static (double, double) _across(Decal3DComponent c) {
    final laid = c.laid;
    if (laid != null && laid.width > 0 && laid.scale > 0) {
      // Laid at its scale times its entity's: the entity's own is the
      // transform's.
      final k = c.scale / laid.scale;
      return (laid.width * k, laid.height * k);
    }
    final side = 0.5 * c.scale.abs();
    return (side, side);
  }

  @override
  Size? sizeOf(Component component) {
    final (w, h) = _across(component as Decal3DComponent);
    return Size(w, h);
  }

  @override
  bool boundsInto(Component component, Aabb3 out) {
    final c = component as Decal3DComponent;
    final (w, h) = _across(c);
    out.setValues(-w / 2, -h / 2, 0, w / 2, h / 2, math.max(1e-3, c.reach));
    return true;
  }
}
