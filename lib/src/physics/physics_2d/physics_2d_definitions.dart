/// How the 2-D physics components are saved and shown in an editor — laid
/// out as the 3-D ones are, field for field.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart';
import 'package:just_physics_engine/just_physics_engine.dart';

import '../../foundation/dimensions.dart';
import 'joint_2d_components.dart';
import 'physics_2d_components.dart';
import '../../ecs/ecs.dart';
import 'collider_2d_geometry.dart';
import '../physics_definitions.dart';

/// The definitions of [RigidBody2DComponent], [Collider2DComponent], [CharacterBody2DComponent] and the
/// 2-D joints. Each is `Dimensions.twoD`, in the `Physics` group.
abstract final class Physics2DDefinitions {
  static const String _group = 'Physics';
  static const Color _accent = Color(0xFFFF7043);
  static const _plain = ScrubHint(step: 0.05, fractionDigits: 2);

  static const _bodyType = EnumFieldType(
    Body2DType.values,
    fallback: Body2DType.dynamic,
    id: 'enum.bodyType',
  );

  /// [RigidBody2DComponent], saved as `RigidBody2DComponent`.
  static ComponentDefinition<RigidBody2DComponent>
  get rigidBody => ComponentDefinition<RigidBody2DComponent>(
    type: 'RigidBody2DComponent',
    create: RigidBody2DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.twoD,
      name: 'Rigid Body 2D',
      group: _group,
      description:
          'Simulates the entity: gravity, forces and collisions. Its shape is a Collider 2D.',
      icon: Icons.sports_basketball,
      accentColor: _accent,
      fieldGroups: const {
        'Body': ['bodyType', 'mass', 'layer', 'collidesWith', 'isSensor'],
        'Surface': ['friction', 'restitution'],
        'Motion': [
          'gravityScale',
          'linearDamping',
          'angularDamping',
          'continuousCollision',
          'canSleep',
          'lockRotation',
          'initialVelocity',
          'initialAngularVelocity',
        ],
        'Advanced': ['groupIndex'],
      },
      foldedGroups: const {'Advanced'},
      fields: {
        'bodyType': const FieldHint(
          label: 'Body type',
          description: PhysicsDefinitions.bodyTypeDescription,
        ),
        'mass': FieldHint(
          label: 'Mass',
          description:
              'How heavy it is, in kg: how hard it pushes, and how hard it is '
              'to push. 0 works it out from the collider.',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 2, suffix: 'kg'),
          visibleWhen: (c) => (c as RigidBody2DComponent).isDynamic,
        ),
        'layer': const FieldHint(
          label: 'Layer',
          description: PhysicsDefinitions.layerDescription,
        ),
        'collidesWith': const FieldHint(
          label: 'Collides with',
          description: collidesWithDescription,
        ),
        'isSensor': const FieldHint(
          label: 'Sensor',
          description: PhysicsDefinitions.sensorDescription,
        ),
        'friction': FieldHint(
          label: 'Friction',
          description: PhysicsDefinitions.frictionDescription,
          slider: true,
          scrub: _plain,
          visibleWhen: (c) => !(c as RigidBody2DComponent).isSensor,
        ),
        'restitution': FieldHint(
          label: 'Bounciness',
          description: PhysicsDefinitions.restitutionDescription,
          slider: true,
          scrub: _plain,
          visibleWhen: (c) => !(c as RigidBody2DComponent).isSensor,
        ),
        'gravityScale': FieldHint(
          label: 'Gravity scale',
          description: PhysicsDefinitions.gravityScaleDescription,
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2, suffix: '×'),
          visibleWhen: (c) => (c as RigidBody2DComponent).isDynamic,
        ),
        'linearDamping': FieldHint(
          label: 'Linear damping',
          description: PhysicsDefinitions.linearDampingDescription,
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2, suffix: '/s'),
          visibleWhen: (c) => (c as RigidBody2DComponent).isDynamic,
        ),
        'angularDamping': FieldHint(
          label: 'Angular damping',
          description: 'As linear damping, for its spin.',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2, suffix: '/s'),
          visibleWhen: (c) => (c as RigidBody2DComponent).isDynamic,
        ),
        'continuousCollision': FieldHint(
          label: 'Continuous',
          description: PhysicsDefinitions.continuousDescription,
          visibleWhen: (c) => (c as RigidBody2DComponent).isDynamic,
        ),
        'canSleep': FieldHint(
          label: 'Can sleep',
          description: PhysicsDefinitions.canSleepDescription,
          visibleWhen: (c) => !(c as RigidBody2DComponent).isStatic,
        ),
        'lockRotation': FieldHint(
          label: 'Lock rotation',
          description: PhysicsDefinitions.lockRotationDescription,
          visibleWhen: (c) => !(c as RigidBody2DComponent).isStatic,
        ),
        'initialVelocity': FieldHint(
          label: 'Start velocity',
          description:
              'The velocity it starts with: a thrown crate, a platform already on its way.',
          visibleWhen: (c) => !(c as RigidBody2DComponent).isStatic,
        ),
        'initialAngularVelocity': FieldHint(
          label: 'Start spin',
          description: 'The spin it starts with, in degrees per second.',
          unit: AngleUnit.degrees,
          scrub: const ScrubHint(step: 5, fractionDigits: 0, suffix: '°/s'),
          visibleWhen: (c) => !(c as RigidBody2DComponent).isStatic,
        ),
        'groupIndex': const FieldHint(
          label: 'Group',
          description:
              'Bodies in the same positive group always collide; in the same '
              'negative group never do. 0 leaves it to the layers.',
          scrub: ScrubHint(integer: true),
        ),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'bodyType',
        kind: _bodyType,
        read: (c) => (c as RigidBody2DComponent).bodyType,
        write: (c, v) => (c as RigidBody2DComponent).bodyType = v as Body2DType,
      ),
      _d<RigidBody2DComponent>(
        'mass',
        (c) => c.mass,
        (c, v) => c.mass = v,
        min: 0,
      ),
      FieldDefinition(
        name: 'layer',
        kind: PhysicsDefinitions.layerType,
        read: (c) => (c as RigidBody2DComponent).layer,
        write: (c, v) =>
            (c as RigidBody2DComponent).layer = (v as num).toInt().clamp(0, 15),
      ),
      FieldDefinition(
        name: 'collidesWith',
        kind: PhysicsDefinitions.layerMaskType,
        read: (c) => (c as RigidBody2DComponent).collidesWith,
        write: (c, v) => (c as RigidBody2DComponent).collidesWith = v == null
            ? null
            : (v as num).toInt() & 0xFFFF,
      ),
      _b<RigidBody2DComponent>(
        'isSensor',
        (c) => c.isSensor,
        (c, v) => c.isSensor = v,
      ),
      _d<RigidBody2DComponent>(
        'friction',
        (c) => c.friction,
        (c, v) => c.friction = v,
        min: 0,
        max: 1,
      ),
      _d<RigidBody2DComponent>(
        'restitution',
        (c) => c.restitution,
        (c, v) => c.restitution = v,
        min: 0,
        max: 1,
      ),
      _d<RigidBody2DComponent>(
        'gravityScale',
        (c) => c.gravityScale,
        (c, v) => c.gravityScale = v,
      ),
      _d<RigidBody2DComponent>(
        'linearDamping',
        (c) => c.linearDamping,
        (c, v) => c.linearDamping = v,
        min: 0,
      ),
      _d<RigidBody2DComponent>(
        'angularDamping',
        (c) => c.angularDamping,
        (c, v) => c.angularDamping = v,
        min: 0,
      ),
      _b<RigidBody2DComponent>(
        'continuousCollision',
        (c) => c.continuousCollision,
        (c, v) => c.continuousCollision = v,
      ),
      _b<RigidBody2DComponent>(
        'canSleep',
        (c) => c.canSleep,
        (c, v) => c.canSleep = v,
      ),
      _b<RigidBody2DComponent>(
        'lockRotation',
        (c) => c.lockRotation,
        (c, v) => c.lockRotation = v,
      ),
      _o<RigidBody2DComponent>(
        'initialVelocity',
        (c) => c.initialVelocity,
        (c, v) => c.initialVelocity = v,
      ),
      _d<RigidBody2DComponent>(
        'initialAngularVelocity',
        (c) => c.initialAngularVelocity,
        (c, v) => c.initialAngularVelocity = v,
      ),
      FieldDefinition(
        name: 'groupIndex',
        kind: FieldTypes.integer,
        read: (c) => (c as RigidBody2DComponent).groupIndex,
        write: (c, v) =>
            (c as RigidBody2DComponent).groupIndex = (v as num).toInt(),
      ),
    ],
  );

  /// [Collider2DComponent], saved as `Collider2DComponent`.
  static ComponentDefinition<Collider2DComponent> get collider {
    bool shapeIs(Component c, Set<Collider2DShape> shapes) =>
        shapes.contains((c as Collider2DComponent).shape);
    return ComponentDefinition<Collider2DComponent>(
      type: 'Collider2DComponent',
      create: Collider2DComponent.new,
      extent: const _Collider2DExtent(),
      hints: ComponentHints(
        dimensions: Dimensions.twoD,
        name: 'Collider 2D',
        group: _group,
        description:
            "The shape of the entity's body; without a Rigid Body 2D, a static one.",
        icon: Icons.crop_square,
        accentColor: const Color(0xFF66BB6A),
        fieldGroups: const {
          'Shape': [
            'shape',
            'size',
            'radius',
            'height',
            'points',
            'cornerRadius',
            'thickness',
            'loop',
          ],
          'Placement': ['offset', 'rotation', 'scale'],
          'One-way': ['oneWay', 'oneWayDirection'],
          'Rays': ['reflectivity'],
          'Debug': ['showDebugOutline'],
        },
        foldedGroups: const {'Debug'},
        fields: {
          'shape': const FieldHint(
            label: 'Shape',
            description: matchShapeDescription,
          ),
          'size': FieldHint(
            label: 'Size',
            visibleWhen: (c) => shapeIs(c, {Collider2DShape.box}),
          ),
          'radius': FieldHint(
            label: 'Radius',
            scrub: const ScrubHint(step: 0.5, fractionDigits: 1),
            visibleWhen: (c) =>
                shapeIs(c, {Collider2DShape.circle, Collider2DShape.capsule}),
          ),
          'height': FieldHint(
            label: 'Height',
            description: 'Its whole height, ends included.',
            scrub: const ScrubHint(step: 0.5, fractionDigits: 1),
            visibleWhen: (c) => shapeIs(c, {Collider2DShape.capsule}),
          ),
          'points': FieldHint(
            label: 'Points',
            description:
                'In order round it (a polygon has at most 8); a segment takes the first two.',
            visibleWhen: (c) => shapeIs(c, {
              Collider2DShape.polygon,
              Collider2DShape.segment,
              Collider2DShape.chain,
            }),
          ),
          'cornerRadius': FieldHint(
            label: 'Corner radius',
            description: 'Rounds the corners: inside a box, outside a polygon.',
            scrub: const ScrubHint(step: 0.5, fractionDigits: 1),
            visibleWhen: (c) =>
                shapeIs(c, {Collider2DShape.box, Collider2DShape.polygon}),
          ),
          'thickness': FieldHint(
            label: 'Thickness',
            scrub: const ScrubHint(step: 0.5, fractionDigits: 1),
            visibleWhen: (c) =>
                shapeIs(c, {Collider2DShape.segment, Collider2DShape.chain}),
          ),
          'loop': FieldHint(
            label: 'Closed',
            description: 'Joins its last point to its first.',
            visibleWhen: (c) => shapeIs(c, {Collider2DShape.chain}),
          ),
          'offset': const FieldHint(
            label: 'Offset',
            description:
                "Moves the collider off the entity's origin — a feet box under a tall sprite. Scaled and turned with the entity.",
          ),
          'rotation': const FieldHint(
            label: 'Rotation',
            unit: AngleUnit.degrees,
            scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: '°'),
          ),
          'scale': const FieldHint(
            label: 'Scale',
            description: "The shape's own scale, on top of the entity's.",
          ),
          'oneWay': const FieldHint(
            label: 'One-way',
            description:
                'Solid from one side only: a platform jumped up through from below.',
          ),
          'oneWayDirection': FieldHint(
            label: 'Solid from',
            description: 'The side a one-way collider stops things from.',
            visibleWhen: (c) => (c as Collider2DComponent).oneWay,
          ),
          'reflectivity': const FieldHint(
            label: 'Reflectivity',
            description:
                'How much of a traced ray (RayTracer2D) bounces off it: 0 '
                'absorbs the ray, 1 mirrors all that is left of it.',
            slider: true,
            scrub: _plain,
          ),
          'showDebugOutline': const FieldHint(
            label: 'Show outline',
            description:
                'Draws the collider in the editor while the scene is edited '
                'and gizmos are shown.',
          ),
        },
      ),
      fields: [
        FieldDefinition(
          name: 'shape',
          kind: const EnumFieldType(
            Collider2DShape.values,
            fallback: Collider2DShape.box,
            id: 'enum.colliderShape2D',
          ),
          read: (c) => (c as Collider2DComponent).shape,
          write: (c, v) =>
              (c as Collider2DComponent).shape = v as Collider2DShape,
        ),
        FieldDefinition(
          name: 'size',
          kind: FieldTypes.vector2,
          read: (c) => (c as Collider2DComponent).size,
          write: (c, v) {
            if (v is Vector2) {
              (c as Collider2DComponent).size = Vector2(v.x.abs(), v.y.abs());
            }
          },
        ),
        _d<Collider2DComponent>(
          'radius',
          (c) => c.radius,
          (c, v) => c.radius = v,
          min: 0.01,
        ),
        _d<Collider2DComponent>(
          'height',
          (c) => c.height,
          (c, v) => c.height = v,
          min: 0.01,
        ),
        FieldDefinition(
          name: 'points',
          kind: FieldTypes.offsetList,
          read: (c) => (c as Collider2DComponent).points,
          write: (c, v) => (c as Collider2DComponent).points = (v as List)
              .cast<Offset>()
              .toList(),
        ),
        _d<Collider2DComponent>(
          'cornerRadius',
          (c) => c.cornerRadius,
          (c, v) => c.cornerRadius = v,
          min: 0,
        ),
        _d<Collider2DComponent>(
          'thickness',
          (c) => c.thickness,
          (c, v) => c.thickness = v,
          min: 0,
        ),
        _b<Collider2DComponent>('loop', (c) => c.loop, (c, v) => c.loop = v),
        _o<Collider2DComponent>(
          'offset',
          (c) => c.offset,
          (c, v) => c.offset = v,
        ),
        _d<Collider2DComponent>(
          'rotation',
          (c) => c.rotation,
          (c, v) => c.rotation = v,
        ),
        FieldDefinition(
          name: 'scale',
          kind: FieldTypes.vector2,
          read: (c) => (c as Collider2DComponent).scale,
          write: (c, v) {
            if (v is Vector2) {
              (c as Collider2DComponent).scale = Vector2.copy(v);
            }
          },
        ),
        _b<Collider2DComponent>(
          'oneWay',
          (c) => c.oneWay,
          (c, v) => c.oneWay = v,
        ),
        FieldDefinition(
          name: 'oneWayDirection',
          kind: const EnumFieldType(
            OneWayDirection.values,
            fallback: OneWayDirection.fromAbove,
            id: 'enum.oneWayDirection',
          ),
          read: (c) => (c as Collider2DComponent).oneWayDirection,
          write: (c, v) =>
              (c as Collider2DComponent).oneWayDirection = v as OneWayDirection,
        ),
        _d<Collider2DComponent>(
          'reflectivity',
          (c) => c.reflectivity,
          (c, v) => c.reflectivity = v,
          min: 0,
          max: 1,
        ),
        _b<Collider2DComponent>(
          'showDebugOutline',
          (c) => c.showDebugOutline,
          (c, v) => c.showDebugOutline = v,
        ),
      ],
    );
  }

  /// [CharacterBody2DComponent], saved as `CharacterBody2DComponent` — laid out as
  /// the 3-D `CharacterBody3DComponent`.
  static ComponentDefinition<CharacterBody2DComponent> get characterBody {
    bool isBox(Component c) =>
        (c as CharacterBody2DComponent).shape == CharacterBody2DShape.box;
    return ComponentDefinition<CharacterBody2DComponent>(
      type: 'CharacterBody2DComponent',
      create: CharacterBody2DComponent.new,
      extent: const _CharacterBody2DExtent(),
      hints: ComponentHints(
        dimensions: Dimensions.twoD,
        name: 'Character Body 2D',
        group: _group,
        description: characterDescription,
        icon: Icons.directions_walk,
        accentColor: const Color(0xFF29B6F6),
        fieldGroups: const {
          'Shape': [
            'shape',
            'radius',
            'width',
            'height',
            'offset',
            'layer',
            'collidesWith',
            'detectable',
          ],
          'Walking': ['maxSlopeAngle', 'stepHeight', 'stickToFloor'],
          'Forces': ['useGravity', 'gravityScale', 'mass', 'pushStrength'],
        },
        fields: {
          'shape': const FieldHint(
            label: 'Shape',
            description:
                'A capsule slides over bumps and off ledges; a box stands on a ledge\'s corner.',
          ),
          'radius': FieldHint(
            label: 'Radius',
            scrub: const ScrubHint(step: 0.5, fractionDigits: 1),
            visibleWhen: (c) => !isBox(c),
          ),
          'width': FieldHint(
            label: 'Width',
            scrub: const ScrubHint(step: 0.5, fractionDigits: 1),
            visibleWhen: isBox,
          ),
          'height': const FieldHint(
            label: 'Height',
            scrub: ScrubHint(step: 0.5, fractionDigits: 1),
          ),
          'offset': const FieldHint(
            label: 'Offset',
            description: "Moves its shape off the entity's origin.",
          ),
          'layer': const FieldHint(
            label: 'Layer',
            description: PhysicsDefinitions.layerDescription,
          ),
          'collidesWith': const FieldHint(
            label: 'Collides with',
            description: collidesWithDescription,
          ),
          'detectable': const FieldHint(
            label: 'Detectable',
            description: PhysicsDefinitions.detectableDescription,
          ),
          'maxSlopeAngle': const FieldHint(
            label: 'Steepest slope',
            unit: AngleUnit.degrees,
            scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: '°'),
          ),
          'stepHeight': const FieldHint(
            label: 'Step height',
            scrub: ScrubHint(step: 0.5, fractionDigits: 1),
          ),
          'stickToFloor': const FieldHint(
            label: 'Stick to floor',
            scrub: ScrubHint(step: 0.5, fractionDigits: 1),
          ),
          'useGravity': const FieldHint(label: 'Gravity and ground'),
          'gravityScale': FieldHint(
            label: 'Gravity scale',
            description: PhysicsDefinitions.gravityScaleDescription,
            scrub: const ScrubHint(step: 0.05, fractionDigits: 2, suffix: '×'),
            visibleWhen: (c) => (c as CharacterBody2DComponent).useGravity,
          ),
          'mass': const FieldHint(
            label: 'Mass',
            scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: 'kg'),
          ),
          'pushStrength': const FieldHint(
            label: 'Push strength',
            scrub: ScrubHint(step: 50, fractionDigits: 0),
          ),
        },
      ),
      fields: [
        FieldDefinition(
          name: 'shape',
          kind: const EnumFieldType(
            CharacterBody2DShape.values,
            fallback: CharacterBody2DShape.capsule,
            id: 'enum.characterShape2D',
          ),
          read: (c) => (c as CharacterBody2DComponent).shape,
          write: (c, v) =>
              (c as CharacterBody2DComponent).shape = v as CharacterBody2DShape,
        ),
        _d<CharacterBody2DComponent>(
          'radius',
          (c) => c.radius,
          (c, v) => c.radius = v,
          min: 1.01,
        ),
        _d<CharacterBody2DComponent>(
          'width',
          (c) => c.width,
          (c, v) => c.width = v,
          min: 2.5,
        ),
        _d<CharacterBody2DComponent>(
          'height',
          (c) => c.height,
          (c, v) => c.height = v,
          min: 2.5,
        ),
        _o<CharacterBody2DComponent>(
          'offset',
          (c) => c.offset,
          (c, v) => c.offset = v,
        ),
        FieldDefinition(
          name: 'layer',
          kind: PhysicsDefinitions.layerType,
          read: (c) => (c as CharacterBody2DComponent).layer,
          write: (c, v) => (c as CharacterBody2DComponent).layer = (v as num)
              .toInt()
              .clamp(0, 15),
        ),
        FieldDefinition(
          name: 'collidesWith',
          kind: PhysicsDefinitions.layerMaskType,
          read: (c) => (c as CharacterBody2DComponent).collidesWith,
          write: (c, v) => (c as CharacterBody2DComponent).collidesWith =
              v == null ? null : (v as num).toInt() & 0xFFFF,
        ),
        _b<CharacterBody2DComponent>(
          'detectable',
          (c) => c.detectable,
          (c, v) => c.detectable = v,
        ),
        _d<CharacterBody2DComponent>(
          'maxSlopeAngle',
          (c) => c.maxSlopeAngle,
          (c, v) => c.maxSlopeAngle = v,
          min: 0,
        ),
        _d<CharacterBody2DComponent>(
          'stepHeight',
          (c) => c.stepHeight,
          (c, v) => c.stepHeight = v,
          min: 0,
        ),
        _d<CharacterBody2DComponent>(
          'stickToFloor',
          (c) => c.stickToFloor,
          (c, v) => c.stickToFloor = v,
          min: 0,
        ),
        _b<CharacterBody2DComponent>(
          'useGravity',
          (c) => c.useGravity,
          (c, v) => c.useGravity = v,
        ),
        _d<CharacterBody2DComponent>(
          'gravityScale',
          (c) => c.gravityScale,
          (c, v) => c.gravityScale = v,
        ),
        _d<CharacterBody2DComponent>(
          'mass',
          (c) => c.mass,
          (c, v) => c.mass = v,
          min: 0,
        ),
        _d<CharacterBody2DComponent>(
          'pushStrength',
          (c) => c.pushStrength,
          (c, v) => c.pushStrength = v,
          min: 0,
        ),
      ],
    );
  }

  static List<FieldDefinition> _joint<T extends Joint2DComponent>() => [
    FieldDefinition(
      name: 'connectedBody',
      kind: FieldTypes.target,
      read: (c) => (c as T).connectedBody,
      write: (c, v) =>
          (c as T).connectedBody = v is EntityTarget ? v : EntityTarget.none,
    ),
    _o<T>('anchor', (c) => c.anchor, (c, v) => c.anchor = v),
    _o<T>(
      'connectedAnchor',
      (c) => c.connectedAnchor,
      (c, v) => c.connectedAnchor = v,
    ),
    _b<T>(
      'collideConnected',
      (c) => c.collideConnected,
      (c, v) => c.collideConnected = v,
    ),
    _b<T>('enabled', (c) => c.enabled, (c, v) => c.enabled = v),
  ];

  // The anchors are saved on every joint and shown where the joint takes
  // them (see Physics2DJoints): a distance joint both, a fixed joint its
  // own, a slider and a wheel the other body's.
  static const Map<String, FieldHint> _distanceJointHints = {
    'connectedBody': _connectedBodyHint,
    'anchor': FieldHint(
      label: 'Anchor',
      description:
          'Where on this body the joint holds, in its own space: its '
          'centre by default.',
    ),
    'connectedAnchor': FieldHint(
      label: 'Other anchor',
      description:
          "Where on the other body it holds, in that body's space: its "
          'centre by default.',
    ),
    'collideConnected': _collideConnectedHint,
    'enabled': FieldHint(label: 'Enabled'),
  };

  /// A fixed joint's: it welds the bodies at its own anchor.
  static const Map<String, FieldHint> _fixedJointHints = {
    'connectedBody': _connectedBodyHint,
    'anchor': FieldHint(
      label: 'Anchor',
      description:
          'Where the bodies are welded, on this body in its own space: '
          'its centre by default.',
    ),
    'connectedAnchor': FieldHint(label: 'Other anchor', visible: false),
    'collideConnected': _collideConnectedHint,
    'enabled': FieldHint(label: 'Enabled'),
  };

  /// A slider's: its axis runs through the other body's anchor.
  static const Map<String, FieldHint> _sliderJointHints = {
    'connectedBody': _connectedBodyHint,
    'anchor': FieldHint(label: 'Anchor', visible: false),
    'connectedAnchor': FieldHint(
      label: 'Other anchor',
      description:
          "Where the axis runs through the other body, in that body's "
          'space: its centre by default.',
    ),
    'collideConnected': _collideConnectedHint,
    'enabled': FieldHint(label: 'Enabled'),
  };

  static const _connectedBodyHint = FieldHint(
    label: 'Connected body',
    description:
        'The other body: an entity by name, or by tag. Both need a Rigid Body 2D and a Collider 2D.',
  );

  static const _collideConnectedHint = FieldHint(
    label: 'Collide connected',
    description:
        'Whether the two bodies collide with each other. Off, they pass '
        'through each other and send each other no collision events.',
  );

  /// A wheel's: its axle on the wheel is shown.
  static const Map<String, FieldHint> _wheelJointHints = {
    'connectedBody': _connectedBodyHint,
    'anchor': FieldHint(label: 'Anchor', visible: false),
    'collideConnected': _collideConnectedHint,
    'enabled': FieldHint(label: 'Enabled'),
    'connectedAnchor': FieldHint(
      label: 'Axle',
      description:
          'Where on the wheel it turns, in its own space: its centre by '
          'default.',
    ),
  };

  static const List<String> _jointFields = [
    'connectedBody',
    'anchor',
    'connectedAnchor',
    'collideConnected',
    'enabled',
  ];

  /// [DistanceJoint2DComponent], saved as `DistanceJoint2DComponent`.
  static ComponentDefinition<DistanceJoint2DComponent> get distanceJoint =>
      ComponentDefinition<DistanceJoint2DComponent>(
        type: 'DistanceJoint2DComponent',
        create: DistanceJoint2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Distance Joint 2D',
          group: _group,
          description: 'Keeps two bodies a set distance apart, springily.',
          icon: Icons.hub_outlined,
          accentColor: _accent,
          fieldGroups: {
            'Joint': _jointFields,
            'Distance': ['length', 'stiffness', 'damping'],
          },
          fields: {
            ..._distanceJointHints,
            'length': FieldHint(
              label: 'Length',
              scrub: ScrubHint(fractionDigits: 2),
            ),
            'stiffness': FieldHint(
              label: 'Stiffness',
              description:
                  'How fast the spring pulls back, in hertz. '
                  '0 holds the length rigidly.',
              scrub: ScrubHint(fractionDigits: 2),
            ),
            'damping': FieldHint(
              label: 'Damping',
              description:
                  'Damping ratio: 0 swings on, 1 settles without '
                  'overshoot.',
              scrub: _plain,
            ),
          },
        ),
        fields: [
          ..._joint<DistanceJoint2DComponent>(),
          _d<DistanceJoint2DComponent>(
            'length',
            (c) => c.length,
            (c, v) => c.length = v,
            min: 0,
          ),
          _d<DistanceJoint2DComponent>(
            'stiffness',
            (c) => c.stiffness,
            (c, v) => c.stiffness = v,
            min: 0,
          ),
          _d<DistanceJoint2DComponent>(
            'damping',
            (c) => c.damping,
            (c, v) => c.damping = v,
            min: 0,
          ),
        ],
      );

  /// [FixedJoint2DComponent], saved as `FixedJoint2DComponent`.
  static ComponentDefinition<FixedJoint2DComponent> get fixedJoint =>
      ComponentDefinition<FixedJoint2DComponent>(
        type: 'FixedJoint2DComponent',
        create: FixedJoint2DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Fixed Joint 2D',
          group: _group,
          description: 'Holds two bodies rigidly together.',
          icon: Icons.hub_outlined,
          accentColor: _accent,
          fieldGroups: {'Joint': _jointFields},
          fields: _fixedJointHints,
        ),
        fields: _joint<FixedJoint2DComponent>(),
      );

  /// [HingeJoint2DComponent], saved as `HingeJoint2DComponent`.
  static ComponentDefinition<HingeJoint2DComponent> get hingeJoint =>
      ComponentDefinition<HingeJoint2DComponent>(
        type: 'HingeJoint2DComponent',
        create: HingeJoint2DComponent.new,
        hints: ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Hinge Joint 2D',
          group: _group,
          description:
              'Lets two bodies turn about one point: a door, a pendulum, a '
              "swinging sign, a chain's links.",
          icon: Icons.rotate_right_rounded,
          accentColor: _accent,
          fieldGroups: const {
            'Joint': _jointFields,
            'Limits': ['useLimits', 'minAngle', 'maxAngle'],
            'Motor': ['enableMotor', 'motorSpeed', 'motorMaxTorque'],
          },
          fieldRows: const [
            FieldRowHint('Range °', {'minAngle': 'Min', 'maxAngle': 'Max'}),
          ],
          fields: {
            'connectedBody': _connectedBodyHint,
            'anchor': const FieldHint(
              label: 'Anchor',
              description:
                  'The point they turn about, on this body in its own space: '
                  'its centre by default.',
            ),
            'connectedAnchor': const FieldHint(
              label: 'Other anchor',
              visible: false,
            ),
            'collideConnected': _collideConnectedHint,
            'enabled': const FieldHint(label: 'Enabled'),
            'useLimits': const FieldHint(label: 'Limits'),
            'minAngle': FieldHint(
              label: 'Min °',
              scrub: const ScrubHint(fractionDigits: 1),
              visibleWhen: (c) => (c as HingeJoint2DComponent).useLimits,
            ),
            'maxAngle': FieldHint(
              label: 'Max °',
              scrub: const ScrubHint(fractionDigits: 1),
              visibleWhen: (c) => (c as HingeJoint2DComponent).useLimits,
            ),
            'enableMotor': const FieldHint(label: 'Motor'),
            'motorSpeed': FieldHint(
              label: 'Motor speed °/s',
              scrub: const ScrubHint(step: 5, fractionDigits: 1),
              visibleWhen: (c) => (c as HingeJoint2DComponent).enableMotor,
            ),
            'motorMaxTorque': FieldHint(
              label: 'Max torque',
              scrub: const ScrubHint(step: 50, fractionDigits: 1),
              visibleWhen: (c) => (c as HingeJoint2DComponent).enableMotor,
            ),
          },
        ),
        fields: [
          ..._joint<HingeJoint2DComponent>(),
          _b<HingeJoint2DComponent>(
            'useLimits',
            (c) => c.useLimits,
            (c, v) => c.useLimits = v,
          ),
          _d<HingeJoint2DComponent>(
            'minAngle',
            (c) => c.minAngle,
            (c, v) => c.minAngle = v,
          ),
          _d<HingeJoint2DComponent>(
            'maxAngle',
            (c) => c.maxAngle,
            (c, v) => c.maxAngle = v,
          ),
          _b<HingeJoint2DComponent>(
            'enableMotor',
            (c) => c.enableMotor,
            (c, v) => c.enableMotor = v,
          ),
          _d<HingeJoint2DComponent>(
            'motorSpeed',
            (c) => c.motorSpeed,
            (c, v) => c.motorSpeed = v,
          ),
          _d<HingeJoint2DComponent>(
            'motorMaxTorque',
            (c) => c.motorMaxTorque,
            (c, v) => c.motorMaxTorque = v,
          ),
        ],
      );

  /// [SliderJoint2DComponent], saved as `SliderJoint2DComponent`.
  static ComponentDefinition<SliderJoint2DComponent>
  get sliderJoint => ComponentDefinition<SliderJoint2DComponent>(
    type: 'SliderJoint2DComponent',
    create: SliderJoint2DComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.twoD,
      name: 'Slider Joint 2D',
      group: _group,
      description:
          'Lets two bodies slide along one axis: a drawer, a piston, a lift.',
      icon: Icons.sync_alt,
      accentColor: _accent,
      fieldGroups: const {
        'Joint': [..._jointFields, 'axis'],
        'Limits': ['useLimits', 'minPosition', 'maxPosition'],
        'Motor': ['enableMotor', 'motorSpeed', 'motorMaxForce'],
      },
      fieldRows: const [
        FieldRowHint('Range', {'minPosition': 'Min', 'maxPosition': 'Max'}),
      ],
      fields: {
        ..._sliderJointHints,
        'axis': const FieldHint(label: 'Axis'),
        'useLimits': const FieldHint(label: 'Limits'),
        'minPosition': FieldHint(
          label: 'Min',
          scrub: const ScrubHint(fractionDigits: 2),
          visibleWhen: (c) => (c as SliderJoint2DComponent).useLimits,
        ),
        'maxPosition': FieldHint(
          label: 'Max',
          scrub: const ScrubHint(fractionDigits: 2),
          visibleWhen: (c) => (c as SliderJoint2DComponent).useLimits,
        ),
        'enableMotor': const FieldHint(label: 'Motor'),
        'motorSpeed': FieldHint(
          label: 'Motor speed',
          scrub: const ScrubHint(step: 0.5, fractionDigits: 2),
          visibleWhen: (c) => (c as SliderJoint2DComponent).enableMotor,
        ),
        'motorMaxForce': FieldHint(
          label: 'Max force',
          scrub: const ScrubHint(step: 5, fractionDigits: 2),
          visibleWhen: (c) => (c as SliderJoint2DComponent).enableMotor,
        ),
      },
    ),
    fields: [
      ..._joint<SliderJoint2DComponent>(),
      _o<SliderJoint2DComponent>('axis', (c) => c.axis, (c, v) => c.axis = v),
      _b<SliderJoint2DComponent>(
        'useLimits',
        (c) => c.useLimits,
        (c, v) => c.useLimits = v,
      ),
      _d<SliderJoint2DComponent>(
        'minPosition',
        (c) => c.minPosition,
        (c, v) => c.minPosition = v,
      ),
      _d<SliderJoint2DComponent>(
        'maxPosition',
        (c) => c.maxPosition,
        (c, v) => c.maxPosition = v,
      ),
      _b<SliderJoint2DComponent>(
        'enableMotor',
        (c) => c.enableMotor,
        (c, v) => c.enableMotor = v,
      ),
      _d<SliderJoint2DComponent>(
        'motorSpeed',
        (c) => c.motorSpeed,
        (c, v) => c.motorSpeed = v,
      ),
      _d<SliderJoint2DComponent>(
        'motorMaxForce',
        (c) => c.motorMaxForce,
        (c, v) => c.motorMaxForce = v,
        min: 0,
      ),
    ],
  );

  /// [WheelJoint2DComponent], saved as `WheelJoint2DComponent`.
  static ComponentDefinition<WheelJoint2DComponent> get wheelJoint =>
      ComponentDefinition<WheelJoint2DComponent>(
        type: 'WheelJoint2DComponent',
        create: WheelJoint2DComponent.new,
        hints: ComponentHints(
          dimensions: Dimensions.twoD,
          name: 'Wheel Joint 2D',
          group: _group,
          description: 'A wheel on a suspension.',
          icon: Icons.trip_origin,
          accentColor: _accent,
          fieldGroups: const {
            'Joint': [..._jointFields, 'axis'],
            'Suspension': ['stiffness', 'damping'],
            'Motor': ['enableMotor', 'motorSpeed', 'motorMaxTorque'],
          },
          fields: {
            ..._wheelJointHints,
            'axis': const FieldHint(label: 'Suspension axis'),
            'stiffness': const FieldHint(
              label: 'Stiffness',
              description:
                  'How fast the suspension springs back, in hertz. '
                  '0 is no spring.',
              scrub: ScrubHint(fractionDigits: 2),
            ),
            'damping': const FieldHint(
              label: 'Damping',
              description:
                  'Damping ratio: 0 bounces on, 1 settles without '
                  'overshoot.',
              scrub: _plain,
            ),
            'enableMotor': const FieldHint(label: 'Motor'),
            'motorSpeed': FieldHint(
              label: 'Motor speed',
              scrub: const ScrubHint(step: 0.5, fractionDigits: 2),
              visibleWhen: (c) => (c as WheelJoint2DComponent).enableMotor,
            ),
            'motorMaxTorque': FieldHint(
              label: 'Max torque',
              scrub: const ScrubHint(step: 5, fractionDigits: 2),
              visibleWhen: (c) => (c as WheelJoint2DComponent).enableMotor,
            ),
          },
        ),
        fields: [
          ..._joint<WheelJoint2DComponent>(),
          _o<WheelJoint2DComponent>(
            'axis',
            (c) => c.axis,
            (c, v) => c.axis = v,
          ),
          _d<WheelJoint2DComponent>(
            'stiffness',
            (c) => c.stiffness,
            (c, v) => c.stiffness = v,
            min: 0,
          ),
          _d<WheelJoint2DComponent>(
            'damping',
            (c) => c.damping,
            (c, v) => c.damping = v,
            min: 0,
          ),
          _b<WheelJoint2DComponent>(
            'enableMotor',
            (c) => c.enableMotor,
            (c, v) => c.enableMotor = v,
          ),
          _d<WheelJoint2DComponent>(
            'motorSpeed',
            (c) => c.motorSpeed,
            (c, v) => c.motorSpeed = v,
          ),
          _d<WheelJoint2DComponent>(
            'motorMaxTorque',
            (c) => c.motorMaxTorque,
            (c, v) => c.motorMaxTorque = v,
            min: 0,
          ),
        ],
      );

  /// Every 2-D physics definition.
  static List<ComponentDefinition> get all => [
    rigidBody,
    collider,
    characterBody,
    distanceJoint,
    fixedJoint,
    sliderJoint,
    hingeJoint,
    wheelJoint,
  ];

  // What only the 2-D fields say; what the 2-D and 3-D bodies' fields
  // both say is on PhysicsDefinitions.

  /// The collides-with field's description.
  static const String collidesWithDescription =
      "The layers it collides with: as the project's grid says for its "
      'layer, unless chosen here. Two bodies collide only if each collides '
      "with the other's layer.";

  /// The character body's description.
  static const String characterDescription =
      'A character gameplay moves: walks slopes, climbs steps, rides '
      'platforms. It needs no rigid body or collider.';

  /// The collider shape field's description.
  static const String matchShapeDescription =
      'Match shape: the shape the entity is drawn as, following it.';

  static FieldDefinition _d<T extends Component>(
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

  static FieldDefinition _b<T extends Component>(
    String name,
    bool Function(T c) read,
    void Function(T c, bool v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.boolean,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, v as bool),
  );

  static FieldDefinition _o<T extends Component>(
    String name,
    Offset Function(T c) read,
    void Function(T c, Offset v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.offset,
    read: (c) => read(c as T),
    write: (c, v) => write(c as T, v as Offset),
  );
}

/// A collider's size is its shape's bounds (with its offset, turn and own
/// scale; before its entity's scale). Matching its entity's shape it adds
/// nothing of its own.
final class _Collider2DExtent extends ComponentExtent {
  const _Collider2DExtent();

  static Rect? _bounds(Collider2DComponent c) {
    if (c.shape == Collider2DShape.matchShape) return null;
    final shape = Collider2DGeometry.of(c);
    return shape == null ? null : Collider2DGeometry.boundsOf(shape);
  }

  @override
  Size? sizeOf(Component c) => _bounds(c as Collider2DComponent)?.size;

  @override
  bool boundsInto(Component c, Aabb3 out) {
    final r = _bounds(c as Collider2DComponent);
    if (r == null) return false;
    out.setValues(r.left, r.top, 0, r.right, r.bottom, 0);
    return true;
  }

  /// Resizes the collider itself — its sizes, points and offset — the way a
  /// rectangle or circle resizes: a circle by the smaller factor.
  @override
  bool scale(Component c, double sx, double sy) {
    final collider = c as Collider2DComponent;
    if (collider.shape == Collider2DShape.matchShape) return false;
    final ax = sx.abs(), ay = sy.abs();
    collider
      ..size = Vector2(
        math.max(collider.size.x * ax, 1),
        math.max(collider.size.y * ay, 1),
      )
      ..radius = math.max(collider.radius * math.min(ax, ay), 0.5)
      ..height = math.max(collider.height * ay, 1)
      ..points = [for (final p in collider.points) Offset(p.dx * ax, p.dy * ay)]
      ..cornerRadius = collider.cornerRadius * math.min(ax, ay)
      ..thickness = collider.thickness * math.max(ax, ay)
      ..offset = Offset(collider.offset.dx * ax, collider.offset.dy * ay);
    return true;
  }

  /// Mirrors the collider across the entity's centre: its offset, its turn,
  /// and the points of a shape that is not the same both ways round.
  @override
  void flip(Component c, {required bool horizontal}) {
    final collider = c as Collider2DComponent;
    final sx = horizontal ? -1.0 : 1.0, sy = horizontal ? 1.0 : -1.0;
    collider
      ..points = [
        for (final p in collider.points.reversed) Offset(p.dx * sx, p.dy * sy),
      ]
      ..offset = Offset(collider.offset.dx * sx, collider.offset.dy * sy)
      ..rotation = -collider.rotation;
  }
}

/// A character's size is its shape's (with its offset).
final class _CharacterBody2DExtent extends ComponentExtent {
  const _CharacterBody2DExtent();

  static Rect _bounds(CharacterBody2DComponent c) {
    final w = c.shape == CharacterBody2DShape.box ? c.width : 2 * c.radius;
    return Rect.fromCenter(
      center: c.offset,
      width: w,
      height: math.max(c.height, w),
    );
  }

  @override
  Size? sizeOf(Component c) => _bounds(c as CharacterBody2DComponent).size;

  @override
  bool boundsInto(Component c, Aabb3 out) {
    final r = _bounds(c as CharacterBody2DComponent);
    out.setValues(r.left, r.top, 0, r.right, r.bottom, 0);
    return true;
  }

  @override
  bool scale(Component c, double sx, double sy) {
    final body = c as CharacterBody2DComponent;
    final ax = sx.abs(), ay = sy.abs();
    body
      ..width = math.max(body.width * ax, 2.5)
      ..radius = math.max(body.radius * ax, 1.01)
      ..height = math.max(body.height * ay, 2.5)
      ..offset = Offset(body.offset.dx * ax, body.offset.dy * ay);
    return true;
  }

  @override
  void flip(Component c, {required bool horizontal}) {
    final body = c as CharacterBody2DComponent;
    body.offset = horizontal
        ? Offset(-body.offset.dx, body.offset.dy)
        : Offset(body.offset.dx, -body.offset.dy);
  }
}
