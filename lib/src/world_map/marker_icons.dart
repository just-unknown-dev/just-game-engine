/// The pictures of markers.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../ecs/engine_context.dart';

/// Draws a marker's picture: centred on (0, 0), about [radius] in size, in
/// [color].
typedef MarkerIcon = void Function(Canvas canvas, double radius, Color color);

/// Marker pictures by name. The engine's are `dot`, `ring`, `diamond`,
/// `star`, `flag`, `pin`, `arrow`, `cross`, `house` and `skull`; add your own:
///
/// ```dart
/// context.markerIcons.add('key', (canvas, radius, color) { … });
/// ```
final class MarkerIcons {
  /// With the engine's own.
  MarkerIcons() {
    _icons.addAll(_builtIn);
  }

  final Map<String, MarkerIcon> _icons = {};

  /// The names there are.
  Iterable<String> get names => _icons.keys;

  /// Adds [icon] as [name], in place of one of that name.
  void add(String name, MarkerIcon icon) => _icons[name] = icon;

  /// Draws the one called [name] (a dot when there is none) at [at].
  void draw(Canvas canvas, String name, Offset at, double radius, Color color) {
    canvas
      ..save()
      ..translate(at.dx, at.dy);
    (_icons[name] ?? _dot)(canvas, radius, color);
    canvas.restore();
  }
}

/// An engine's marker pictures.
extension ContextMarkerIcons on EngineContext {
  /// The pictures markers can have.
  MarkerIcons get markerIcons => slot(MarkerIcons, MarkerIcons.new);
}

const Map<String, MarkerIcon> _builtIn = {
  'dot': _dot,
  'ring': _ring,
  'diamond': _diamond,
  'star': _star,
  'flag': _flag,
  'pin': _pin,
  'arrow': _arrow,
  'cross': _cross,
  'house': _house,
  'skull': _skull,
};

const Color _edge = Color(0xCC10141A);

void _filled(Canvas canvas, Path path, double radius, Color color) => canvas
  ..drawPath(
    path,
    Paint()
      ..color = _edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.35
      ..strokeJoin = StrokeJoin.round,
  )
  ..drawPath(path, Paint()..color = color);

Path _shape(double r, List<(double, double)> points) =>
    Path()
      ..addPolygon([for (final (x, y) in points) Offset(x * r, y * r)], true);

void _dot(Canvas canvas, double r, Color color) => _filled(
  canvas,
  Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r * 0.6)),
  r,
  color,
);

void _ring(Canvas canvas, double r, Color color) {
  final hollow = Paint()..style = PaintingStyle.stroke;
  canvas
    ..drawCircle(
      Offset.zero,
      r * 0.75,
      hollow
        ..color = _edge
        ..strokeWidth = r * 0.6,
    )
    ..drawCircle(
      Offset.zero,
      r * 0.75,
      hollow
        ..color = color
        ..strokeWidth = r * 0.3,
    );
}

void _diamond(Canvas canvas, double r, Color color) => _filled(
  canvas,
  _shape(r, const [(0, -0.9), (0.7, 0), (0, 0.9), (-0.7, 0)]),
  r,
  color,
);

void _star(Canvas canvas, double r, Color color) => _filled(
  canvas,
  Path()..addPolygon([
    for (var i = 0; i < 10; i++)
      Offset.fromDirection(
        -math.pi / 2 + i * math.pi / 5,
        r * (i.isEven ? 1 : 0.45),
      ),
  ], true),
  r,
  color,
);

void _flag(Canvas canvas, double r, Color color) => _filled(
  canvas,
  _shape(r, const [
    (-0.6, -1),
    (0.8, -0.6),
    (-0.4, -0.1),
    (-0.4, 1),
    (-0.6, 1),
  ]),
  r,
  color,
);

void _pin(Canvas canvas, double r, Color color) {
  final path = Path()
    ..moveTo(0, r)
    ..cubicTo(-r * 0.2, r * 0.4, -r * 0.7, 0, -r * 0.7, -r * 0.35)
    ..arcToPoint(Offset(r * 0.7, -r * 0.35), radius: Radius.circular(r * 0.7))
    ..cubicTo(r * 0.7, 0, r * 0.2, r * 0.4, 0, r)
    ..close();
  _filled(canvas, path, r, color);
  canvas.drawCircle(Offset(0, -r * 0.35), r * 0.25, Paint()..color = _edge);
}

void _arrow(Canvas canvas, double r, Color color) => _filled(
  canvas,
  _shape(r, const [(0, -1), (0.7, 0.8), (0, 0.4), (-0.7, 0.8)]),
  r,
  color,
);

void _cross(Canvas canvas, double r, Color color) => _filled(
  canvas,
  _shape(r, const [
    (-0.25, -0.8),
    (0.25, -0.8),
    (0.25, -0.25),
    (0.8, -0.25),
    (0.8, 0.25),
    (0.25, 0.25),
    (0.25, 0.8),
    (-0.25, 0.8),
    (-0.25, 0.25),
    (-0.8, 0.25),
    (-0.8, -0.25),
    (-0.25, -0.25),
  ]),
  r,
  color,
);

void _house(Canvas canvas, double r, Color color) => _filled(
  canvas,
  _shape(r, const [
    (0, -0.9),
    (0.9, -0.1),
    (0.6, -0.1),
    (0.6, 0.8),
    (-0.6, 0.8),
    (-0.6, -0.1),
    (-0.9, -0.1),
  ]),
  r,
  color,
);

void _skull(Canvas canvas, double r, Color color) {
  _filled(
    canvas,
    Path()
      ..addOval(
        Rect.fromCenter(
          center: Offset(0, -r * 0.2),
          width: r * 1.5,
          height: r * 1.3,
        ),
      )
      ..addRect(Rect.fromLTRB(-r * 0.4, r * 0.2, r * 0.4, r * 0.8)),
    r,
    color,
  );
  final eye = Paint()..color = _edge;
  canvas
    ..drawCircle(Offset(-r * 0.3, -r * 0.15), r * 0.2, eye)
    ..drawCircle(Offset(r * 0.3, -r * 0.15), r * 0.2, eye);
}
