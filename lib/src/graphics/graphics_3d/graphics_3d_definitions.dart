import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart' show Aabb3, Vector3;

import '../../ecs/ecs.dart';
import '../../foundation/dimensions.dart';
import 'lod_3d_component.dart';
import 'model_components.dart';
import 'hlod_3d_component.dart';
import 'occluder_3d_component.dart';

/// How the 3-D model components (models, animation players, sockets) are
/// saved and shown in an editor. Lights, materials and shapes have their own
/// (`Lighting3DDefinitions`, `Material3DDefinitions`, `Shape3DDefinitions`).
abstract final class Graphics3DDefinitions {
  /// [ModelComponent].
  static ComponentDefinition<ModelComponent> get model =>
      ComponentDefinition<ModelComponent>(
        type: 'ModelComponent',
        id: 'model_3d_7c21e4b9',
        create: ModelComponent.new,
        extent: const _ModelExtent(),
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Model',
          group: '3D',
          description: 'Draws a glTF model (.glb or .gltf).',
          icon: Icons.view_in_ar,
          accentColor: Color(0xFF42A5F5),
          fields: {
            'model': FieldHint(label: 'Model', fileExtensions: ['glb', 'gltf']),
            'materials': FieldHint(
              label: 'Materials',
              description:
                  'Material files drawn instead of its own: by material name, '
                  '#index, or * for every one.',
            ),
            'castShadows': FieldHint(label: 'Casts shadows'),
            'visible': FieldHint(label: 'Visible'),
            'layer': FieldHint(
              label: 'Layer',
              description:
                  'Viewmodel draws first-person hands over the world, '
                  'through a lens of their own.',
            ),
            'shadowOnly': FieldHint(
              label: 'Shadow only',
              description: 'Only its shadow is drawn: a first-person body.',
            ),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'model',
            kind: FieldTypes.assetRef,
            read: (c) => (c as ModelComponent).model,
            write: (c, v) => (c as ModelComponent).model = v as String? ?? '',
          ),
          FieldDefinition(
            name: 'materials',
            kind: FieldTypes.map,
            read: (c) =>
                Map<Object?, Object?>.of((c as ModelComponent).materials),
            write: (c, v) => (c as ModelComponent).materials = {
              if (v is Map)
                for (final e in v.entries)
                  if (e.value is String && (e.value as String).isNotEmpty)
                    '${e.key}': e.value as String,
            },
          ),
          FieldDefinition(
            name: 'castShadows',
            kind: FieldTypes.boolean,
            read: (c) => (c as ModelComponent).castShadows,
            write: (c, v) => (c as ModelComponent).castShadows = v as bool,
          ),
          FieldDefinition(
            name: 'visible',
            kind: FieldTypes.boolean,
            read: (c) => (c as ModelComponent).visible,
            write: (c, v) => (c as ModelComponent).visible = v as bool,
          ),
          FieldDefinition(
            name: 'layer',
            kind: const EnumFieldType(
              Model3DLayer.values,
              fallback: Model3DLayer.world,
              id: 'graphics.modelLayer',
            ),
            read: (c) => (c as ModelComponent).layer,
            write: (c, v) => (c as ModelComponent).layer = v as Model3DLayer,
          ),
          FieldDefinition(
            name: 'shadowOnly',
            kind: FieldTypes.boolean,
            read: (c) => (c as ModelComponent).shadowOnly,
            write: (c, v) => (c as ModelComponent).shadowOnly = v as bool,
          ),
        ],
      );

  /// [AnimationPlayerComponent].
  static ComponentDefinition<AnimationPlayerComponent> get animationPlayer =>
      ComponentDefinition<AnimationPlayerComponent>(
        type: 'AnimationPlayerComponent',
        id: 'animation_player_3d_91d6a2c4',
        create: AnimationPlayerComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Animation Player',
          group: '3D',
          description: "Plays the model's animations (glTF clips).",
          icon: Icons.directions_run,
          accentColor: Color(0xFFAB47BC),
          fields: {
            'clip': FieldHint(label: 'Clip'),
            'speed': FieldHint(
              label: 'Speed',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2),
            ),
            'loop': FieldHint(label: 'Loop'),
            'playing': FieldHint(label: 'Playing'),
            'crossfade': FieldHint(
              label: 'Crossfade',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 's'),
            ),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'clip',
            kind: FieldTypes.text,
            read: (c) => (c as AnimationPlayerComponent).clip,
            write: (c, v) =>
                (c as AnimationPlayerComponent).clip = v as String? ?? '',
          ),
          _decimal(
            'speed',
            (c) => (c as AnimationPlayerComponent).speed,
            (c, v) => (c as AnimationPlayerComponent).speed = v,
          ),
          FieldDefinition(
            name: 'loop',
            kind: FieldTypes.boolean,
            read: (c) => (c as AnimationPlayerComponent).loop,
            write: (c, v) => (c as AnimationPlayerComponent).loop = v as bool,
          ),
          FieldDefinition(
            name: 'playing',
            kind: FieldTypes.boolean,
            read: (c) => (c as AnimationPlayerComponent).playing,
            write: (c, v) =>
                (c as AnimationPlayerComponent).playing = v as bool,
          ),
          _decimal(
            'crossfade',
            (c) => (c as AnimationPlayerComponent).crossfade,
            (c, v) => (c as AnimationPlayerComponent).crossfade = v,
            min: 0,
          ),
        ],
      );

  /// [Socket3DComponent].
  static ComponentDefinition<Socket3DComponent> get socket =>
      ComponentDefinition<Socket3DComponent>(
        type: 'Socket3DComponent',
        id: 'socket_3d_5e0b7f13',
        create: Socket3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Socket',
          group: '3D',
          description: "Pins the entity to a joint of its parent's model.",
          icon: Icons.push_pin_outlined,
          accentColor: Color(0xFF8D6E63),
          fields: {'node': FieldHint(label: 'Joint')},
        ),
        fields: [
          FieldDefinition(
            name: 'node',
            kind: FieldTypes.text,
            read: (c) => (c as Socket3DComponent).node,
            write: (c, v) => (c as Socket3DComponent).node = v as String? ?? '',
          ),
        ],
      );

  /// [Lod3DComponent].
  static ComponentDefinition<Lod3DComponent> get lod =>
      ComponentDefinition<Lod3DComponent>(
        type: 'Lod3DComponent',
        id: 'lod_3d_2c6a9e41',
        create: Lod3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Level of Detail',
          group: '3D',
          description:
              "How this entity's model is drawn at a distance: its levels of "
              'detail (built from its import settings) picked by how big it '
              'looks, a bias, a level forced, a cross-fade or a pop, culled '
              'when too small or too far, its shadow coarser or gone, and a '
              "far character's pose worked out less often.",
          icon: Icons.filter_tilt_shift,
          accentColor: Color(0xFF26A69A),
          fields: {
            'bias': FieldHint(
              label: 'Bias',
              description: '2 keeps detail twice as far; 0.5 halves it.',
              scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 'x'),
            ),
            'forceLevel': FieldHint(label: 'Force level', description: '-1 picks by size.'),
            'transition': FieldHint(label: 'Transition'),
            'cullScreenSize': FieldHint(
              label: 'Cull below',
              description: 'Screen height share; -1 as the model says, 0 never.',
              scrub: ScrubHint(step: 0.001, fractionDigits: 3),
            ),
            'drawDistance': FieldHint(
              label: 'Draw distance',
              description: '0 for no limit.',
              scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: 'm'),
            ),
            'shadowDistance': FieldHint(
              label: 'Shadow distance',
              description: '0 for no limit.',
              scrub: ScrubHint(step: 1, fractionDigits: 0, suffix: 'm'),
            ),
            'shadowLevelOffset': FieldHint(label: 'Shadow levels coarser'),
            'animationLod': FieldHint(
              label: 'Animation LOD',
              description: 'Pose worked out less often when small, not off screen.',
            ),
            'fullRateScreenSize': FieldHint(
              label: 'Every frame above',
              scrub: ScrubHint(step: 0.01, fractionDigits: 2),
            ),
            'halfRateScreenSize': FieldHint(
              label: 'Every 2nd above',
              description: 'Smaller: every 4th frame.',
              scrub: ScrubHint(step: 0.01, fractionDigits: 2),
            ),
            'modifierScreenSize': FieldHint(
              label: 'IK above',
              description: 'Smaller: no IK, look-at, foot placement or springs.',
              scrub: ScrubHint(step: 0.01, fractionDigits: 2),
            ),
            'animateOffscreen': FieldHint(label: 'Animate off screen'),
            'hlod': FieldHint(
              label: 'In HLOD',
              description: "May be merged into its cell's HLOD proxy (still shapes and models).",
            ),
          },
        ),
        fields: [
          _decimal('bias', (c) => (c as Lod3DComponent).bias, (c, v) => (c as Lod3DComponent).bias = v, min: 0),
          FieldDefinition(
            name: 'forceLevel',
            kind: FieldTypes.integer,
            read: (c) => (c as Lod3DComponent).forceLevel,
            write: (c, v) => (c as Lod3DComponent).forceLevel = (v as num).toInt(),
            min: -1,
          ),
          FieldDefinition(
            name: 'transition',
            kind: const EnumFieldType(
              LodTransitionMode.values,
              fallback: LodTransitionMode.model,
              id: 'graphics.lodTransition',
            ),
            read: (c) => (c as Lod3DComponent).transition,
            write: (c, v) => (c as Lod3DComponent).transition = v as LodTransitionMode,
          ),
          _decimal(
            'cullScreenSize',
            (c) => (c as Lod3DComponent).cullScreenSize,
            (c, v) => (c as Lod3DComponent).cullScreenSize = v,
            min: -1,
          ),
          _decimal(
            'drawDistance',
            (c) => (c as Lod3DComponent).drawDistance,
            (c, v) => (c as Lod3DComponent).drawDistance = v,
            min: 0,
          ),
          _decimal(
            'shadowDistance',
            (c) => (c as Lod3DComponent).shadowDistance,
            (c, v) => (c as Lod3DComponent).shadowDistance = v,
            min: 0,
          ),
          FieldDefinition(
            name: 'shadowLevelOffset',
            kind: FieldTypes.integer,
            read: (c) => (c as Lod3DComponent).shadowLevelOffset,
            write: (c, v) => (c as Lod3DComponent).shadowLevelOffset = (v as num).toInt(),
            min: 0,
          ),
          FieldDefinition(
            name: 'animationLod',
            kind: FieldTypes.boolean,
            read: (c) => (c as Lod3DComponent).animationLod,
            write: (c, v) => (c as Lod3DComponent).animationLod = v as bool,
          ),
          _decimal(
            'fullRateScreenSize',
            (c) => (c as Lod3DComponent).fullRateScreenSize,
            (c, v) => (c as Lod3DComponent).fullRateScreenSize = v,
            min: 0,
          ),
          _decimal(
            'halfRateScreenSize',
            (c) => (c as Lod3DComponent).halfRateScreenSize,
            (c, v) => (c as Lod3DComponent).halfRateScreenSize = v,
            min: 0,
          ),
          _decimal(
            'modifierScreenSize',
            (c) => (c as Lod3DComponent).modifierScreenSize,
            (c, v) => (c as Lod3DComponent).modifierScreenSize = v,
            min: 0,
          ),
          FieldDefinition(
            name: 'animateOffscreen',
            kind: FieldTypes.boolean,
            read: (c) => (c as Lod3DComponent).animateOffscreen,
            write: (c, v) => (c as Lod3DComponent).animateOffscreen = v as bool,
          ),
          FieldDefinition(
            name: 'hlod',
            kind: FieldTypes.boolean,
            read: (c) => (c as Lod3DComponent).hlod,
            write: (c, v) => (c as Lod3DComponent).hlod = v as bool,
          ),
        ],
      );

  /// What an entity hides from the camera with ([Occluder3DComponent]).
  static ComponentDefinition<Occluder3DComponent> get occluder =>
      ComponentDefinition<Occluder3DComponent>(
        type: 'Occluder3DComponent',
        id: 'occluder_3d_7d41b0c3',
        create: Occluder3DComponent.new,
        hints: ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Occluder',
          group: '3D',
          description:
              'What this entity hides from the camera with, for occlusion '
              'culling: opaque shapes block on their own, a model only with '
              'this — a box inside it, or its own triangles at a level of '
              'detail. Whether it may be hidden itself.',
          icon: Icons.visibility_off_outlined,
          accentColor: const Color(0xFF8D6E63),
          fields: {
            'mode': const FieldHint(
              label: 'Blocks with',
              description:
                  'Auto: an opaque shape its own triangles, a model nothing. '
                  'A box or a mesh must not stick out of what is drawn.',
            ),
            'center': FieldHint(
              label: 'Box middle',
              visibleWhen: (c) => (c as Occluder3DComponent).mode == OccluderMode.box,
            ),
            'size': FieldHint(
              label: 'Box size',
              visibleWhen: (c) => (c as Occluder3DComponent).mode == OccluderMode.box,
            ),
            'level': FieldHint(
              label: 'Level of detail',
              description: "The model's level it blocks with; -1 its coarsest.",
              visibleWhen: (c) => (c as Occluder3DComponent).mode == OccluderMode.mesh,
            ),
            'occludable': const FieldHint(
              label: 'May be hidden',
              description: 'Off: never hidden by occlusion culling.',
            ),
          },
        ),
        fields: [
          FieldDefinition(
            name: 'mode',
            kind: const EnumFieldType(OccluderMode.values, fallback: OccluderMode.box, id: 'graphics.occluderMode'),
            read: (c) => (c as Occluder3DComponent).mode,
            write: (c, v) => (c as Occluder3DComponent).mode = v as OccluderMode,
          ),
          FieldDefinition(
            name: 'center',
            kind: FieldTypes.vector3,
            read: (c) => Vector3.copy((c as Occluder3DComponent).center),
            write: (c, v) => (c as Occluder3DComponent).center.setFrom(v as Vector3),
          ),
          FieldDefinition(
            name: 'size',
            kind: FieldTypes.vector3,
            read: (c) => Vector3.copy((c as Occluder3DComponent).size),
            write: (c, v) => (c as Occluder3DComponent).size.setFrom(v as Vector3),
          ),
          FieldDefinition(
            name: 'level',
            kind: FieldTypes.integer,
            read: (c) => (c as Occluder3DComponent).level,
            write: (c, v) => (c as Occluder3DComponent).level = (v as num).toInt(),
            min: -1,
          ),
          FieldDefinition(
            name: 'occludable',
            kind: FieldTypes.boolean,
            read: (c) => (c as Occluder3DComponent).occludable,
            write: (c, v) => (c as Occluder3DComponent).occludable = v as bool,
          ),
        ],
      );

  /// An entity that stays as it is ([Static3DComponent]).
  static ComponentDefinition<Static3DComponent> get still =>
      ComponentDefinition<Static3DComponent>(
        type: 'Static3DComponent',
        id: 'static_3d_c40e9b16',
        create: Static3DComponent.new,
        hints: const ComponentHints(
          dimensions: Dimensions.threeD,
          name: 'Static',
          group: '3D',
          description:
              'This entity never moves or changes in the game: a building, a '
              'tree, a rock. The engine stops looking at it each frame, so a '
              'large level costs what is in view. Code that changes it all '
              'the same calls touch().',
          icon: Icons.push_pin_outlined,
          accentColor: Color(0xFF78909C),
        ),
        fields: const [],
      );

  /// A scene's baked HLOD ([Hlod3DComponent]).
  static ComponentDefinition<Hlod3DComponent> get hlod => ComponentDefinition<Hlod3DComponent>(
    type: 'Hlod3DComponent',
    id: 'hlod_3d_5e9a2c71',
    create: Hlod3DComponent.new,
    hints: const ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'HLOD',
      group: '3D',
      description:
          "The scene's hierarchical levels of detail: its still shapes and "
          'models grouped into cells and regions, each drawn from far away as '
          'one merged, simplified mesh with its materials baked into an atlas. '
          'Build HLOD makes them; a cell that changed since is drawn as it is '
          'until the next build.',
      icon: Icons.grid_view_rounded,
      accentColor: Color(0xFF7E57C2),
      fields: {
        'model': FieldHint(
          label: 'Proxies',
          description: 'The baked proxies (a cooked model); Build HLOD writes it.',
          fileExtensions: ['jmodel'],
        ),
        'enabled': FieldHint(label: 'On'),
        'cellSize': FieldHint(
          label: 'Cell',
          description: 'Metres a side of a cell, as built.',
          editable: false,
        ),
        'regionCells': FieldHint(
          label: 'Region',
          description: 'Cells a side of a region, as built.',
          editable: false,
        ),
        'fadeSeconds': FieldHint(
          label: 'Fade',
          scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: 's'),
        ),
        'clusters': FieldHint(label: 'Clusters', editable: false),
        'cellHashes': FieldHint(label: 'Cells', editable: false, visible: false),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'model',
        kind: FieldTypes.assetRef,
        read: (c) => (c as Hlod3DComponent).model,
        write: (c, v) => (c as Hlod3DComponent).model = v as String? ?? '',
      ),
      FieldDefinition(
        name: 'enabled',
        kind: FieldTypes.boolean,
        read: (c) => (c as Hlod3DComponent).enabled,
        write: (c, v) => (c as Hlod3DComponent).enabled = v as bool,
      ),
      _decimal('cellSize', (c) => (c as Hlod3DComponent).cellSize, (c, v) => (c as Hlod3DComponent).cellSize = v, min: 1),
      FieldDefinition(
        name: 'regionCells',
        kind: FieldTypes.integer,
        read: (c) => (c as Hlod3DComponent).regionCells,
        write: (c, v) => (c as Hlod3DComponent).regionCells = (v as num).toInt().clamp(1, 64),
      ),
      _decimal('fadeSeconds', (c) => (c as Hlod3DComponent).fadeSeconds, (c, v) => (c as Hlod3DComponent).fadeSeconds = v, min: 0),
      FieldDefinition(
        name: 'clusters',
        kind: FieldTypes.list,
        read: (c) => [for (final i in (c as Hlod3DComponent).clusters) i.toJson()],
        write: (c, v) => (c as Hlod3DComponent).clusters = [
          for (final m in (v as List? ?? const [])) HlodClusterInfo.fromJson((m as Map).cast<String, dynamic>()),
        ],
      ),
      FieldDefinition(
        name: 'cellHashes',
        kind: FieldTypes.list,
        read: (c) => [for (final (x, z, h) in (c as Hlod3DComponent).cellHashes) [x, z, h]],
        write: (c, v) => (c as Hlod3DComponent).cellHashes = [
          for (final t in (v as List? ?? const []))
            if (t is List && t.length == 3) ((t[0] as num).toInt(), (t[1] as num).toInt(), (t[2] as num).toInt()),
        ],
      ),
    ],
  );

  /// Every model component.
  static List<ComponentDefinition> get all => [model, animationPlayer, socket, lod, occluder, still, hlod];

  static FieldDefinition _decimal(
    String name,
    double Function(Component c) read,
    void Function(Component c, double v) write, {
    double? min,
  }) => FieldDefinition(
    name: name,
    kind: FieldTypes.decimal,
    read: read,
    write: (c, v) => write(c, (v as num).toDouble()),
    min: min,
  );
}

/// A model's size is its loaded bounds; until it loads, a 1 m cube.
final class _ModelExtent extends ComponentExtent {
  const _ModelExtent();

  @override
  Size? sizeOf(Component component) {
    final b = (component as ModelComponent).bounds;
    return b.isEmpty
        ? const Size(1, 1)
        : Size(b.max.x - b.min.x, b.max.y - b.min.y);
  }

  @override
  bool boundsInto(Component component, Aabb3 out) {
    final b = (component as ModelComponent).bounds;
    if (b.isEmpty) {
      out.setValues(-0.5, -0.5, -0.5, 0.5, 0.5, 0.5);
    } else {
      out.setFrom(b);
    }
    return true;
  }
}
