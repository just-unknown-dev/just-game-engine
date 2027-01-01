/// How the 3-D skeleton components — IK, spring bones, face shapes,
/// ragdolls — are saved and shown in an editor.
library;

import 'package:flutter/material.dart' show Color, Icons;

import '../../../ecs/ecs.dart';
import '../../../foundation/dimensions.dart';
import 'ik_3d_components.dart';
import 'morph_targets_3d_component.dart';
import 'ragdoll_3d_component.dart';
import 'spring_bones_3d_component.dart';

/// The 3-D skeleton components' definitions: the IK
/// ([TwoBoneIK3DComponent], [ChainIK3DComponent], [LookAt3DComponent],
/// [FootPlacement3DComponent]), [SpringBones3DComponent],
/// [MorphTargets3DComponent] and [Ragdoll3DComponent].
abstract final class Skeleton3DDefinitions {
  static const _hint = ScrubHint(step: 0.05, fractionDigits: 2);
  static const _metres = ScrubHint(step: 0.01, fractionDigits: 2, suffix: 'm');
  static const _accent = Color(0xFF26A69A);

  static FieldDefinition _number<T extends Component>(
    String name,
    double Function(T c) read,
    void Function(T c, double v) write, {
    double? min,
    double? max,
  }) => FieldDefinition(
    name: name,
    kind: FieldTypes.decimal,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, (v as num).toDouble()),
    min: min,
    max: max,
  );

  static FieldDefinition _text<T extends Component>(
    String name,
    String Function(T c) read,
    void Function(T c, String v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.text,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, v as String? ?? ''),
  );

  static FieldDefinition _target<T extends Component>(
    String name,
    EntityTarget Function(T c) read,
    void Function(T c, EntityTarget v) write, {
    bool self = false,
  }) => FieldDefinition(
    name: name,
    kind: self ? FieldTypes.targetOrSelf : FieldTypes.target,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, v as EntityTarget? ?? EntityTarget.none),
  );

  static FieldDefinition _order<T extends Component>(
    int Function(T c) read,
    void Function(T c, int v) write,
  ) => FieldDefinition(
    name: 'order',
    kind: FieldTypes.integer,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, (v as num).toInt()),
  );

  /// [TwoBoneIK3DComponent].
  static ComponentDefinition<TwoBoneIK3DComponent> get twoBone =>
      ComponentDefinition<TwoBoneIK3DComponent>(
        type: 'TwoBoneIK3DComponent',
        id: 'two_bone_ik_3d_6a1e9c42',
        create: TwoBoneIK3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Two-Bone IK',
          group: 'IK',
          description:
              'A limb of two bones reaching a goal: a hand to a ledge, a '
              'foot to a step.',
          icon: Icons.back_hand_outlined,
          accentColor: _accent,
          fields: {
            'bone': FieldHint(label: 'Tip bone'),
            'target': FieldHint(label: 'Goal'),
            'pole': FieldHint(label: 'Bend toward'),
            'weight': FieldHint(label: 'Weight', scrub: _hint),
            'weightParam': FieldHint(label: 'Weight parameter'),
            'rotationWeight': FieldHint(label: 'Turn with goal', scrub: _hint),
            'order': FieldHint(label: 'Order'),
          },
        ),
        fields: [
          _text<TwoBoneIK3DComponent>(
            'bone',
            (c) => c.bone,
            (c, v) => c.bone = v,
          ),
          _target<TwoBoneIK3DComponent>(
            'target',
            (c) => c.target,
            (c, v) => c.target = v,
            self: true,
          ),
          _target<TwoBoneIK3DComponent>(
            'pole',
            (c) => c.pole,
            (c, v) => c.pole = v,
          ),
          _number<TwoBoneIK3DComponent>(
            'weight',
            (c) => c.weight,
            (c, v) => c.weight = v,
            min: 0,
            max: 1,
          ),
          _text<TwoBoneIK3DComponent>(
            'weightParam',
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
          ),
          _number<TwoBoneIK3DComponent>(
            'rotationWeight',
            (c) => c.rotationWeight,
            (c, v) => c.rotationWeight = v,
            min: 0,
            max: 1,
          ),
          _order<TwoBoneIK3DComponent>((c) => c.order, (c, v) => c.order = v),
        ],
      );

  /// [ChainIK3DComponent].
  static ComponentDefinition<ChainIK3DComponent> get chain =>
      ComponentDefinition<ChainIK3DComponent>(
        type: 'ChainIK3DComponent',
        id: 'chain_ik_3d_3f7d2b18',
        create: ChainIK3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Chain IK',
          group: 'IK',
          description: 'A chain of bones following a goal: a tail, a tentacle.',
          icon: Icons.linear_scale_rounded,
          accentColor: _accent,
          fields: {
            'rootBone': FieldHint(label: 'First bone'),
            'tipBone': FieldHint(label: 'Last bone'),
            'target': FieldHint(label: 'Goal'),
            'solver': FieldHint(label: 'Solver'),
            'iterations': FieldHint(label: 'Passes'),
            'weight': FieldHint(label: 'Weight', scrub: _hint),
            'weightParam': FieldHint(label: 'Weight parameter'),
            'order': FieldHint(label: 'Order'),
          },
        ),
        fields: [
          _text<ChainIK3DComponent>(
            'rootBone',
            (c) => c.rootBone,
            (c, v) => c.rootBone = v,
          ),
          _text<ChainIK3DComponent>(
            'tipBone',
            (c) => c.tipBone,
            (c, v) => c.tipBone = v,
          ),
          _target<ChainIK3DComponent>(
            'target',
            (c) => c.target,
            (c, v) => c.target = v,
            self: true,
          ),
          FieldDefinition(
            name: 'solver',
            kind: const EnumFieldType(
              ChainIK3DSolver.values,
              fallback: ChainIK3DSolver.fabrik,
              id: 'ik3d.solver',
            ),
            read: (c) => (c as ChainIK3DComponent).solver,
            write: (c, v) =>
                (c as ChainIK3DComponent).solver = v as ChainIK3DSolver,
          ),
          FieldDefinition(
            name: 'iterations',
            kind: FieldTypes.integer,
            read: (c) => (c as ChainIK3DComponent).iterations,
            write: (c, v) =>
                (c as ChainIK3DComponent).iterations = (v as num).toInt(),
            min: 1,
            max: 64,
          ),
          _number<ChainIK3DComponent>(
            'weight',
            (c) => c.weight,
            (c, v) => c.weight = v,
            min: 0,
            max: 1,
          ),
          _text<ChainIK3DComponent>(
            'weightParam',
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
          ),
          _order<ChainIK3DComponent>((c) => c.order, (c, v) => c.order = v),
        ],
      );

  /// [LookAt3DComponent].
  static ComponentDefinition<LookAt3DComponent> get lookAt =>
      ComponentDefinition<LookAt3DComponent>(
        type: 'LookAt3DComponent',
        id: 'look_at_3d_9c4b70e5',
        create: LookAt3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Look At',
          group: 'IK',
          description:
              'The head, and the spine and neck a share each, turned to look '
              'at a target.',
          icon: Icons.visibility_outlined,
          accentColor: _accent,
          fields: {
            'target': FieldHint(label: 'Look at'),
            'bones': FieldHint(label: 'Bones (spine first)'),
            'clampDegrees': FieldHint(
              label: 'At most',
              scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: '°'),
            ),
            'maxAngleDegrees': FieldHint(
              label: 'Within',
              description:
                  'How far round from where the body faces it looks; a '
                  'target further round (behind) is let go.',
              scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: '°'),
            ),
            'maxDistance': FieldHint(
              label: 'Up to',
              description:
                  'How near a target must be, metres; 0 for any distance.',
              scrub: ScrubHint(step: 0.1, fractionDigits: 1, suffix: 'm'),
            ),
            'smoothing': FieldHint(
              label: 'Smoothing',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 's'),
            ),
            'weight': FieldHint(label: 'Weight', scrub: _hint),
            'weightParam': FieldHint(label: 'Weight parameter'),
            'order': FieldHint(label: 'Order'),
          },
        ),
        fields: [
          _target<LookAt3DComponent>(
            'target',
            (c) => c.target,
            (c, v) => c.target = v,
          ),
          FieldDefinition(
            name: 'bones',
            kind: FieldTypes.list,
            read: (c) => [...(c as LookAt3DComponent).bones],
            write: (c, v) => (c as LookAt3DComponent).bones = [
              for (final b in (v as List?) ?? const [])
                if (b is String && b.isNotEmpty) b,
            ],
          ),
          _number<LookAt3DComponent>(
            'clampDegrees',
            (c) => c.clampDegrees,
            (c, v) => c.clampDegrees = v,
            min: 0,
            max: 180,
          ),
          _number<LookAt3DComponent>(
            'maxAngleDegrees',
            (c) => c.maxAngleDegrees,
            (c, v) => c.maxAngleDegrees = v,
            min: 0,
            max: 180,
          ),
          _number<LookAt3DComponent>(
            'maxDistance',
            (c) => c.maxDistance,
            (c, v) => c.maxDistance = v,
            min: 0,
          ),
          _number<LookAt3DComponent>(
            'smoothing',
            (c) => c.smoothing,
            (c, v) => c.smoothing = v,
            min: 0,
          ),
          _number<LookAt3DComponent>(
            'weight',
            (c) => c.weight,
            (c, v) => c.weight = v,
            min: 0,
            max: 1,
          ),
          _text<LookAt3DComponent>(
            'weightParam',
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
          ),
          _order<LookAt3DComponent>((c) => c.order, (c, v) => c.order = v),
        ],
      );

  /// [FootPlacement3DComponent].
  static ComponentDefinition<FootPlacement3DComponent> get footPlacement =>
      ComponentDefinition<FootPlacement3DComponent>(
        type: 'FootPlacement3DComponent',
        id: 'foot_placement_3d_2e8a5d71',
        create: FootPlacement3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Foot Placement',
          group: 'IK',
          description:
              'Feet on uneven ground: each foot on what is under it, the hips '
              'lowered to reach, each foot tilted to the slope.',
          icon: Icons.stairs_outlined,
          accentColor: _accent,
          fields: {
            'probeUp': FieldHint(label: 'Look above', scrub: _metres),
            'probeDown': FieldHint(label: 'Look below', scrub: _metres),
            'maxPelvisDrop': FieldHint(
              label: 'Hips down at most',
              scrub: _metres,
            ),
            'alignToGround': FieldHint(label: 'Tilt to the ground'),
            'maxTilt': FieldHint(
              label: 'Tilt at most',
              scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: '°'),
            ),
            'smoothing': FieldHint(
              label: 'Smoothing',
              scrub: ScrubHint(step: 0.01, fractionDigits: 2, suffix: 's'),
            ),
            'weight': FieldHint(label: 'Weight', scrub: _hint),
            'weightParam': FieldHint(label: 'Weight parameter'),
            'order': FieldHint(label: 'Order'),
          },
        ),
        fields: [
          _number<FootPlacement3DComponent>(
            'probeUp',
            (c) => c.probeUp,
            (c, v) => c.probeUp = v,
            min: 0,
          ),
          _number<FootPlacement3DComponent>(
            'probeDown',
            (c) => c.probeDown,
            (c, v) => c.probeDown = v,
            min: 0,
          ),
          _number<FootPlacement3DComponent>(
            'maxPelvisDrop',
            (c) => c.maxPelvisDrop,
            (c, v) => c.maxPelvisDrop = v,
            min: 0,
          ),
          FieldDefinition(
            name: 'alignToGround',
            kind: FieldTypes.boolean,
            read: (c) => (c as FootPlacement3DComponent).alignToGround,
            write: (c, v) =>
                (c as FootPlacement3DComponent).alignToGround = v as bool,
          ),
          _number<FootPlacement3DComponent>(
            'maxTilt',
            (c) => c.maxTilt,
            (c, v) => c.maxTilt = v,
            min: 0,
            max: 90,
          ),
          _number<FootPlacement3DComponent>(
            'smoothing',
            (c) => c.smoothing,
            (c, v) => c.smoothing = v,
            min: 0,
          ),
          _number<FootPlacement3DComponent>(
            'weight',
            (c) => c.weight,
            (c, v) => c.weight = v,
            min: 0,
            max: 1,
          ),
          _text<FootPlacement3DComponent>(
            'weightParam',
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
          ),
          _order<FootPlacement3DComponent>(
            (c) => c.order,
            (c, v) => c.order = v,
          ),
        ],
      );

  /// [SpringBones3DComponent].
  static ComponentDefinition<SpringBones3DComponent> get springBones =>
      ComponentDefinition<SpringBones3DComponent>(
        type: 'SpringBones3DComponent',
        id: 'spring_bones_3d_4f81d2a6',
        create: SpringBones3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Spring Bones',
          group: 'Skeleton',
          description:
              "Hair, tails and cloth that swing: the model rig's springs, "
              'pulled back toward the clips, down by gravity, and out of its '
              'colliders.',
          icon: Icons.waves_rounded,
          accentColor: _accent,
          fields: {
            'springs': FieldHint(label: 'Springs (empty: all)'),
            'weight': FieldHint(label: 'Weight', scrub: _hint),
            'weightParam': FieldHint(label: 'Weight parameter'),
            'gravityScale': FieldHint(label: 'Gravity ×', scrub: _hint),
            'resetDistance': FieldHint(
              label: 'Start again past',
              scrub: _metres,
            ),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'springs',
            kind: FieldTypes.list,
            read: (c) => [...(c as SpringBones3DComponent).springs],
            write: (c, v) => (c as SpringBones3DComponent).springs = [
              for (final s in (v as List?) ?? const [])
                if (s is String && s.isNotEmpty) s,
            ],
          ),
          _number<SpringBones3DComponent>(
            'weight',
            (c) => c.weight,
            (c, v) => c.weight = v,
            min: 0,
            max: 1,
          ),
          _text<SpringBones3DComponent>(
            'weightParam',
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
          ),
          _number<SpringBones3DComponent>(
            'gravityScale',
            (c) => c.gravityScale,
            (c, v) => c.gravityScale = v,
          ),
          _number<SpringBones3DComponent>(
            'resetDistance',
            (c) => c.resetDistance,
            (c, v) => c.resetDistance = v,
            min: 0,
          ),
        ],
      );

  /// [MorphTargets3DComponent].
  static ComponentDefinition<MorphTargets3DComponent> get morphTargets =>
      ComponentDefinition<MorphTargets3DComponent>(
        type: 'MorphTargets3DComponent',
        id: 'morph_targets_3d_b37e0c94',
        create: MorphTargets3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Face Shapes',
          group: 'Skeleton',
          description:
              "The model's morph targets set by name: an expression from its "
              'rig, weights of its own, weights from animator parameters.',
          icon: Icons.face_retouching_natural,
          accentColor: _accent,
          fields: {
            'weights': FieldHint(label: 'Weights (target: 0–1)'),
            'params': FieldHint(label: 'From parameters (target: parameter)'),
            'expression': FieldHint(label: 'Expression'),
            'expressionWeight': FieldHint(
              label: 'Expression weight',
              scrub: _hint,
            ),
            'expressionParam': FieldHint(label: 'Expression parameter'),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'weights',
            kind: FieldTypes.map,
            read: (c) => {...(c as MorphTargets3DComponent).weights},
            write: (c, v) => (c as MorphTargets3DComponent).weights = {
              for (final e in ((v as Map?) ?? const {}).entries)
                if (e.value is num) '${e.key}': (e.value as num).toDouble(),
            },
          ),
          FieldDefinition(
            name: 'params',
            kind: FieldTypes.map,
            read: (c) => {...(c as MorphTargets3DComponent).params},
            write: (c, v) => (c as MorphTargets3DComponent).params = {
              for (final e in ((v as Map?) ?? const {}).entries)
                if (e.value is String) '${e.key}': e.value as String,
            },
          ),
          _text<MorphTargets3DComponent>(
            'expression',
            (c) => c.expression,
            (c, v) => c.expression = v,
          ),
          _number<MorphTargets3DComponent>(
            'expressionWeight',
            (c) => c.expressionWeight,
            (c, v) => c.expressionWeight = v,
            min: 0,
            max: 1,
          ),
          _text<MorphTargets3DComponent>(
            'expressionParam',
            (c) => c.expressionParam,
            (c, v) => c.expressionParam = v,
          ),
        ],
      );

  /// [Ragdoll3DComponent].
  static ComponentDefinition<Ragdoll3DComponent> get ragdoll =>
      ComponentDefinition<Ragdoll3DComponent>(
        type: 'Ragdoll3DComponent',
        id: 'ragdoll_3d_6a1f93c2',
        create: Ragdoll3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Ragdoll',
          group: 'Skeleton',
          description:
              'A humanoid that can go limp and get up: a ragdoll made from '
              'its bones when it falls (3-D physics).',
          icon: Icons.accessibility_new_rounded,
          accentColor: _accent,
          fields: {
            'mass': FieldHint(
              label: 'Mass',
              scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: 'kg'),
            ),
            'layer': FieldHint(label: 'Layer'),
            'blendIn': FieldHint(
              label: 'Falls in',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 's'),
            ),
            'getUpSeconds': FieldHint(
              label: 'Gets up in',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 's'),
            ),
            'recoverTrigger': FieldHint(label: 'Get-up trigger'),
            'faceUpParam': FieldHint(label: 'Face-up parameter'),
          },
        ),
        fields: [
          _number<Ragdoll3DComponent>(
            'mass',
            (c) => c.mass,
            (c, v) => c.mass = v,
            min: 1,
          ),
          FieldDefinition(
            name: 'layer',
            kind: FieldTypes.integer,
            read: (c) => (c as Ragdoll3DComponent).layer,
            write: (c, v) =>
                (c as Ragdoll3DComponent).layer = (v as num).toInt(),
            min: 0,
            max: 15,
          ),
          _number<Ragdoll3DComponent>(
            'blendIn',
            (c) => c.blendIn,
            (c, v) => c.blendIn = v,
            min: 0,
          ),
          _number<Ragdoll3DComponent>(
            'getUpSeconds',
            (c) => c.getUpSeconds,
            (c, v) => c.getUpSeconds = v,
            min: 0,
          ),
          _text<Ragdoll3DComponent>(
            'recoverTrigger',
            (c) => c.recoverTrigger,
            (c, v) => c.recoverTrigger = v,
          ),
          _text<Ragdoll3DComponent>(
            'faceUpParam',
            (c) => c.faceUpParam,
            (c, v) => c.faceUpParam = v,
          ),
        ],
      );

  /// Every 3-D skeleton component, in the order an editor lists them.
  static List<ComponentDefinition> get all => [
    twoBone,
    chain,
    lookAt,
    footPlacement,
    springBones,
    morphTargets,
    ragdoll,
  ];
}
