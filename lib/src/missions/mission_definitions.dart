/// The mission components.
library;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';

import '../ecs/serialization/component_definition.dart';
import '../ecs/serialization/field_definitions.dart';
import '../ecs/serialization/field_type.dart';
import 'mission_trigger_component.dart';

/// The mission components.
abstract final class MissionDefinitions {
  /// Definition of [MissionTriggerComponent].
  static ComponentDefinition<MissionTriggerComponent> get trigger =>
      ComponentDefinition<MissionTriggerComponent>(
        type: 'MissionTriggerComponent',
        hints: const ComponentHints(
          name: 'Mission Trigger',
          group: 'Gameplay',
          description: 'Begins a mission when the player comes near.',
          icon: Icons.assignment_turned_in,
          accentColor: Color(0xFFFFC94A),
          fields: {
            'mission': FieldHint(
              label: 'Mission',
              fileExtensions: ['mission.json'],
            ),
            'radius': FieldHint(
              label: 'Within',
              description: 'How near the player has to come.',
              scrub: ScrubHint(step: 0.5),
            ),
            'who': FieldHint(
              label: 'Who',
              description: 'The tag of who sets it off.',
            ),
            'enabled': FieldHint(label: 'Enabled'),
          },
        ),
        create: MissionTriggerComponent.new,
        fields: [
          FieldDefinition(
            name: 'mission',
            kind: FieldTypes.assetRef,
            read: (c) => (c as MissionTriggerComponent).mission,
            write: (c, v) =>
                (c as MissionTriggerComponent).mission = v as String,
          ),
          FieldDefinitions.decimal(
            'radius',
            (c) => (c as MissionTriggerComponent).radius,
            (c, v) => (c as MissionTriggerComponent).radius = v,
            min: 0,
          ),
          FieldDefinitions.text(
            'who',
            (c) => (c as MissionTriggerComponent).who,
            (c, v) => (c as MissionTriggerComponent).who = v,
          ),
          FieldDefinitions.boolean(
            'enabled',
            (c) => (c as MissionTriggerComponent).enabled,
            (c, v) => (c as MissionTriggerComponent).enabled = v,
          ),
        ],
      );

  /// Every component here.
  static List<ComponentDefinition> get all => [trigger];
}
