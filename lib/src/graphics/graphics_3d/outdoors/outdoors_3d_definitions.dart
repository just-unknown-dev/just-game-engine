import 'package:flutter/material.dart' show IconData, Icons;
import 'package:flutter/painting.dart';

import '../../../ecs/ecs.dart';
import '../../../foundation/dimensions.dart';
import 'outdoor_components.dart';
import 'weather_look.dart';

/// How the outdoor components — time of day, weather, water, grass, what
/// sways — are saved and shown in an editor.
abstract final class Outdoors3DDefinitions {
  static const Color _accent = Color(0xFF4FC3F7);

  /// [TimeOfDayComponent].
  static ComponentDefinition<TimeOfDayComponent> get timeOfDay => _of(
    type: 'TimeOfDayComponent',
    'time_of_day_3d_7ab1c94e',
    TimeOfDayComponent.new,
    'Time of day',
    'The sun, the moon, the stars and their light, by the hour.',
    Icons.schedule,
    [
      _number<TimeOfDayComponent>(
        'hour',
        'Hour',
        (c) => c.hour,
        (c, v) => c.hour = v % 24,
        step: 0.1,
        digits: 2,
        suffix: 'h',
      ),
      _number<TimeOfDayComponent>(
        'dayMinutes',
        'A day takes',
        (c) => c.dayMinutes,
        (c, v) => c.dayMinutes = v,
        min: 0,
        step: 1,
        digits: 1,
        suffix: 'min',
        description: 'Minutes for a whole day; 0: time stands still.',
      ),
      _number<TimeOfDayComponent>(
        'day',
        'Day of year',
        (c) => c.day,
        (c, v) => c.day = v,
        min: 1,
        max: 365,
        step: 1,
        digits: 0,
      ),
      _number<TimeOfDayComponent>(
        'latitude',
        'Latitude',
        (c) => c.latitude,
        (c, v) => c.latitude = v,
        min: -90,
        max: 90,
        step: 1,
        digits: 0,
        suffix: '°',
      ),
      _number<TimeOfDayComponent>(
        'north',
        'North',
        (c) => c.north,
        (c, v) => c.north = v,
        angle: true,
        description: 'Which way north is: 0 along +Z, 90 along +X.',
      ),
      _number<TimeOfDayComponent>(
        'sunIntensity',
        'Sun',
        (c) => c.sunIntensity,
        (c, v) => c.sunIntensity = v,
        min: 0,
        step: 0.1,
      ),
      _number<TimeOfDayComponent>(
        'moonIntensity',
        'Moon',
        (c) => c.moonIntensity,
        (c, v) => c.moonIntensity = v,
        min: 0,
        step: 0.01,
      ),
      _number<TimeOfDayComponent>(
        'moonPhase',
        'Moon phase',
        (c) => c.moonPhase,
        (c, v) => c.moonPhase = v,
        min: 0,
        max: 1,
        step: 0.02,
        description: '0 new, 0.5 full.',
      ),
      _number<TimeOfDayComponent>(
        'nightBrightness',
        'Night',
        (c) => c.nightBrightness,
        (c, v) => c.nightBrightness = v,
        min: 0,
        step: 0.1,
        digits: 1,
        description: 'How much brighter than true a night without lights is.',
      ),
    ],
  );

