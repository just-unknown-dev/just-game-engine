/// How the streaming components are saved and shown.
library;

import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart' show Vector3;

import '../ecs/serialization/component_codec.dart';
import '../ecs/serialization/component_definition.dart';
import '../ecs/serialization/built_in_field_types.dart';
import '../ecs/serialization/field_type.dart';
import '../foundation/dimensions.dart';
import 'streaming_components.dart';

/// The streaming components' definitions.
abstract final class StreamingDefinitions {
  static const Color _accent = Color(0xFF26A69A);

  /// A streamed level ([WorldStreamingComponent]).
  static ComponentDefinition<WorldStreamingComponent> get worldStreaming => ComponentDefinition<WorldStreamingComponent>(
    type: 'WorldStreamingComponent',
    id: 'world_streaming_3c8e51a4',
    create: WorldStreamingComponent.new,
    hints: const ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'World Streaming',
      group: 'Streaming',
      description:
          'A streamed level: its cells, which Build Streaming cuts the level '
          'into, load around the player (or the camera) and unload beyond '
          'their grid\'s range, a few milliseconds a frame.',
      icon: Icons.travel_explore_rounded,
      accentColor: _accent,
      fields: {
        'enabled': FieldHint(label: 'On'),
        'scene': FieldHint(label: 'Built from', editable: false),
        'layers': FieldHint(
          label: 'Grids',
          description: 'Each grid\'s cell size (as built) and the ranges its cells load within and unload beyond, in metres.',
        ),
        'cells': FieldHint(label: 'Cells', editable: false),
        'frameBudgetMs': FieldHint(
          label: 'Budget',
          description: 'Milliseconds a frame for making and removing entities.',
          scrub: ScrubHint(step: 0.25, fractionDigits: 2, suffix: 'ms'),
        ),
        'maxLoading': FieldHint(label: 'Reading at once'),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'enabled',
        kind: FieldTypes.boolean,
        read: (c) => (c as WorldStreamingComponent).enabled,
        write: (c, v) => (c as WorldStreamingComponent).enabled = v as bool,
      ),
      FieldDefinition(
        name: 'scene',
        kind: FieldTypes.text,
        read: (c) => (c as WorldStreamingComponent).scene,
        write: (c, v) => (c as WorldStreamingComponent).scene = v as String? ?? '',
      ),
      FieldDefinition(
        name: 'layers',
        kind: FieldTypes.list,
        read: (c) => [for (final l in (c as WorldStreamingComponent).layers) l.toJson()],
        write: (c, v) => (c as WorldStreamingComponent).layers = [
          for (final m in (v as List? ?? const [])) StreamingLayerInfo.fromJson((m as Map).cast<String, dynamic>()),
        ],
      ),
      FieldDefinition(
        name: 'cells',
        kind: FieldTypes.list,
        read: (c) => [for (final i in (c as WorldStreamingComponent).cells) i.toJson()],
        write: (c, v) => (c as WorldStreamingComponent).cells = [
          for (final m in (v as List? ?? const [])) StreamingCellInfo.fromJson((m as Map).cast<String, dynamic>()),
        ],
      ),
      FieldDefinition(
        name: 'frameBudgetMs',
        kind: FieldTypes.decimal,
        read: (c) => (c as WorldStreamingComponent).frameBudgetMs,
        write: (c, v) => (c as WorldStreamingComponent).frameBudgetMs = (v as num).toDouble(),
        min: 0.1,
        max: 100,
      ),
      FieldDefinition(
        name: 'maxLoading',
        kind: FieldTypes.integer,
        read: (c) => (c as WorldStreamingComponent).maxLoading,
        write: (c, v) => (c as WorldStreamingComponent).maxLoading = (v as num).toInt().clamp(1, 16),
      ),
    ],
  );

  /// What a streamed level loads around ([StreamingSourceComponent]).
  static ComponentDefinition<StreamingSourceComponent> get source => ComponentDefinition<StreamingSourceComponent>(
    type: 'StreamingSourceComponent',
    id: 'streaming_source_7b2d90e6',
    create: StreamingSourceComponent.new,
    hints: const ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Streaming Source',
      group: 'Streaming',
      description:
          'A streamed level loads its cells around this entity: the player, a '
          'vehicle. With none, the camera is the source.',
      icon: Icons.my_location_rounded,
      accentColor: _accent,
      fields: {
        'enabled': FieldHint(label: 'On'),
        'rangeScale': FieldHint(
          label: 'Range',
          description: 'Its ranges as a share of each grid\'s (2: twice as far).',
          scrub: ScrubHint(step: 0.05, fractionDigits: 2, suffix: '×'),
        ),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'enabled',
        kind: FieldTypes.boolean,
        read: (c) => (c as StreamingSourceComponent).enabled,
        write: (c, v) => (c as StreamingSourceComponent).enabled = v as bool,
      ),
      FieldDefinition(
        name: 'rangeScale',
        kind: FieldTypes.decimal,
        read: (c) => (c as StreamingSourceComponent).rangeScale,
        write: (c, v) => (c as StreamingSourceComponent).rangeScale = (v as num).toDouble(),
        min: 0.05,
        max: 20,
      ),
    ],
  );

  /// How an entity is streamed ([StreamingComponent]).
  static ComponentDefinition<StreamingComponent> get streaming => ComponentDefinition<StreamingComponent>(
    type: 'StreamingComponent',
    id: 'streaming_4f61c2b8',
    create: StreamingComponent.new,
    hints: const ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Streaming',
      group: 'Streaming',
      description:
          'How this entity takes part in a streamed level: streamed or always '
          'loaded, in which grid, and whether what the game does to it is kept '
          'while its cell is unloaded.',
      icon: Icons.layers_rounded,
      accentColor: _accent,
      fields: {
        'mode': FieldHint(
          label: 'Streamed',
          description:
              'Auto: streamed unless it must always be there (a camera, the sun, '
              'a moving body, a character) or is too big for a cell.',
        ),
        'layer': FieldHint(
          label: 'Grid',
          description: 'The grid it goes in, by name ("near", "far"); empty: picked by its size.',
        ),
        'persist': FieldHint(
          label: 'Keep changes',
          description: 'Kept as the game left it while its cell is unloaded; destroyed, it stays destroyed.',
        ),
        'key': FieldHint(label: 'Key', editable: false, visible: false),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'mode',
        kind: const EnumFieldType(StreamingMode.values, fallback: StreamingMode.auto, id: 'streaming.mode'),
        read: (c) => (c as StreamingComponent).mode,
        write: (c, v) => (c as StreamingComponent).mode = v as StreamingMode,
      ),
      FieldDefinition(
        name: 'layer',
        kind: FieldTypes.text,
        read: (c) => (c as StreamingComponent).layer,
        write: (c, v) => (c as StreamingComponent).layer = v as String? ?? '',
      ),
      FieldDefinition(
        name: 'persist',
        kind: FieldTypes.boolean,
        read: (c) => (c as StreamingComponent).persist,
        write: (c, v) => (c as StreamingComponent).persist = v as bool,
      ),
      FieldDefinition(
        name: 'key',
        kind: FieldTypes.text,
        read: (c) => (c as StreamingComponent).key,
        write: (c, v) => (c as StreamingComponent).key = v as String? ?? '',
      ),
    ],
  );

  /// A sub-level loaded while a source is in a box ([StreamingVolumeComponent]).
  static ComponentDefinition<StreamingVolumeComponent> get volume => ComponentDefinition<StreamingVolumeComponent>(
    type: 'StreamingVolumeComponent',
    id: 'streaming_volume_92e4a7d3',
    create: StreamingVolumeComponent.new,
    hints: const ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Streaming Volume',
      group: 'Streaming',
      description:
          'A sub-level: its scene loaded while the player (or the camera) is in '
          'this box or within the margin of it, and let go once they have left. '
          'Placed where it was made, or as this entity is.',
      icon: Icons.door_sliding_outlined,
      accentColor: _accent,
      fields: {
        'scene': FieldHint(
          label: 'Sub-level',
          description: 'The scene it loads.',
          fileExtensions: ['json'],
        ),
        'size': FieldHint(label: 'Size', description: 'The box, metres across.'),
        'margin': FieldHint(
          label: 'Margin',
          description: 'How far outside the box it starts loading, in metres.',
          scrub: ScrubHint(step: 0.5, fractionDigits: 1, suffix: 'm'),
        ),
        'relative': FieldHint(
          label: 'Place as the volume',
          description: 'Its origin at this entity, turned and scaled with it; off: where it was made.',
        ),
        'enabled': FieldHint(label: 'On'),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'scene',
        kind: FieldTypes.assetRef,
        read: (c) => (c as StreamingVolumeComponent).scene,
        write: (c, v) => (c as StreamingVolumeComponent).scene = v as String? ?? '',
      ),
      FieldDefinition(
        name: 'size',
        kind: FieldTypes.vector3,
        read: (c) => (c as StreamingVolumeComponent).size,
        write: (c, v) => (c as StreamingVolumeComponent).size = v as Vector3,
      ),
      FieldDefinition(
        name: 'margin',
        kind: FieldTypes.decimal,
        read: (c) => (c as StreamingVolumeComponent).margin,
        write: (c, v) => (c as StreamingVolumeComponent).margin = (v as num).toDouble(),
        min: 0,
        max: 10000,
      ),
      FieldDefinition(
        name: 'relative',
        kind: FieldTypes.boolean,
        read: (c) => (c as StreamingVolumeComponent).relative,
        write: (c, v) => (c as StreamingVolumeComponent).relative = v as bool,
      ),
      FieldDefinition(
        name: 'enabled',
        kind: FieldTypes.boolean,
        read: (c) => (c as StreamingVolumeComponent).enabled,
        write: (c, v) => (c as StreamingVolumeComponent).enabled = v as bool,
      ),
    ],
  );

  /// Every streaming component.
  static List<ComponentCodec> get all => [worldStreaming, source, streaming, volume];
}
