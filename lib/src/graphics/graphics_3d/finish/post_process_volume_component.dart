import 'dart:ui' show Color;

import 'package:just_dart/just_dart.dart' show Vector3;

import '../../../ecs/ecs.dart';

// Plain data with no GPU imports, so scenes that hold it load everywhere.

/// Changes how the picture is finished — its exposure, colours, focus and
/// lens — everywhere, or for a camera inside a box round its entity.
///
/// Only the parts switched on ([setsExposure], [setsColors], [setsFocus],
/// [setsLens]) are changed; volumes over each other are laid on in order of
/// [priority], each as far as its [weight] and how deep the camera is in
/// its [blend] say. Under them all are the renderer's own settings
/// (`Graphics3D.renderer.post`).
///
/// ```dart
/// // A cold, dim cellar the camera's eye gets used to.
/// PostProcessVolumeComponent(
///   everywhere: false,
///   size: Vector3(12, 4, 20),
///   blend: 3,
///   setsExposure: true, autoExposure: true,
///   setsColors: true, temperature: -0.4, saturation: 0.7,
/// )
/// ```
class PostProcessVolumeComponent extends Component {
  /// A volume; the defaults cover everything and change nothing.
  PostProcessVolumeComponent({
    this.everywhere = true,
    Vector3? size,
    this.blend = 2,
    this.priority = 0,
    this.weight = 1,
    this.setsExposure = false,
    this.exposure = 0,
    this.autoExposure = false,
    this.autoMin = 0.25,
    this.autoMax = 6,
    this.autoSpeedUp = 3,
    this.autoSpeedDown = 1.2,
    this.setsColors = false,
    this.temperature = 0,
    this.tint = 0,
    this.saturation = 1,
    this.contrast = 1,
    this.filter = const Color(0xFFFFFFFF),
    this.shadows = const Color(0xFF808080),
    this.midtones = const Color(0xFF808080),
    this.highlights = const Color(0xFF808080),
    this.lookup = '',
    this.lookupStrength = 1,
    this.setsFocus = false,
    this.focusBlur = 1,
    this.focusDistance = 5,
    this.focusRange = 1.5,
    this.focusNear = 2,
    this.focusFar = 12,
    this.focusSize = 0.012,
    this.setsLens = false,
    this.vignette = 0,
    this.vignetteStart = 0.45,
    this.grain = 0,
    this.motionBlur = 0,
    this.bloom = 0.6,
  }) : size = size ?? Vector3(10, 10, 10);

  /// Whether it goes for every camera, wherever it is.
  bool everywhere;

  /// The box's size, metres, round the entity and turned with it.
  Vector3 size;

  /// How far outside the box it starts to be seen, metres.
  double blend;

  /// Later ones go over earlier ones.
  double priority;

  /// How much of it is seen, 0..1.
  double weight;

  /// Whether the exposure is changed.
  bool setsExposure;

  /// In stops: 1 is twice as bright.
  double exposure;

  /// Whether the exposure adapts to how bright the picture is.
  bool autoExposure;

  /// The least it may multiply the light by.
  double autoMin;

  /// The most it may multiply the light by.
  double autoMax;

  /// How fast it gets used to brighter light, per second.
  double autoSpeedUp;

  /// How fast it gets used to the dark, per second.
  double autoSpeedDown;

  /// Whether the colours are changed.
  bool setsColors;

  /// Warmer above 0, colder below, -1..1.
  double temperature;

  /// Magenta above 0, green below, -1..1.
  double tint;

  /// How strong the colours are: 0 is grey, 1 as they are.
  double saturation;

  /// How far dark and bright are apart: 1 is as they are.
  double contrast;

  /// The light is seen through this colour.
  Color filter;

  /// Where the dark parts lean: grey leaves them.
  Color shadows;

  /// Where the middle leans: grey leaves it.
  Color midtones;

  /// Where the bright parts lean: grey leaves them.
  Color highlights;

  /// An image of a lookup table for the colours: slices of blue side by
  /// side, 256 x 16 or 1024 x 32. Empty for none.
  String lookup;

  /// How much of [lookup] is used, 0..1.
  double lookupStrength;

  /// Whether what is out of focus blurs.
  bool setsFocus;

  /// How strong the blur is, 0..1.
  double focusBlur;

  /// The distance in focus, metres.
  double focusDistance;

  /// How far either side is still sharp, metres.
  double focusRange;

  /// How far before that things are wholly blurred, metres; 0: never.
  double focusNear;

  /// How far behind that things are wholly blurred, metres; 0: never.
  double focusFar;

  /// The widest blur, as a share of the picture's height.
  double focusSize;

  /// Whether the lens is changed: vignette, grain, motion blur, bloom.
  bool setsLens;

  /// How dark the corners get, 0..1.
  double vignette;

  /// Where that starts: 0 the middle, 1 the corner.
  double vignetteStart;

  /// Film grain, about 0..0.2.
  double grain;

  /// The share of the time between frames the shutter is open, 0..1.
  double motionBlur;

  /// How strong the bloom is, where the renderer draws it.
  double bloom;
}