  /// [WeatherComponent].
  static ComponentDefinition<WeatherComponent> get weather => _of(
    type: 'WeatherComponent',
    'weather_3d_2f60d8b3',
    WeatherComponent.new,
    'Weather',
    'Clouds, fog, wind, rain and snow, wet ground, lightning.',
    Icons.thunderstorm_outlined,
    [
      _choice<WeatherComponent, WeatherKind>(
        'kind',
        'Weather',
        const EnumFieldType(
          WeatherKind.values,
          fallback: WeatherKind.clear,
          id: 'graphics.weatherKind',
        ),
        (c) => c.kind,
        (c, v) => c.kind = v,
      ),
      _number<WeatherComponent>(
        'change',
        'Changes over',
        (c) => c.change,
        (c, v) => c.change = v,
        min: 0,
        step: 1,
        digits: 0,
        suffix: 's',
      ),
      _flag<WeatherComponent>(
        'automatic',
        'By itself',
        (c) => c.automatic,
        (c, v) => c.automatic = v,
        description: 'One weather turns into a likely next one.',
      ),
      _number<WeatherComponent>(
        'changeEvery',
        'About every',
        (c) => c.changeEvery,
        (c, v) => c.changeEvery = v,
        min: 0.05,
        step: 0.5,
        digits: 1,
        suffix: 'min',
        visibleWhen: (c) => c.automatic,
      ),
      _number<WeatherComponent>(
        'windDirection',
        'Wind blows',
        (c) => c.windDirection,
        (c, v) => c.windDirection = v,
        angle: true,
        description: 'The way it blows: 0 along +X, 90 along +Z.',
      ),
      _number<WeatherComponent>(
        'rainRate',
        'Drops drawn',
        (c) => c.rainRate,
        (c, v) => c.rainRate = v,
        min: 0,
        max: 1,
      ),
      _file<WeatherComponent>(
        'thunderSound',
        'Thunder',
        (c) => c.thunderSound,
        (c, v) => c.thunderSound = v,
      ),
      _count<WeatherComponent>(
        'seed',
        'Seed',
        (c) => c.seed,
        (c, v) => c.seed = v,
      ),
    ],
  );

  /// [WeatherSoundComponent].
  static ComponentDefinition<WeatherSoundComponent> get weatherSound => _of(
    type: 'WeatherSoundComponent',
    'weather_sound_3d_90c47e1a',
    WeatherSoundComponent.new,
    'Weather sound',
    'Has the entity\'s sound be as loud as the rain, the wind, day or night.',
    Icons.graphic_eq,
    [
      _choice<WeatherSoundComponent, WeatherSoundOf>(
        'of',
        'Follows',
        const EnumFieldType(
          WeatherSoundOf.values,
          fallback: WeatherSoundOf.rain,
          id: 'graphics.weatherSoundOf',
        ),
        (c) => c.of,
        (c, v) => c.of = v,
      ),
      _number<WeatherSoundComponent>(
        'volume',
        'Volume',
        (c) => c.volume,
        (c, v) => c.volume = v,
        min: 0,
        max: 1,
      ),
    ],
  );

  /// [Water3DComponent].
  static ComponentDefinition<Water3DComponent> get water => _of(
    type: 'Water3DComponent',
    'water_3d_c51e7f28',
    Water3DComponent.new,
    'Water',
    'A sea, a lake or a pool, level with the entity.',
    Icons.water,
    [
      _number<Water3DComponent>(
        'width',
        'Width',
        (c) => c.width,
        (c, v) => c.width = v,
        min: 0,
        step: 0.5,
        digits: 1,
        suffix: 'm',
        description: '0: to the horizon.',
      ),
      _number<Water3DComponent>(
        'depth',
        'Depth',
        (c) => c.depth,
        (c, v) => c.depth = v,
        min: 0,
        step: 0.5,
        digits: 1,
        suffix: 'm',
        description: '0: to the horizon.',
      ),
      _number<Water3DComponent>(
        'waves',
        'Waves',
        (c) => c.waves,
        (c, v) => c.waves = v,
        min: 0,
        max: 1,
      ),
      _number<Water3DComponent>(
        'waveLength',
        'Wave length',
        (c) => c.waveLength,
        (c, v) => c.waveLength = v,
        min: 0.5,
        step: 0.5,
        digits: 1,
        suffix: 'm',
      ),
      _number<Water3DComponent>(
        'waveDirection',
        'Waves go',
        (c) => c.waveDirection,
        (c, v) => c.waveDirection = v,
        angle: true,
      ),
      _number<Water3DComponent>(
        'choppiness',
        'Choppiness',
        (c) => c.choppiness,
        (c, v) => c.choppiness = v,
        min: 0,
        max: 1,
      ),
      _flag<Water3DComponent>(
        'windWaves',
        'Wind raises them',
        (c) => c.windWaves,
        (c, v) => c.windWaves = v,
      ),
      _number<Water3DComponent>(
        'speed',
        'Speed',
        (c) => c.speed,
        (c, v) => c.speed = v,
        min: 0,
      ),
      _color<Water3DComponent>(
        'color',
        'Colour',
        (c) => c.color,
        (c, v) => c.color = v,
      ),
      _number<Water3DComponent>(
        'clarity',
        'Clear for',
        (c) => c.clarity,
        (c, v) => c.clarity = v,
        min: 0.05,
        step: 0.2,
        digits: 1,
        suffix: 'm',
      ),
      _number<Water3DComponent>(
        'foam',
        'Foam',
        (c) => c.foam,
        (c, v) => c.foam = v,
        min: 0,
        max: 1,
      ),
      _number<Water3DComponent>(
        'shore',
        'Shore foam to',
        (c) => c.shore,
        (c, v) => c.shore = v,
        min: 0,
        suffix: 'm',
      ),
      _number<Water3DComponent>(
        'ripples',
        'Ripples',
        (c) => c.ripples,
        (c, v) => c.ripples = v,
        min: 0,
        max: 1,
      ),
      _number<Water3DComponent>(
        'roughness',
        'Roughness',
        (c) => c.roughness,
        (c, v) => c.roughness = v,
        min: 0,
        max: 1,
        step: 0.01,
      ),
      _flag<Water3DComponent>(
        'visible',
        'Visible',
        (c) => c.visible,
        (c, v) => c.visible = v,
      ),
    ],
  );

