/// The components of maps.
library;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';

import '../ecs/serialization/component_definition.dart';
import '../ecs/serialization/field_definitions.dart';
import '../ecs/serialization/field_type.dart';
import 'map_marker_component.dart';
import 'world_map_component.dart';

/// The components of maps.
abstract final class WorldMapDefinitions {
  /// Definition of [MapMarkerComponent].
  static ComponentDefinition<MapMarkerComponent> get marker =>
      ComponentDefinition<MapMarkerComponent>(
        type: 'MapMarkerComponent',
        hints: const ComponentHints(
          name: 'Map Marker',
          group: 'Gameplay',
          description: 'Shows where the entity is, on the map or the screen.',
          icon: Icons.place,
          accentColor: Color(0xFFFFC94A),
          fields: {
            'icon': FieldHint(
              label: 'Picture',
              description:
                  'dot, ring, diamond, star, flag, pin, arrow, cross, house, '
                  "skull, or one of the game's own.",
            ),
            'color': FieldHint(label: 'Colour'),
            'label': FieldHint(label: 'Name'),
            'onMap': FieldHint(label: 'On the map'),
            'onScreen': FieldHint(label: 'On the screen'),
            'staysOnEdge': FieldHint(
              label: 'Stays at the edge',
              description: 'When it is beyond the edge of the map or screen.',
            ),
            'lift': FieldHint(
              label: 'Above',
              description: 'How far above the entity it is on the screen.',
              scrub: ScrubHint(step: 0.1),
            ),
          },
        ),
        create: MapMarkerComponent.new,
        fields: [
          FieldDefinitions.text(
            'icon',
            (c) => (c as MapMarkerComponent).icon,
            (c, v) => (c as MapMarkerComponent).icon = v,
          ),
          FieldDefinition(
            name: 'color',
            kind: FieldTypes.color,
            read: (c) => (c as MapMarkerComponent).color,
            write: (c, v) => (c as MapMarkerComponent).color = v as Color,
          ),
          FieldDefinitions.text(
            'label',
            (c) => (c as MapMarkerComponent).label,
            (c, v) => (c as MapMarkerComponent).label = v,
          ),
          FieldDefinitions.boolean(
            'onMap',
            (c) => (c as MapMarkerComponent).onMap,
            (c, v) => (c as MapMarkerComponent).onMap = v,
          ),
          FieldDefinitions.boolean(
            'onScreen',
            (c) => (c as MapMarkerComponent).onScreen,
            (c, v) => (c as MapMarkerComponent).onScreen = v,
          ),
          FieldDefinitions.boolean(
            'staysOnEdge',
            (c) => (c as MapMarkerComponent).staysOnEdge,
            (c, v) => (c as MapMarkerComponent).staysOnEdge = v,
          ),
          FieldDefinitions.decimal(
            'lift',
            (c) => (c as MapMarkerComponent).lift,
            (c, v) => (c as MapMarkerComponent).lift = v,
          ),
        ],
      );

  /// Definition of [WorldMapComponent].
  static ComponentDefinition<WorldMapComponent> get level =>
      ComponentDefinition<WorldMapComponent>(
        type: 'WorldMapComponent',
        hints: const ComponentHints(
          name: 'World Map',
          group: 'Gameplay',
          description: "The level's map, and how its picture is taken.",
          icon: Icons.map,
          accentColor: Color(0xFFFFC94A),
          fields: {
            'map': FieldHint(
              label: 'Map',
              description: 'Bake Map makes it.',
              fileExtensions: ['worldmap.json'],
            ),
            'detail': FieldHint(
              label: 'Pixels a unit',
              description: '0 chooses by the size of the level.',
              scrub: ScrubHint(step: 0.1),
            ),
            'centerX': FieldHint(label: 'Middle x'),
            'centerY': FieldHint(label: 'Middle z (y in 2-D)'),
            'width': FieldHint(
              label: 'Width',
              description: '0 takes in all of the level.',
            ),
            'height': FieldHint(
              label: 'Height',
              description: '0 takes in all of the level.',
            ),
            'ceiling': FieldHint(
              label: 'Cut off above',
              description:
                  'Metres up; what is higher is left out, to see under a '
                  'roof. 0 cuts nothing off.',
              scrub: ScrubHint(step: 0.1),
            ),
          },
        ),
        create: WorldMapComponent.new,
        fields: [
          FieldDefinition(
            name: 'map',
            kind: FieldTypes.assetRef,
            read: (c) => (c as WorldMapComponent).map,
            write: (c, v) => (c as WorldMapComponent).map = v as String,
          ),
          FieldDefinitions.decimal(
            'detail',
            (c) => (c as WorldMapComponent).detail,
            (c, v) => (c as WorldMapComponent).detail = v,
            min: 0,
          ),
          FieldDefinitions.decimal(
            'centerX',
            (c) => (c as WorldMapComponent).centerX,
            (c, v) => (c as WorldMapComponent).centerX = v,
          ),
          FieldDefinitions.decimal(
            'centerY',
            (c) => (c as WorldMapComponent).centerY,
            (c, v) => (c as WorldMapComponent).centerY = v,
          ),
          FieldDefinitions.decimal(
            'width',
            (c) => (c as WorldMapComponent).width,
            (c, v) => (c as WorldMapComponent).width = v,
            min: 0,
          ),
          FieldDefinitions.decimal(
            'height',
            (c) => (c as WorldMapComponent).height,
            (c, v) => (c as WorldMapComponent).height = v,
            min: 0,
          ),
          FieldDefinitions.decimal(
            'ceiling',
            (c) => (c as WorldMapComponent).ceiling,
            (c, v) => (c as WorldMapComponent).ceiling = v,
          ),
        ],
      );

  /// Every component here.
  static List<ComponentDefinition> get all => [marker, level];
}
