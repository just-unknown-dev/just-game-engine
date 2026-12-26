/// Draws a map: its pictures, the way there, the markers and the player.
library;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';
import 'map_guide.dart';
import 'map_space.dart';
import 'marker_icons.dart';
import 'world_map_picture.dart';
import 'world_markers.dart';

/// What part of a map is shown, and how.
@internal
final class MapSight {
  /// The place in the middle, on the map.
  Offset center = Offset.zero;

  /// Pixels a unit.
  double scale = 1;

  /// How far the map is turned, clockwise, in radians.
  double turn = 0;

  /// Where [at] on the map is in a view of [size].
  Offset toView(Offset at, Size size) {
    final d = (at - center) * scale;
    final c = math.cos(turn), s = math.sin(turn);
    return Offset(
      size.width / 2 + d.dx * c - d.dy * s,
      size.height / 2 + d.dx * s + d.dy * c,
    );
  }

  /// The place on the map at [at] in a view of [size].
  Offset toMap(Offset at, Size size) {
    final d = at - Offset(size.width / 2, size.height / 2);
    final c = math.cos(turn), s = math.sin(turn);
    return center + Offset(d.dx * c + d.dy * s, -d.dx * s + d.dy * c) / scale;
  }
}

/// How a map looks.
final class MapStyle {
  /// The usual look.
  const MapStyle({
    this.background = const Color(0xFF1B2026),
    this.route = const Color(0xFFB07CFF),
    this.routeWidth = 5,
    this.player = const Color(0xFFFFFFFF),
    this.playerSize = 9,
    this.markerSize = 9,
    this.label = const TextStyle(
      color: Color(0xFFF2F4F7),
      fontSize: 12,
      fontWeight: FontWeight.w600,
      shadows: [Shadow(blurRadius: 3)],
    ),
  });

  /// What is shown beyond the pictures, for a game without them; a baked
  /// map brings its own.
  final Color background;

  /// The colour of the way there.
  final Color route;

  /// How wide that is, in pixels.
  final double routeWidth;

  /// The colour of the player's arrow.
  final Color player;

  /// How big that is, in pixels.
  final double playerSize;

  /// How big markers are, in pixels.
  final double markerSize;

  /// The style of the markers' names.
  final TextStyle label;
}

/// Paints a map as [MapSight] has it.
@internal
class WorldMapPainter extends CustomPainter {
  /// Paints [space]'s world.
  WorldMapPainter({
    required this.space,
    required this.sight,
    required this.style,
    required this.round,
    required this.labels,
    this.map,
    this.who = EngineTags.player,
    this.facing,
    super.repaint,
  });

  /// Where things are.
  final MapSpace space;

  /// What part is shown.
  final MapSight sight;

  /// How it looks.
  final MapStyle style;

  /// Whether the map is round: markers stay at the edge of a circle.
  final bool round;

  /// Whether markers have their names beside them.
  final bool labels;

  /// The pictures; null for none.
  final WorldMapPicture? map;

  WorldMapPicture? get _shown => map ?? space.world.guide.map;

  /// The player's tag.
  final String who;

  /// Which way the player faces, when the entity itself does not say.
  final double Function(Entity player)? facing;