  /// [Sway3DComponent].
  static ComponentDefinition<Sway3DComponent> get sway => _of(
    type: 'Sway3DComponent',
    'sway_3d_e8042d6b',
    Sway3DComponent.new,
    'Sways in the wind',
    'Has the entity\'s model or shape lean with the wind, its foot still.',
    Icons.air,
    [
      _number<Sway3DComponent>(
        'amount',
        'Leans',
        (c) => c.amount,
        (c, v) => c.amount = v,
        min: 0,
        step: 0.01,
        description: 'Metres a metre of its height, in a storm.',
      ),
    ],
  );

  /// [Grass3DComponent].
  static ComponentDefinition<Grass3DComponent> get grass => _of(
    type: 'Grass3DComponent',
    'grass_3d_1b93fa57',
    Grass3DComponent.new,
    'Grass',
    'Grass round the camera, over a rectangle of ground.',
    Icons.grass,
    [
      _number<Grass3DComponent>(
        'width',
        'Width',
        (c) => c.width,
        (c, v) => c.width = v,
        min: 0,
        step: 0.5,
        digits: 1,
        suffix: 'm',
      ),
      _number<Grass3DComponent>(
        'depth',
        'Depth',
        (c) => c.depth,
        (c, v) => c.depth = v,
        min: 0,
        step: 0.5,
        digits: 1,
        suffix: 'm',
      ),
      _number<Grass3DComponent>(
        'density',
        'Tufts a m²',
        (c) => c.density,
        (c, v) => c.density = v,
        min: 0,
        max: 32,
        step: 0.2,
        digits: 1,
      ),
      _number<Grass3DComponent>(
        'height',
        'Height',
        (c) => c.height,
        (c, v) => c.height = v,
        min: 0.01,
        step: 0.02,
        suffix: 'm',
      ),
      _number<Grass3DComponent>(
        'unevenness',
        'Unevenness',
        (c) => c.unevenness,
        (c, v) => c.unevenness = v,
        min: 0,
        max: 1,
      ),
      _number<Grass3DComponent>(
        'reach',
        'Drawn to',
        (c) => c.reach,
        (c, v) => c.reach = v,
        min: 4,
        max: 200,
        step: 1,
        digits: 0,
        suffix: 'm',
      ),
      _color<Grass3DComponent>(
        'color',
        'Foot',
        (c) => c.color,
        (c, v) => c.color = v,
      ),
      _color<Grass3DComponent>(
        'tipColor',
        'Tip',
        (c) => c.tipColor,
        (c, v) => c.tipColor = v,
      ),
      _number<Grass3DComponent>(
        'sway',
        'Sways',
        (c) => c.sway,
        (c, v) => c.sway = v,
        min: 0,
      ),
      _count<Grass3DComponent>(
        'seed',
        'Seed',
        (c) => c.seed,
        (c, v) => c.seed = v,
      ),
      _flag<Grass3DComponent>(
        'visible',
        'Visible',
        (c) => c.visible,
        (c, v) => c.visible = v,
      ),
    ],
  );

