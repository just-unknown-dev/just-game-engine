/// How the 2-D skeleton components are saved and shown in an editor.
library;

import 'dart:ui' show Color;

import 'package:flutter/material.dart' show Icons;

import '../ecs/ecs.dart';
import '../ecs/serialization/field_definitions.dart';
import '../foundation/dimensions.dart';
import 'ik_2d_components.dart';
import 'ragdoll_2d_component.dart';
import 'skeleton_2d_component.dart';
import 'socket_2d_component.dart';
import 'spring_bones_2d_component.dart';

/// The 2-D skeleton components' definitions: [Skeleton2DComponent],
/// [Socket2DComponent], and the IK and springs that pose a skeleton from
/// gameplay ([TwoBoneIK2DComponent], [ChainIK2DComponent],
/// [LookAt2DComponent], [FootPlacement2DComponent],
/// [SpringBones2DComponent]) and the ragdoll it becomes when it goes limp
/// ([Ragdoll2DComponent]).
abstract final class Skeleton2DDefinitions {
  static const _accent = Color(0xFF26A69A);

  static FieldDefinition _number<T extends Component>(
    String name,
    double Function(T c) read,
    void Function(T c, double v) write, {
    double? min,
  }) => FieldDefinition(
    name: name,
    kind: FieldTypes.decimal,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, (v as num).toDouble()),
    min: min,
  );

  static FieldDefinition _text<T extends Component>(
    String name,
    String Function(T c) read,
    void Function(T c, String v) write, {
    FieldType kind = FieldTypes.text,
  }) => FieldDefinition(
    name: name,
    kind: kind,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, v as String? ?? ''),
  );

  static FieldDefinition _int<T extends Component>(
    String name,
    int Function(T c) read,
    void Function(T c, int v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.integer,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, (v as num).toInt()),
  );

  static FieldDefinition _target<T extends Component>(
    String name,
    EntityTarget Function(T c) read,
    void Function(T c, EntityTarget v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.targetOrSelf,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, v as EntityTarget? ?? EntityTarget.none),
  );

  static FieldDefinition _names<T extends Component>(
    String name,
    List<String> Function(T c) read,
    void Function(T c, List<String> v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.list,
    read: (c) => [...read(c as T)],
    write: (c, v) => write(c as T, [
      for (final b in (v as List?) ?? const [])
        if (b is String && b.isNotEmpty) b,
    ]),
  );

  static FieldDefinition _bool<T extends Component>(
    String name,
    bool Function(T c) read,
    void Function(T c, bool v) write,
  ) => FieldDefinitions.boolean(
    name,
    (c) => read(c as T),
    (c, v) => write(c as T, v),
  );

  /// The weight, its parameter and the order every IK job has.
  static List<FieldDefinition> _weighted<T extends Component>(
    double Function(T c) weight,
    void Function(T c, double v) setWeight,
    String Function(T c) param,
    void Function(T c, String v) setParam,
    int Function(T c) order,
    void Function(T c, int v) setOrder,
  ) => [
    FieldDefinition(
      name: 'weight',
      kind: FieldTypes.decimal,
      read: (c) => weight(c as T),
      write: (c, v) => setWeight(c as T, (v as num).toDouble()),
      min: 0,
      max: 1,
    ),
    _text<T>('weightParam', param, setParam),
    _int<T>('order', order, setOrder),
  ];

  static const Map<String, FieldHint> _weightHints = {
    'weight': FieldHint(label: 'Weight'),
    'weightParam': FieldHint(label: 'Weight parameter'),
    'order': FieldHint(label: 'Order'),
  };

  /// [TwoBoneIK2DComponent].
  static ComponentDefinition<TwoBoneIK2DComponent> get twoBoneIK =>
      ComponentDefinition<TwoBoneIK2DComponent>(
        type: 'TwoBoneIK2DComponent',
        id: 'two_bone_ik_2d_5d1e3a07',
        create: TwoBoneIK2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Two Bone IK 2D',
          group: 'Skeleton',
          description:
              "A limb of this (or the parent's) 2-D skeleton bending to put "
              "its last bone's tip on a goal: this entity, or one named.",
          icon: Icons.back_hand_outlined,
          accentColor: _accent,
          fields: {
            'bone': FieldHint(label: 'Last bone'),
            'target': FieldHint(label: 'Goal'),
            'bendPositive': FieldHint(label: 'Bends clockwise'),
            ..._weightHints,
          },
        ),
        fields: [
          _text<TwoBoneIK2DComponent>(
            'bone',
            (c) => c.bone,
            (c, v) => c.bone = v,
          ),
          _target<TwoBoneIK2DComponent>(
            'target',
            (c) => c.target,
            (c, v) => c.target = v,
          ),
          _bool<TwoBoneIK2DComponent>(
            'bendPositive',
            (c) => c.bendPositive,
            (c, v) => c.bendPositive = v,
          ),
          ..._weighted<TwoBoneIK2DComponent>(
            (c) => c.weight,
            (c, v) => c.weight = v,
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
            (c) => c.order,
            (c, v) => c.order = v,
          ),
        ],
      );

  /// [ChainIK2DComponent].
  static ComponentDefinition<ChainIK2DComponent> get chainIK =>
      ComponentDefinition<ChainIK2DComponent>(
        type: 'ChainIK2DComponent',
        id: 'chain_ik_2d_9b47c2e1',
        create: ChainIK2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Chain IK 2D',
          group: 'Skeleton',
          description:
              'A chain of bones — a tail, a tentacle — following a goal.',
          icon: Icons.timeline_rounded,
          accentColor: _accent,
          fields: {
            'rootBone': FieldHint(label: 'First bone'),
            'tipBone': FieldHint(label: 'Last bone'),
            'target': FieldHint(label: 'Goal'),
            'iterations': FieldHint(label: 'Passes'),
            ..._weightHints,
          },
        ),
        fields: [
          _text<ChainIK2DComponent>(
            'rootBone',
            (c) => c.rootBone,
            (c, v) => c.rootBone = v,
          ),
          _text<ChainIK2DComponent>(
            'tipBone',
            (c) => c.tipBone,
            (c, v) => c.tipBone = v,
          ),
          _target<ChainIK2DComponent>(
            'target',
            (c) => c.target,
            (c, v) => c.target = v,
          ),
          _int<ChainIK2DComponent>(
            'iterations',
            (c) => c.iterations,
            (c, v) => c.iterations = v,
          ),
          ..._weighted<ChainIK2DComponent>(
            (c) => c.weight,
            (c, v) => c.weight = v,
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
            (c) => c.order,
            (c, v) => c.order = v,
          ),
        ],
      );

  /// [LookAt2DComponent].
  static ComponentDefinition<LookAt2DComponent> get lookAt =>
      ComponentDefinition<LookAt2DComponent>(
        type: 'LookAt2DComponent',
        id: 'look_at_2d_e3a5f190',
        create: LookAt2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Look At 2D',
          group: 'Skeleton',
          description:
              'Bones of a 2-D skeleton turning to look at something: a head '
              'following the player, the spine sharing the turn.',
          icon: Icons.visibility_outlined,
          accentColor: _accent,
          fields: {
            'bones': FieldHint(label: 'Bones (spine first)'),
            'target': FieldHint(label: 'Look at'),
            'clampDegrees': FieldHint(label: 'Most turn °'),
            ..._weightHints,
          },
        ),
        fields: [
          _names<LookAt2DComponent>(
            'bones',
            (c) => c.bones,
            (c, v) => c.bones = v,
          ),
          _target<LookAt2DComponent>(
            'target',
            (c) => c.target,
            (c, v) => c.target = v,
          ),
          _number<LookAt2DComponent>(
            'clampDegrees',
            (c) => c.clampDegrees,
            (c, v) => c.clampDegrees = v,
            min: 0,
          ),
          ..._weighted<LookAt2DComponent>(
            (c) => c.weight,
            (c, v) => c.weight = v,
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
            (c) => c.order,
            (c, v) => c.order = v,
          ),
        ],
      );

  /// [FootPlacement2DComponent].
  static ComponentDefinition<FootPlacement2DComponent> get footPlacement =>
      ComponentDefinition<FootPlacement2DComponent>(
        type: 'FootPlacement2DComponent',
        id: 'foot_placement_2d_71c0d4b8',
        create: FootPlacement2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Foot Placement 2D',
          group: 'Skeleton',
          description:
              "A 2-D skeleton's feet resting on uneven ground (slopes, "
              'steps), its hips dropping when a foot must reach lower. Needs '
              '2-D physics.',
          icon: Icons.directions_walk_rounded,
          accentColor: _accent,
          fields: {
            'feet': FieldHint(label: 'Foot bones'),
            'hips': FieldHint(label: 'Hips bone'),
            'probeUp': FieldHint(label: 'Look above'),
            'probeDown': FieldHint(label: 'Look below'),
            'footHeight': FieldHint(label: 'Foot height'),
            'maxDrop': FieldHint(label: 'Most hips drop'),
            'layerMask': FieldHint(label: 'Ground layers'),
            'bendPositive': FieldHint(label: 'Knees bend clockwise'),
            ..._weightHints,
          },
        ),
        fields: [
          _names<FootPlacement2DComponent>(
            'feet',
            (c) => c.feet,
            (c, v) => c.feet = v,
          ),
          _text<FootPlacement2DComponent>(
            'hips',
            (c) => c.hips,
            (c, v) => c.hips = v,
          ),
          _number<FootPlacement2DComponent>(
            'probeUp',
            (c) => c.probeUp,
            (c, v) => c.probeUp = v,
            min: 0,
          ),
          _number<FootPlacement2DComponent>(
            'probeDown',
            (c) => c.probeDown,
            (c, v) => c.probeDown = v,
            min: 0,
          ),
          _number<FootPlacement2DComponent>(
            'footHeight',
            (c) => c.footHeight,
            (c, v) => c.footHeight = v,
          ),
          _number<FootPlacement2DComponent>(
            'maxDrop',
            (c) => c.maxDrop,
            (c, v) => c.maxDrop = v,
            min: 0,
          ),
          _int<FootPlacement2DComponent>(
            'layerMask',
            (c) => c.layerMask,
            (c, v) => c.layerMask = v,
          ),
          _bool<FootPlacement2DComponent>(
            'bendPositive',
            (c) => c.bendPositive,
            (c, v) => c.bendPositive = v,
          ),
          ..._weighted<FootPlacement2DComponent>(
            (c) => c.weight,
            (c, v) => c.weight = v,
            (c) => c.weightParam,
            (c, v) => c.weightParam = v,
            (c) => c.order,
            (c, v) => c.order = v,
          ),
        ],
      );

  /// [SpringBones2DComponent].
  static ComponentDefinition<SpringBones2DComponent> get springBones =>
      ComponentDefinition<SpringBones2DComponent>(
        type: 'SpringBones2DComponent',
        id: 'spring_bones_2d_2fa86c3d',
        create: SpringBones2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Spring Bones 2D',
          group: 'Skeleton',
          description:
              'Bones of a 2-D skeleton that swing and spring back as it '
              'moves: ears, hair, a belly, a tail.',
          icon: Icons.waves_rounded,
          accentColor: _accent,
          fields: {
            'chains': FieldHint(label: 'First bones'),
            'stiffness': FieldHint(label: 'Stiffness'),
            'drag': FieldHint(label: 'Drag'),
            'gravity': FieldHint(label: 'Gravity'),
            'resetDistance': FieldHint(label: 'Teleport distance'),
            'weight': FieldHint(label: 'Weight'),
          },
        ),
        fields: [
          _names<SpringBones2DComponent>(
            'chains',
            (c) => c.chains,
            (c, v) => c.chains = v,
          ),
          _number<SpringBones2DComponent>(
            'stiffness',
            (c) => c.stiffness,
            (c, v) => c.stiffness = v,
            min: 0,
          ),
          _number<SpringBones2DComponent>(
            'drag',
            (c) => c.drag,
            (c, v) => c.drag = v,
            min: 0,
          ),
          _number<SpringBones2DComponent>(
            'gravity',
            (c) => c.gravity,
            (c, v) => c.gravity = v,
          ),
          _number<SpringBones2DComponent>(
            'resetDistance',
            (c) => c.resetDistance,
            (c, v) => c.resetDistance = v,
            min: 0,
          ),
          _number<SpringBones2DComponent>(
            'weight',
            (c) => c.weight,
            (c, v) => c.weight = v,
            min: 0,
          ),
        ],
      );

  /// [Ragdoll2DComponent].
  static ComponentDefinition<Ragdoll2DComponent> get ragdoll =>
      ComponentDefinition<Ragdoll2DComponent>(
        type: 'Ragdoll2DComponent',
        id: 'ragdoll_2d_c41b9e76',
        create: Ragdoll2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Ragdoll 2D',
          group: 'Skeleton',
          description:
              "Lets a 2-D skeleton go limp (gameplay calls goLimp): its bones "
              'become bodies joined by hinges until it gets up (recover). '
              'Nothing of it exists until then. Needs 2-D physics.',
          icon: Icons.airline_seat_flat_rounded,
          accentColor: _accent,
          fields: {
            'bones': FieldHint(label: 'Bones (empty: all)'),
            'radius': FieldHint(label: 'Thickness'),
            'mass': FieldHint(label: 'Mass'),
            'limitDegrees': FieldHint(label: 'Joints bend °'),
            'friction': FieldHint(label: 'Friction'),
            'layer': FieldHint(label: 'Physics layer'),
            'blendIn': FieldHint(label: 'Blend in (s)'),
            'getUpSeconds': FieldHint(label: 'Get up (s)'),
            'recoverTrigger': FieldHint(label: 'Get-up trigger'),
          },
        ),
        fields: [
          _names<Ragdoll2DComponent>(
            'bones',
            (c) => c.bones,
            (c, v) => c.bones = v,
          ),
          _number<Ragdoll2DComponent>(
            'radius',
            (c) => c.radius,
            (c, v) => c.radius = v,
            min: 0.1,
          ),
          _number<Ragdoll2DComponent>(
            'mass',
            (c) => c.mass,
            (c, v) => c.mass = v,
            min: 0.001,
          ),
          _number<Ragdoll2DComponent>(
            'limitDegrees',
            (c) => c.limitDegrees,
            (c, v) => c.limitDegrees = v,
            min: 0,
          ),
          _number<Ragdoll2DComponent>(
            'friction',
            (c) => c.friction,
            (c, v) => c.friction = v,
            min: 0,
          ),
          _int<Ragdoll2DComponent>(
            'layer',
            (c) => c.layer,
            (c, v) => c.layer = v,
          ),
          _number<Ragdoll2DComponent>(
            'blendIn',
            (c) => c.blendIn,
            (c, v) => c.blendIn = v,
            min: 0,
          ),
          _number<Ragdoll2DComponent>(
            'getUpSeconds',
            (c) => c.getUpSeconds,
            (c, v) => c.getUpSeconds = v,
            min: 0,
          ),
          _text<Ragdoll2DComponent>(
            'recoverTrigger',
            (c) => c.recoverTrigger,
            (c, v) => c.recoverTrigger = v,
          ),
        ],
      );

  /// [Skeleton2DComponent].
  static ComponentDefinition<Skeleton2DComponent>
  get skeleton => ComponentDefinition<Skeleton2DComponent>(
    type: 'Skeleton2DComponent',
    id: 'skeleton_2d_3c9e71a4',
    create: Skeleton2DComponent.new,
    hints: const ComponentHints(
      dimensions: Dimensions.twoD,
      name: 'Skeleton 2D',
      group: 'Rendering',
      description:
          'A 2-D character of parts on bones (.skeleton2d.json), posed by '
          'its clips; an animator plays them through states and layers.',
      icon: Icons.accessibility_new_rounded,
      accentColor: _accent,
      fields: {
        'skeleton': FieldHint(
          label: 'Skeleton',
          fileExtensions: ['skeleton2d.json'],
        ),
        'skin': FieldHint(label: 'Skin'),
        'clip': FieldHint(label: 'Clip (no animator)'),
        'speed': FieldHint(label: 'Speed'),
        'playing': FieldHint(label: 'Playing'),
        'flipX': FieldHint(label: 'Faces left'),
        'tint': FieldHint(label: 'Tint'),
        'scale': FieldHint(label: 'Pixels per unit'),
        'layer': FieldHint(label: 'Layer'),
        'zOrder': FieldHint(label: 'Order'),
        'pixelArt': FieldHint(label: 'Pixel art'),
        'castsShadows': FieldHint(label: 'Casts shadows'),
      },
    ),
    fields: [
      _text<Skeleton2DComponent>(
        'skeleton',
        (c) => c.skeleton,
        (c, v) => c.skeleton = v,
        kind: FieldTypes.assetRef,
      ),
      _text<Skeleton2DComponent>('skin', (c) => c.skin, (c, v) => c.skin = v),
      _text<Skeleton2DComponent>('clip', (c) => c.clip, (c, v) => c.clip = v),
      _number<Skeleton2DComponent>(
        'speed',
        (c) => c.speed,
        (c, v) => c.speed = v,
      ),
      FieldDefinitions.boolean(
        'playing',
        (c) => (c as Skeleton2DComponent).playing,
        (c, v) => (c as Skeleton2DComponent).playing = v,
      ),
      FieldDefinitions.boolean(
        'flipX',
        (c) => (c as Skeleton2DComponent).flipX,
        (c, v) => (c as Skeleton2DComponent).flipX = v,
      ),
      FieldDefinition(
        name: 'tint',
        kind: FieldTypes.color,
        read: (c) => (c as Skeleton2DComponent).tint,
        write: (c, v) => (c as Skeleton2DComponent).tint = v as Color?,
      ),
      _number<Skeleton2DComponent>(
        'scale',
        (c) => c.scale,
        (c, v) => c.scale = v,
        min: 0.001,
      ),
      _int<Skeleton2DComponent>('layer', (c) => c.layer, (c, v) => c.layer = v),
      _int<Skeleton2DComponent>(
        'zOrder',
        (c) => c.zOrder,
        (c, v) => c.zOrder = v,
      ),
      FieldDefinitions.boolean(
        'pixelArt',
        (c) => (c as Skeleton2DComponent).pixelArt,
        (c, v) => (c as Skeleton2DComponent).pixelArt = v,
      ),
      FieldDefinitions.boolean(
        'castsShadows',
        (c) => (c as Skeleton2DComponent).castsShadows,
        (c, v) => (c as Skeleton2DComponent).castsShadows = v,
      ),
    ],
  );

  /// [Socket2DComponent].
  static ComponentDefinition<Socket2DComponent> get socket =>
      ComponentDefinition<Socket2DComponent>(
        type: 'Socket2DComponent',
        id: 'socket_2d_a8f45e20',
        create: Socket2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Socket 2D',
          group: 'Rendering',
          description:
              "Keeps this entity on a bone of its parent's 2-D skeleton: a "
              'sword in a hand, a hitbox on a club.',
          icon: Icons.push_pin_outlined,
          accentColor: _accent,
          fields: {'bone': FieldHint(label: 'Bone')},
        ),
        fields: [
          _text<Socket2DComponent>('bone', (c) => c.bone, (c, v) => c.bone = v),
        ],
      );

  /// Every 2-D skeleton component, in the order an editor lists them.
  static List<ComponentDefinition> get all => [
    skeleton,
    socket,
    twoBoneIK,
    chainIK,
    lookAt,
    footPlacement,
    springBones,
    ragdoll,
  ];
}
