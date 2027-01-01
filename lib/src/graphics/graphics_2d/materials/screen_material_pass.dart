/// Screen materials: the whole view drawn through a 2-D material of the
/// `screen` kind.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../../../ecs/ecs.dart';
import '../../../rendering/screen_pass.dart';
import 'material_2d_shader.dart';
import 'materials_2d_context.dart';
import 'screen_material_component.dart';

/// Draws the frame through the world's [ScreenMaterialComponent]: of those enabled
/// on active entities, the one with the highest order. What the engine
/// installs as its `RenderingEngine.screenPass`.
///
/// The material's values are the file's (resolved, variants laid over their
/// parents) with the component's overrides on top, handed to the shader as
/// uniforms: one draw, nothing made per frame but the frame's image — and
/// not even that where layers can be filtered: there it filters a layer the
/// frame is drawn into ([filter]).
final class ScreenMaterialPass implements ScreenPass {
  /// A pass over the world [world] gives (null for none), moving effects
  /// timed by [clock].
  ScreenMaterialPass(this.world, {this.clock});

  /// The world whose screen material is drawn.
  final World? Function() world;

  /// Seconds into the game; null stands still.
  final double Function()? clock;

  ui.FragmentShader? _shader;
  ui.FragmentShader? _filterShader;
  ui.FragmentProgram? _shaderOf;
  Material2DFile? _file;
  Map<String, Object> _overrides = const {};

  /// The screen material drawn this frame, once [active] has been asked.
  ScreenMaterialComponent? get current => _current;
  ScreenMaterialComponent? _current;

  @override
  bool get active {
    _current = null;
    _file = null;
    final w = world();
    if (w == null) return false;
    ScreenMaterialComponent? best;
    for (final entity in w.query(const [ScreenMaterialComponent])) {
      if (!entity.isActiveInHierarchy) continue;
      final c = entity.getComponent<ScreenMaterialComponent>();
      if (c == null || !c.enabled || c.material.isEmpty) continue;
      if (best == null || c.order >= best.order) best = c;
    }
    if (best == null) return false;
    final library = w.context.material2DLibrary;
    final file = library.fileOf(best.material);
    final program = library.screenProgram;
    if (file == null || program == null || file.kind != Material2DKind.screen) {
      return false;
    }
    if (!identical(program, _shaderOf)) {
      _shader?.dispose();
      _filterShader?.dispose();
      _filterShader = null;
      _shader = program.fragmentShader();
      _shaderOf = program;
    }
    _current = best;
    _file = file;
    _overrides = best.overrides;
    return true;
  }

  @override
  void paint(
    ui.Canvas canvas,
    ui.Image frame,
    ui.Size size,
    double pixelRatio,
  ) {
    final shader = _shader;
    final file = _file;
    if (shader == null || file == null) return;
    write(shader, file, _overrides, size: size, time: clock?.call() ?? 0);
    shader.setImageSampler(0, frame, filterQuality: FilterQuality.low);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  /// The material as a filter over a layer the frame is drawn into: the
  /// engine hands the shader the layer, and its size in physical pixels.
  @override
  ui.ImageFilter? filter(ui.Size size, double pixelRatio) {
    final file = _file;
    final program = _shaderOf;
    if (file == null || program == null) return null;
    final shader = _filterShader ??= program.fragmentShader();
    write(
      shader,
      file,
      _overrides,
      size: size,
      time: clock?.call() ?? 0,
      filtering: true,
      pixelRatio: pixelRatio,
    );
    return ui.ImageFilter.shader(shader);
  }

  /// Writes [file]'s values, with [overrides] on top, into [shader] for a
  /// view of [size] at [time] seconds: the layout `material_2d_screen.frag`
  /// reads. [filtering] when the shader filters a layer drawn at
  /// [pixelRatio].
  static void write(
    ui.FragmentShader shader,
    Material2DFile file,
    Map<String, Object> overrides, {
    required ui.Size size,
    double time = 0,
    bool filtering = false,
    double pixelRatio = 1,
  }) {
    final f = Float32List(uniformFloats);
    void vec4(int at, double x, double y, double z, double w) {
      f[at] = x;
      f[at + 1] = y;
      f[at + 2] = z;
      f[at + 3] = w;
    }

    double n(String key) {
      final own = overrides[key];
      if (own is num && Material2DShader.overrides(key, own)) {
        return own.toDouble();
      }
      return file.number(key);
    }

    int c(String key) {
      final own = overrides[key];
      if (own is num && Material2DShader.overrides(key, own)) {
        return own.toInt();
      }
      return file.color(key);
    }

    void rgba(int at, int argb) => vec4(
      at,
      ((argb >> 16) & 0xFF) / 255,
      ((argb >> 8) & 0xFF) / 255,
      (argb & 0xFF) / 255,
      ((argb >> 24) & 0xFF) / 255,
    );
    double on(String id) => file.isOn(id) ? 1 : 0;

    final stops = file.isOn('gradientMap')
        ? file
              .stops('gradientMap.stops')
              .take(Material2DShader.maxStops)
              .toList()
        : <(double, int)>[];
    // uSize, a vec2 (a layer filter's first uniform must be), then uMode.
    f
      ..[0] = size.width
      ..[1] = size.height;
    vec4(2, time, filtering ? 1 : 0, filtering ? pixelRatio : 1, 0);
    vec4(6, on('pixelate'), on('crt'), on('grade'), on('gradientMap'));
    vec4(10, on('greyscale'), on('scanlines'), on('vignette'), 0);
    vec4(14, n('pixelate.size'), n('crt.curvature'), n('crt.aberration'), 0);
    vec4(
      18,
      n('grade.brightness'),
      n('grade.contrast'),
      n('grade.saturation'),
      n('grade.hue'),
    );
    rgba(22, c('grade.tint'));
    vec4(
      26,
      n('gradientMap.amount'),
      n('greyscale.amount'),
      n('scanlines.amount'),
      n('scanlines.size'),
    );
    vec4(
      30,
      n('vignette.amount'),
      n('vignette.softness'),
      stops.length.toDouble(),
      0,
    );
    rgba(34, c('vignette.color'));
    for (var i = 0; i < stops.length; i++) {
      rgba(38 + i * 4, stops[i].$2);
      f[70 + i * 4] = stops[i].$1;
    }
    vec4(102, on('aberration'), on('bloom'), on('grain'), 0);
    vec4(
      106,
      n('bloom.amount'),
      n('bloom.threshold'),
      n('bloom.radius'),
      n('aberration.amount'),
    );
    vec4(110, n('grain.amount'), n('grain.size'), 0, 0);
    for (var i = 0; i < uniformFloats; i++) {
      shader.setFloat(i, f[i]);
    }
  }

  /// How many floats the screen shader's uniforms hold.
  static const int uniformFloats = 114;

  /// Lets go of the shader.
  void dispose() {
    _shader?.dispose();
    _shader = null;
    _filterShader?.dispose();
    _filterShader = null;
    _shaderOf = null;
  }
}