  /// Every outdoor component.
  static List<ComponentDefinition> get all => [
    timeOfDay,
    weather,
    weatherSound,
    water,
    sway,
    grass,
  ];

  static ComponentDefinition<C> _of<C extends Component>(
    String id,
    C Function() create,
    String name,
    String description,
    IconData icon,
    List<(FieldDefinition, FieldHint)> fields, {
    required String type,
  }) => ComponentDefinition<C>(
    type: type,
    id: id,
    create: create,
    hints: ComponentHints(
      dimensions: Dimensions.threeD,
      name: name,
      group: '3D',
      description: description,
      icon: icon,
      accentColor: _accent,
      fields: {for (final (field, hint) in fields) field.name: hint},
    ),
    fields: [for (final (field, _) in fields) field],
  );

  static (FieldDefinition, FieldHint) _number<C extends Component>(
    String name,
    String label,
    double Function(C c) read,
    void Function(C c, double v) write, {
    double? min,
    double? max,
    double step = 0.05,
    int digits = 2,
    String? suffix,
    String? description,
    bool angle = false,
    bool Function(C c)? visibleWhen,
  }) => (
    FieldDefinition(
      name: name,
      kind: FieldTypes.decimal,
      read: (c) => read(c as C),
      write: (c, v) => write(c as C, (v as num).toDouble()),
      min: min,
      max: max,
    ),
    FieldHint(
      label: label,
      description: description,
      unit: angle ? AngleUnit.degrees : AngleUnit.radians,
      scrub: angle
          ? const ScrubHint(step: 1, fractionDigits: 0, suffix: '°')
          : ScrubHint(step: step, fractionDigits: digits, suffix: suffix ?? ''),
      visibleWhen: visibleWhen == null ? null : (c) => visibleWhen(c as C),
    ),
  );

  static (FieldDefinition, FieldHint) _count<C extends Component>(
    String name,
    String label,
    int Function(C c) read,
    void Function(C c, int v) write,
  ) => (
    FieldDefinition(
      name: name,
      kind: FieldTypes.integer,
      read: (c) => read(c as C),
      write: (c, v) => write(c as C, (v as num).toInt()),
    ),
    FieldHint(label: label),
  );

  static (FieldDefinition, FieldHint) _flag<C extends Component>(
    String name,
    String label,
    bool Function(C c) read,
    void Function(C c, bool v) write, {
    String? description,
  }) => (
    FieldDefinition(
      name: name,
      kind: FieldTypes.boolean,
      read: (c) => read(c as C),
      write: (c, v) => write(c as C, v as bool),
    ),
    FieldHint(label: label, description: description),
  );

  static (FieldDefinition, FieldHint) _color<C extends Component>(
    String name,
    String label,
    Color Function(C c) read,
    void Function(C c, Color v) write,
  ) => (
    FieldDefinition(
      name: name,
      kind: FieldTypes.color,
      read: (c) => read(c as C),
      write: (c, v) => write(c as C, v as Color),
    ),
    FieldHint(label: label),
  );

  static (FieldDefinition, FieldHint) _file<C extends Component>(
    String name,
    String label,
    String Function(C c) read,
    void Function(C c, String v) write,
  ) => (
    FieldDefinition(
      name: name,
      kind: FieldTypes.assetRef,
      read: (c) => read(c as C),
      write: (c, v) => write(c as C, v as String? ?? ''),
    ),
    FieldHint(
      label: label,
      fileExtensions: const ['wav', 'mp3', 'ogg', 'flac'],
    ),
  );

  static (FieldDefinition, FieldHint) _choice<C extends Component, E>(
    String name,
    String label,
    FieldType kind,
    E Function(C c) read,
    void Function(C c, E v) write,
  ) => (
    FieldDefinition(
      name: name,
      kind: kind,
      read: (c) => read(c as C),
      write: (c, v) => write(c as C, v as E),
    ),
    FieldHint(label: label),
  );
}
