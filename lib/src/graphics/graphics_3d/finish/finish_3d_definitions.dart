import 'package:flutter/material.dart' show Icons;
import 'package:flutter/painting.dart';
import 'package:just_dart/just_dart.dart' show Vector3;

import '../../../ecs/ecs.dart';
import '../../../foundation/dimensions.dart';
import 'post_process_volume_component.dart';

typedef _Volume = PostProcessVolumeComponent;

/// How [PostProcessVolumeComponent] is saved and shown in an editor.
abstract final class Finish3DDefinitions {
  /// [PostProcessVolumeComponent].
  static ComponentDefinition<PostProcessVolumeComponent>
  get postProcessVolume => ComponentDefinition<PostProcessVolumeComponent>(
    type: 'PostProcessVolumeComponent',
    id: 'post_process_volume_5d1c70e4',
    create: PostProcessVolumeComponent.new,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: 'Post-process volume',
      group: '3D',
      description:
          'Exposure, colours, focus and lens of the picture: everywhere, or '
          'for a camera inside a box.',
      icon: Icons.camera_outlined,
      accentColor: const Color(0xFFAB47BC),
      fields: {
        'everywhere': FieldHint(label: 'Everywhere'),
        'size': FieldHint(
          label: 'Size',
          visibleWhen: (c) => !(c as _Volume).everywhere,
        ),
        'blend': FieldHint(
          label: 'Blends over',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 1, suffix: 'm'),
          visibleWhen: (c) => !(c as _Volume).everywhere,
        ),
        'priority': FieldHint(
          label: 'Priority',
          description: 'Later ones go over earlier ones.',
          scrub: const ScrubHint(step: 1, fractionDigits: 0),
        ),
        'weight': FieldHint(
          label: 'Weight',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
        ),
        'setsExposure': FieldHint(label: 'Exposure'),
        'exposure': FieldHint(
          label: 'Stops',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsExposure,
        ),
        'autoExposure': FieldHint(
          label: 'Adapts',
          description:
              'Brightens dark places and dims bright ones, as an eye does.',
          visibleWhen: (c) => (c as _Volume).setsExposure,
        ),
        'autoMin': FieldHint(
          label: 'Least',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => _adapts(c),
        ),
        'autoMax': FieldHint(
          label: 'Most',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => _adapts(c),
        ),
        'autoSpeedUp': FieldHint(
          label: 'To light',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 1, suffix: '/s'),
          visibleWhen: (c) => _adapts(c),
        ),
        'autoSpeedDown': FieldHint(
          label: 'To dark',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 1, suffix: '/s'),
          visibleWhen: (c) => _adapts(c),
        ),
        'setsColors': FieldHint(label: 'Colours'),
        'temperature': FieldHint(
          label: 'Warmth',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'tint': FieldHint(
          label: 'Tint',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'saturation': FieldHint(
          label: 'Saturation',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'contrast': FieldHint(
          label: 'Contrast',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'filter': FieldHint(
          label: 'Filter',
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'shadows': FieldHint(
          label: 'Shadows',
          description: 'Grey leaves them.',
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'midtones': FieldHint(
          label: 'Midtones',
          description: 'Grey leaves them.',
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'highlights': FieldHint(
          label: 'Highlights',
          description: 'Grey leaves them.',
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'lookup': FieldHint(
          label: 'Lookup table',
          description:
              'An image of blue slices side by side, 256 x 16 or 1024 x 32.',
          fileExtensions: const ['png'],
          visibleWhen: (c) => (c as _Volume).setsColors,
        ),
        'lookupStrength': FieldHint(
          label: 'Its strength',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => _looksUp(c),
        ),
        'setsFocus': FieldHint(label: 'Focus'),
        'focusBlur': FieldHint(
          label: 'Blur',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsFocus,
        ),
        'focusDistance': FieldHint(
          label: 'Distance',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 1, suffix: 'm'),
          visibleWhen: (c) => (c as _Volume).setsFocus,
        ),
        'focusRange': FieldHint(
          label: 'Sharp either side',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 1, suffix: 'm'),
          visibleWhen: (c) => (c as _Volume).setsFocus,
        ),
        'focusNear': FieldHint(
          label: 'Blurred before',
          description: '0 leaves what is near sharp.',
          scrub: const ScrubHint(step: 0.1, fractionDigits: 1, suffix: 'm'),
          visibleWhen: (c) => (c as _Volume).setsFocus,
        ),
        'focusFar': FieldHint(
          label: 'Blurred behind',
          description: '0 leaves what is far sharp.',
          scrub: const ScrubHint(step: 0.5, fractionDigits: 1, suffix: 'm'),
          visibleWhen: (c) => (c as _Volume).setsFocus,
        ),
        'focusSize': FieldHint(
          label: 'Widest blur',
          scrub: const ScrubHint(step: 0.001, fractionDigits: 3),
          visibleWhen: (c) => (c as _Volume).setsFocus,
        ),
        'setsLens': FieldHint(label: 'Lens'),
        'vignette': FieldHint(
          label: 'Vignette',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsLens,
        ),
        'vignetteStart': FieldHint(
          label: 'Vignette starts',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsLens,
        ),
        'grain': FieldHint(
          label: 'Grain',
          scrub: const ScrubHint(step: 0.01, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsLens,
        ),
        'motionBlur': FieldHint(
          label: 'Motion blur',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsLens,
        ),
        'bloom': FieldHint(
          label: 'Bloom',
          scrub: const ScrubHint(step: 0.05, fractionDigits: 2),
          visibleWhen: (c) => (c as _Volume).setsLens,
        ),
      },
    ),
    fields: [
      FieldDefinition(
        name: 'everywhere',
        kind: FieldTypes.boolean,
        read: (c) => (c as _Volume).everywhere,
        write: (c, v) => (c as _Volume).everywhere = v as bool,
      ),
      FieldDefinition(
        name: 'size',
        kind: FieldTypes.vector3,
        read: (c) => (c as _Volume).size,
        write: (c, v) => (c as _Volume).size = v as Vector3,
      ),
      _decimal('blend', (c) => c.blend, (c, v) => c.blend = v, min: 0),
      _decimal('priority', (c) => c.priority, (c, v) => c.priority = v),
      _decimal(
        'weight',
        (c) => c.weight,
        (c, v) => c.weight = v,
        min: 0,
        max: 1,
      ),
      FieldDefinition(
        name: 'setsExposure',
        kind: FieldTypes.boolean,
        read: (c) => (c as _Volume).setsExposure,
        write: (c, v) => (c as _Volume).setsExposure = v as bool,
      ),
      _decimal('exposure', (c) => c.exposure, (c, v) => c.exposure = v),
      FieldDefinition(
        name: 'autoExposure',
        kind: FieldTypes.boolean,
        read: (c) => (c as _Volume).autoExposure,
        write: (c, v) => (c as _Volume).autoExposure = v as bool,
      ),
      _decimal('autoMin', (c) => c.autoMin, (c, v) => c.autoMin = v, min: 0),
      _decimal('autoMax', (c) => c.autoMax, (c, v) => c.autoMax = v, min: 0),
      _decimal(
        'autoSpeedUp',
        (c) => c.autoSpeedUp,
        (c, v) => c.autoSpeedUp = v,
        min: 0,
      ),
      _decimal(
        'autoSpeedDown',
        (c) => c.autoSpeedDown,
        (c, v) => c.autoSpeedDown = v,
        min: 0,
      ),
      FieldDefinition(
        name: 'setsColors',
        kind: FieldTypes.boolean,
        read: (c) => (c as _Volume).setsColors,
        write: (c, v) => (c as _Volume).setsColors = v as bool,
      ),
      _decimal(
        'temperature',
        (c) => c.temperature,
        (c, v) => c.temperature = v,
        min: -1,
        max: 1,
      ),
      _decimal('tint', (c) => c.tint, (c, v) => c.tint = v, min: -1, max: 1),
      _decimal(
        'saturation',
        (c) => c.saturation,
        (c, v) => c.saturation = v,
        min: 0,
      ),
      _decimal('contrast', (c) => c.contrast, (c, v) => c.contrast = v, min: 0),
      _color('filter', (c) => c.filter, (c, v) => c.filter = v),
      _color('shadows', (c) => c.shadows, (c, v) => c.shadows = v),
      _color('midtones', (c) => c.midtones, (c, v) => c.midtones = v),
      _color('highlights', (c) => c.highlights, (c, v) => c.highlights = v),
      FieldDefinition(
        name: 'lookup',
        kind: FieldTypes.assetRef,
        read: (c) => (c as _Volume).lookup,
        write: (c, v) => (c as _Volume).lookup = v as String? ?? '',
      ),
      _decimal(
        'lookupStrength',
        (c) => c.lookupStrength,
        (c, v) => c.lookupStrength = v,
        min: 0,
        max: 1,
      ),
      FieldDefinition(
        name: 'setsFocus',
        kind: FieldTypes.boolean,
        read: (c) => (c as _Volume).setsFocus,
        write: (c, v) => (c as _Volume).setsFocus = v as bool,
      ),
      _decimal(
        'focusBlur',
        (c) => c.focusBlur,
        (c, v) => c.focusBlur = v,
        min: 0,
        max: 1,
      ),
      _decimal(
        'focusDistance',
        (c) => c.focusDistance,
        (c, v) => c.focusDistance = v,
        min: 0,
      ),
      _decimal(
        'focusRange',
        (c) => c.focusRange,
        (c, v) => c.focusRange = v,
        min: 0,
      ),
      _decimal(
        'focusNear',
        (c) => c.focusNear,
        (c, v) => c.focusNear = v,
        min: 0,
      ),
      _decimal('focusFar', (c) => c.focusFar, (c, v) => c.focusFar = v, min: 0),
      _decimal(
        'focusSize',
        (c) => c.focusSize,
        (c, v) => c.focusSize = v,
        min: 0,
        max: 0.1,
      ),
      FieldDefinition(
        name: 'setsLens',
        kind: FieldTypes.boolean,
        read: (c) => (c as _Volume).setsLens,
        write: (c, v) => (c as _Volume).setsLens = v as bool,
      ),
      _decimal(
        'vignette',
        (c) => c.vignette,
        (c, v) => c.vignette = v,
        min: 0,
        max: 1,
      ),
      _decimal(
        'vignetteStart',
        (c) => c.vignetteStart,
        (c, v) => c.vignetteStart = v,
        min: 0,
        max: 1,
      ),
      _decimal('grain', (c) => c.grain, (c, v) => c.grain = v, min: 0, max: 1),
      _decimal(
        'motionBlur',
        (c) => c.motionBlur,
        (c, v) => c.motionBlur = v,
        min: 0,
        max: 1,
      ),
      _decimal('bloom', (c) => c.bloom, (c, v) => c.bloom = v, min: 0),
    ],
  );

  static bool _adapts(Component c) =>
      (c as _Volume).setsExposure && c.autoExposure;

  static bool _looksUp(Component c) =>
      (c as _Volume).setsColors && c.lookup.isNotEmpty;

  /// Every component here.
  static List<ComponentDefinition> get all => [postProcessVolume];

  static FieldDefinition _decimal(
    String name,
    double Function(_Volume c) read,
    void Function(_Volume c, double v) write, {
    double? min,
    double? max,
  }) => FieldDefinition(
    name: name,
    kind: FieldTypes.decimal,
    read: (c) => read(c as _Volume),
    write: (c, v) => write(c as _Volume, (v as num).toDouble()),
    min: min,
    max: max,
  );

  static FieldDefinition _color(
    String name,
    Color Function(_Volume c) read,
    void Function(_Volume c, Color v) write,
  ) => FieldDefinition(
    name: name,
    kind: FieldTypes.color,
    read: (c) => read(c as _Volume),
    write: (c, v) => write(c as _Volume, v as Color),
  );
}