  /// Pictures of tiles that are drawn fewer pixels wide than this make way
  /// for the one of all of it.
  static const double _smallest = 96;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRect(Offset.zero & size, Paint()..color = _background);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..rotate(sight.turn)
      ..scale(sight.scale)
      ..translate(-sight.center.dx, -sight.center.dy);
    _paintPictures(canvas, size);
    _paintRoute(canvas);
    canvas.restore();
    _paintMarkers(canvas, size);
    _paintPlayer(canvas, size);
  }

  Color get _background {
    final hex = _shown?.file.background.replaceFirst('#', '') ?? '';
    final value = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    return value == null ? style.background : Color(0xFF000000 | value);
  }

  void _paintPictures(Canvas canvas, Size size) {
    final map = _shown;
    if (map == null) return;
    final file = map.file;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    if (map.overview case final all?) {
      canvas.drawImageRect(
        all,
        Rect.fromLTWH(0, 0, all.width.toDouble(), all.height.toDouble()),
        Rect.fromLTWH(file.left, file.top, file.width, file.height),
        paint,
      );
      if (file.tileSize * sight.scale < _smallest) return;
    }
    // What is in view, whichever way it is turned.
    final reach = size.longestSide / sight.scale * 0.7072;
    final seen = Rect.fromCenter(
      center: sight.center,
      width: math.min(size.width / sight.scale * 1.42, reach * 2),
      height: math.min(size.height / sight.scale * 1.42, reach * 2),
    );
    int index(double at, double from) => ((at - from) / file.tileSize).floor();
    final x0 = math.max(0, index(seen.left, file.left));
    final x1 = math.min(file.columns - 1, index(seen.right, file.left));
    final y0 = math.max(0, index(seen.top, file.top));
    final y1 = math.min(file.rows - 1, index(seen.bottom, file.top));
    if ((x1 - x0 + 1) * (y1 - y0 + 1) > map.keep) return;
    for (var row = y0; row <= y1; row++) {
      for (var column = x0; column <= x1; column++) {
        final image = map.tile(column, row);
        if (image == null) continue;
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Rect.fromLTWH(
            file.left + column * file.tileSize,
            file.top + row * file.tileSize,
            file.tileSize,
            file.tileSize,
          ),
          paint,
        );
      }
    }
  }

  void _paintRoute(Canvas canvas) {
    final guide = space.world.guide;
    if (!guide.hasPath) return;
    final flat = space.isFlat;
    final path = Path();
    var first = true;
    for (final p in guide.path) {
      final y = flat ? p.y : -p.z;
      first ? path.moveTo(p.x, y) : path.lineTo(p.x, y);
      first = false;
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = style.route
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..strokeWidth = style.routeWidth / sight.scale,
    );
  }

  void _paintMarkers(Canvas canvas, Size size) {
    final icons = space.world.context.markerIcons;
    final radius = style.markerSize;
    final view = Offset.zero & size;
    for (final (marker, at) in space.world.markers.placed) {
      if (!marker.onMap) continue;
      var place = sight.toView(space.toMap(at), size);
      if (marker.staysOnEdge) {
        place = keepInside(place, size, radius + 3, round: round);
      } else if (!view.inflate(radius).contains(place)) {
        continue;
      }
      icons.draw(canvas, marker.icon, place, radius, marker.color);
      if (labels && marker.label.isNotEmpty) {
        final text = TextPainter(
          text: TextSpan(text: marker.label, style: style.label),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: 220);
        text
          ..paint(canvas, place + Offset(radius + 5, -text.height / 2))
          ..dispose();
      }
    }
  }

  void _paintPlayer(Canvas canvas, Size size) {
    final player = space.world.allTagged(who).firstOrNull;
    final at = player?.getComponent<TransformComponent>()?.position;
    if (player == null || at == null) return;
    final place = sight.toView(space.toMap(at), size);
    if (!(Offset.zero & size).inflate(style.playerSize).contains(place)) return;
    canvas
      ..save()
      ..translate(place.dx, place.dy)
      ..rotate((facing?.call(player) ?? space.facingOf(player)) + sight.turn);
    space.world.context.markerIcons.draw(
      canvas,
      'arrow',
      Offset.zero,
      style.playerSize,
      style.player,
    );
    canvas.restore();
  }

  /// [at], or where the line to it from the middle of a view of [size]
  /// meets its edge, [margin] in.
  static Offset keepInside(
    Offset at,
    Size size,
    double margin, {
    required bool round,
  }) {
    final middle = size.center(Offset.zero);
    final d = at - middle;
    if (d == Offset.zero) return at;
    final w = math.max(1.0, size.width / 2 - margin);
    final h = math.max(1.0, size.height / 2 - margin);
    final over = round
        ? math.sqrt(d.dx * d.dx / (w * w) + d.dy * d.dy / (h * h))
        : math.max(d.dx.abs() / w, d.dy.abs() / h);
    return over <= 1 ? at : middle + d / over;
  }

  @override
  bool shouldRepaint(WorldMapPainter old) => true;
}
