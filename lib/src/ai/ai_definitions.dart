/// The AI components: behaviour trees, senses and squads.
library;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';

import '../ecs/serialization/component_definition.dart';
import '../ecs/serialization/field_definitions.dart';
import '../ecs/serialization/field_type.dart';
import 'behavior_tree_component.dart';
import 'senses.dart';
import 'squads.dart';

/// The AI components: behaviour trees, senses and squads.
abstract final class AiDefinitions {
  static const _color = Color(0xFFBA68C8);

  /// Definition of [BehaviorTreeComponent].
  static ComponentDefinition<BehaviorTreeComponent> get behaviorTree =>
      ComponentDefinition<BehaviorTreeComponent>(
        type: 'BehaviorTreeComponent',
        hints: const ComponentHints(
          name: 'Behaviour Tree',
          group: 'AI',
          description: 'Has the entity think: what it does, as a tree.',
          icon: Icons.account_tree,
          accentColor: _color,
          fields: {
            'treePath': FieldHint(label: 'Tree', fileExtensions: ['bt.json']),
            'enabled': FieldHint(label: 'Enabled'),
            'ticksPerSecond': FieldHint(
              label: 'Thinks',
              description: 'Times a second, near the camera.',
              scrub: ScrubHint(fractionDigits: 1, suffix: '/s'),
            ),
            'values': FieldHint(
              label: 'Values',
              description: "What this one starts with, over the tree's own.",
            ),
            'seed': FieldHint(
              label: 'Seed',
              description: 'Makes its chances its own; 0 for any.',
            ),
          },
        ),
        create: BehaviorTreeComponent.new,
        fields: [
          FieldDefinition(
            name: 'treePath',
            kind: FieldTypes.assetRef,
            read: (c) => (c as BehaviorTreeComponent).treePath,
            write: (c, v) =>
                (c as BehaviorTreeComponent).treePath = v as String,
          ),
          FieldDefinitions.boolean(
            'enabled',
            (c) => (c as BehaviorTreeComponent).enabled,
            (c, v) => (c as BehaviorTreeComponent).enabled = v,
          ),
          FieldDefinitions.decimal(
            'ticksPerSecond',
            (c) => (c as BehaviorTreeComponent).ticksPerSecond,
            (c, v) => (c as BehaviorTreeComponent).ticksPerSecond = v,
            min: 0.1,
            max: 60,
          ),
          FieldDefinition(
            name: 'values',
            kind: FieldTypes.map,
            read: (c) =>
                Map<Object?, Object?>.of((c as BehaviorTreeComponent).values),
            write: (c, v) => (c as BehaviorTreeComponent).values = {
              for (final e in ((v as Map?) ?? const {}).entries)
                '${e.key}': e.value,
            },
          ),
          FieldDefinitions.integer(
            'seed',
            (c) => (c as BehaviorTreeComponent).seed,
            (c, v) => (c as BehaviorTreeComponent).seed = v,
          ),
        ],
      );

  static FieldDefinition _sense(
    String name,
    double Function(SensesComponent c) read,
    void Function(SensesComponent c, double v) write, {
    double? max,
  }) => FieldDefinitions.decimal(
    name,
    (c) => read(c as SensesComponent),
    (c, v) => write(c as SensesComponent, v),
    min: 0,
    max: max,
  );

  /// Definition of [SensesComponent].
  static ComponentDefinition<SensesComponent> get senses =>
      ComponentDefinition<SensesComponent>(
        type: 'SensesComponent',
        hints: const ComponentHints(
          name: 'Senses',
          group: 'AI',
          description: 'Eyes and ears: what the entity notices.',
          icon: Icons.visibility,
          accentColor: _color,
          fieldGroups: {
            'Sight': [
              'looksFor',
              'sightRange',
              'sightAngle',
              'closeRange',
              'eyeHeight',
              'targetHeight',
              'noticeTime',
              'memory',
            ],
            'Hearing': ['hearing'],
          },
          fields: {
            'looksFor': FieldHint(label: 'Looks for'),
            'sightRange': FieldHint(label: 'Range', scrub: ScrubHint()),
            'sightAngle': FieldHint(
              label: 'Angle',
              scrub: ScrubHint(fractionDigits: 0, suffix: '°'),
            ),
            'closeRange': FieldHint(
              label: 'All round within',
              description: 'How near it notices what is behind it too.',
              scrub: ScrubHint(step: 0.5),
            ),
            'eyeHeight': FieldHint(
              label: 'Eyes at',
              description: "How far above its position it looks from.",
              scrub: ScrubHint(step: 0.1),
            ),
            'targetHeight': FieldHint(
              label: 'Looks at',
              description: "How far above a thing's position it looks.",
              scrub: ScrubHint(step: 0.1),
            ),
            'noticeTime': FieldHint(
              label: 'Notices in',
              description:
                  'Seconds until it is sure of something far off; near, a '
                  'third of that.',
              scrub: ScrubHint(step: 0.1, suffix: ' s'),
            ),
            'memory': FieldHint(
              label: 'Remembers',
              description: 'Seconds it knows of what it no longer sees.',
              scrub: ScrubHint(step: 0.5, suffix: ' s'),
            ),
            'hearing': FieldHint(
              label: 'Hearing',
              description: 'Times as far as a noise carries; 0 is deaf.',
              scrub: ScrubHint(step: 0.1),
            ),
          },
        ),
        create: SensesComponent.new,
        fields: [
          FieldDefinition(
            name: 'looksFor',
            kind: FieldTypes.tagRef,
            read: (c) => (c as SensesComponent).looksFor,
            write: (c, v) => (c as SensesComponent).looksFor = v as String,
          ),
          _sense('sightRange', (c) => c.sightRange, (c, v) => c.sightRange = v),
          _sense(
            'sightAngle',
            (c) => c.sightAngle,
            (c, v) => c.sightAngle = v,
            max: 360,
          ),
          _sense('closeRange', (c) => c.closeRange, (c, v) => c.closeRange = v),
          _sense('eyeHeight', (c) => c.eyeHeight, (c, v) => c.eyeHeight = v),
          _sense(
            'targetHeight',
            (c) => c.targetHeight,
            (c, v) => c.targetHeight = v,
          ),
          _sense('noticeTime', (c) => c.noticeTime, (c, v) => c.noticeTime = v),
          _sense('memory', (c) => c.memory, (c, v) => c.memory = v),
          _sense('hearing', (c) => c.hearing, (c, v) => c.hearing = v),
        ],
      );

  /// Definition of [SquadComponent].
  static ComponentDefinition<SquadComponent> get squad =>
      ComponentDefinition<SquadComponent>(
        type: 'SquadComponent',
        hints: const ComponentHints(
          name: 'Squad',
          group: 'AI',
          description:
              'Members of a squad tell each other what they notice, and take '
              'turns.',
          icon: Icons.groups,
          accentColor: _color,
          fields: {
            'squad': FieldHint(label: 'Squad'),
            'shareRange': FieldHint(
              label: 'Tells within',
              description: 'How far off its mates learn what it notices.',
              scrub: ScrubHint(),
            ),
          },
        ),
        create: SquadComponent.new,
        fields: [
          FieldDefinitions.text(
            'squad',
            (c) => (c as SquadComponent).squad,
            (c, v) => (c as SquadComponent).squad = v,
          ),
          FieldDefinitions.decimal(
            'shareRange',
            (c) => (c as SquadComponent).shareRange,
            (c, v) => (c as SquadComponent).shareRange = v,
            min: 0,
          ),
        ],
      );

  /// Every definition here.
  static List<ComponentDefinition> get all => [behaviorTree, senses, squad];
}
