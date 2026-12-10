/// Text in a 2-D world: a word on a tile, a score over a head, a question.
library;

import 'package:flutter/painting.dart';

import '../../../rendering/renderable.dart';
import '../../../rendering/renderable_component.dart';

/// How the lines of a [Text2DComponent] line up inside its [width].
enum Text2DAlign {
  /// Against the left edge.
  left,

  /// In the middle.
  center,

  /// Against the right edge.
  right,
}

/// Text drawn in the world, centred on its entity's position: moved,
/// turned, scaled, faded and sorted like any shape.
///
/// [size] and [width] are in world units, as a shape's are; so is
/// [outlineWidth], an outline drawn round each letter under its fill (for
/// text that must read over anything). [width] above 0 wraps the text into
/// lines that wide, [align]ed inside it; at 0 each line is as long as it
/// is.
///
/// [font] is a font family the game declares in its pubspec (an asset
/// font), or a package's as `packages/<package>/<family>`; empty draws in
/// the app's default. [weight] is 100 to 900, as CSS has it: 400 regular,
/// 700 bold.
class Text2DComponent extends RenderableComponent {
  /// [text] [size] world units high, in [color].
  factory Text2DComponent({
    String text = 'Text',
    double size = 24,
    Color color = const Color(0xFFFFFFFF),
    int weight = 400,
    String font = '',
    Text2DAlign align = Text2DAlign.center,
    double width = 0,
    Color outlineColor = const Color(0xFF000000),
    double outlineWidth = 0,
  }) {
    late Text2DComponent self;
    final renderable = _Text2DRenderable(
      onRender: (canvas, _) => self._draw(canvas, null, 1),
      // Faded with its colours, unless outlined: the outline would show
      // through letters made see-through, so that is faded as one layer.
      onRenderFaded: (canvas, _, tint, opacity) {
        if (self._outlined) return false;
        self._draw(canvas, tint, opacity);
        return true;
      },
      boundsOf: () => self.bounds,
      dispose: () => self._dispose(),
    );
    return self = Text2DComponent._(
      text: text,
      size: size,
      color: color,
      weight: weight,
      font: font,
      align: align,
      width: width,
      outlineColor: outlineColor,
      outlineWidth: outlineWidth,
      renderable: renderable,
    );
  }

  Text2DComponent._({
    required this.text,
    required this.size,
    required this.color,
    required this.weight,
    required this.font,
    required this.align,
    required this.width,
    required this.outlineColor,
    required this.outlineWidth,
    required super.renderable,
  });

  /// What it says; a line break starts a new line.
  String text;

  /// How high a line's letters are, in world units (the font size).
  double size;

  /// The letters' colour.
  Color color;

  /// How heavy the letters are, 100 to 900: 400 regular, 700 bold.
  int weight;

  /// The font family; empty for the app's default.
  String font;

  /// How its lines line up inside [width].
  Text2DAlign align;

  /// How wide its lines may be before they wrap, in world units; 0 for no
  /// wrapping.
  double width;

  /// The colour of the outline round each letter.
  Color outlineColor;

  /// How far the outline reaches past each letter, in world units; 0 for
  /// none.
  double outlineWidth;

  // Laid out again only when something it is drawn from changed.
  final TextPainter _fill = TextPainter(textDirection: TextDirection.ltr);
  final TextPainter _outline = TextPainter(textDirection: TextDirection.ltr);
  Object? _laidOut;

  bool get _outlined => outlineWidth > 0 && outlineColor.a > 0;

  /// The size the text takes, outline included, in world units: laid out
  /// as it would be drawn.
  Size get extent {
    _layOut(color, outlineColor);
    final grow = _outlined ? outlineWidth * 2 : 0.0;
    return Size(_fill.width + grow, _fill.height + grow);
  }

  /// Where it draws, round its entity's position.
  Rect get bounds => Rect.fromCenter(
    center: Offset.zero,
    width: extent.width,
    height: extent.height,
  );

  FontWeight get _fontWeight =>
      FontWeight.values[((weight.clamp(100, 900) / 100).round() - 1)];

  TextAlign get _textAlign => switch (align) {
    Text2DAlign.left => TextAlign.left,
    Text2DAlign.center => TextAlign.center,
    Text2DAlign.right => TextAlign.right,
  };

  void _layOut(Color fill, Color outline) {
    final key = (
      text,
      size,
      fill,
      weight,
      font,
      align,
      width,
      outline,
      _outlined ? outlineWidth : 0.0,
    );
    if (key == _laidOut) return;
    _laidOut = key;
    final style = TextStyle(
      fontSize: size > 0 ? size : 1,
      fontWeight: _fontWeight,
      fontFamily: font.isEmpty ? null : font,
      height: 1.15,
    );
    final wrap = width > 0 ? width : double.infinity;
    _fill
      ..text = TextSpan(
        text: text,
        style: style.copyWith(color: fill),
      )
      ..textAlign = _textAlign
      ..layout(minWidth: width > 0 ? width : 0, maxWidth: wrap);
    if (_outlined) {
      _outline
        ..text = TextSpan(
          text: text,
          style: style.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = outlineWidth * 2
              ..strokeJoin = StrokeJoin.round
              ..color = outline,
          ),
        )
        ..textAlign = _textAlign
        ..layout(minWidth: width > 0 ? width : 0, maxWidth: wrap);
    }
  }

  static Color _faded(Color c, Color? tint, double opacity) => Color.from(
    alpha: c.a * opacity * (tint?.a ?? 1),
    red: c.r * (tint?.r ?? 1),
    green: c.g * (tint?.g ?? 1),
    blue: c.b * (tint?.b ?? 1),
  );

  void _draw(Canvas canvas, Color? tint, double opacity) {
    if (text.isEmpty) return;
    final fill = tint == null && opacity >= 1
        ? color
        : _faded(color, tint, opacity);
    final outline = tint == null && opacity >= 1
        ? outlineColor
        : _faded(outlineColor, tint, opacity);
    _layOut(fill, outline);
    final at = Offset(-_fill.width / 2, -_fill.height / 2);
    if (_outlined) _outline.paint(canvas, at);
    _fill.paint(canvas, at);
  }

  void _dispose() {
    _fill.dispose();
    _outline.dispose();
    _laidOut = null;
  }
}

/// The renderable a [Text2DComponent] draws with: its layouts let go of
/// when it leaves its entity.
class _Text2DRenderable extends CustomRenderable {
  _Text2DRenderable({
    required super.onRender,
    required super.onRenderFaded,
    required super.boundsOf,
    required void Function() dispose,
  }) : _onDispose = dispose;

  final void Function() _onDispose;

  @override
  void dispose() => _onDispose();
}
