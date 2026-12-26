/// Markers over the game.
library;

import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';
import 'package:just_dart/just_dart.dart' show Ray3D, Vector3;

import '../camera/output_camera.dart';
import '../ecs/ecs.dart';
import 'marker_icons.dart';
import 'world_map_painter.dart';
import 'world_markers.dart';

/// Shows the world's markers over the game, where they are: an icon and how
/// far it is. One beyond the edge of the screen, or behind the camera, waits
/// at the edge on its side.
///
/// Lay it over the game, as big as the game:
///
/// ```dart
/// Stack(children: [
///   GameWidget(engine: engine),
///   Positioned.fill(child: MarkerLayer(
///     world: engine.world, camera: engine.camera.mainCamera)),
/// ])
/// ```
class MarkerLayer extends StatefulWidget {
  /// Shows [world]'s markers as [camera] sees them.
  const MarkerLayer({
    super.key,
    required this.world,
    required this.camera,
    this.size = 11,
    this.margin = const EdgeInsets.all(28),
    this.who = EngineTags.player,
    this.distanceText = _metres,
    this.style = const TextStyle(
      color: Color(0xFFF2F4F7),
      fontSize: 12,
      fontWeight: FontWeight.w600,
      shadows: [Shadow(blurRadius: 3)],
    ),
  });

  /// The game's world.
  final World world;

  /// The game's camera.
  final OutputCamera camera;

  /// How big the icons are, in pixels.
  final double size;

  /// How far in from the edges markers wait: clear of the rest of the
  /// screen's furniture.
  final EdgeInsets margin;

  /// The tag of who distances are from.
  final String who;

  /// What is written for a distance in the world's units; null for nothing.
  final String Function(double distance)? distanceText;

  /// Its style.
  final TextStyle style;

  static String _metres(double distance) => distance < 1000
      ? '${distance.round()} m'
      : '${(distance / 1000).toStringAsFixed(1)} km';

  @override
  State<MarkerLayer> createState() => _MarkerLayerState();
}

class _MarkerLayerState extends State<MarkerLayer>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<int> _frame = ValueNotifier(0);
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _frame.value++)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _MarkerLayerPainter(widget, _frame),
      ),
    ),
  );
}

class _MarkerLayerPainter extends CustomPainter {
  _MarkerLayerPainter(this.layer, Listenable frame) : super(repaint: frame);

  final MarkerLayer layer;
  final Vector3 _v = Vector3.zero(), _a = Vector3.zero(), _b = Vector3.zero();
  final Ray3D _ray = Ray3D();

  @override
  void paint(Canvas canvas, Size size) {
    final world = layer.world, camera = layer.camera;
    final view = camera.viewportSize;
    if (world.context.isDisposed || view.isEmpty || size.isEmpty) return;
    final player = world
        .allTagged(layer.who)
        .firstOrNull
        ?.getComponent<TransformComponent>()
        ?.position;
    final sx = size.width / view.width, sy = size.height / view.height;
    final m = layer.margin;
    final inner = Rect.fromLTRB(
      m.left,
      m.top,
      math.max(m.left + 1, size.width - m.right),
      math.max(m.top + 1, size.height - m.bottom),
    );
    final flat = camera.isPlanar;
    if (!flat) {
      camera.screenToWorldRay(view.center(Offset.zero), _ray);
      _ray
        ..atInto(0, _a)
        ..atInto(1, _b);
      _b.sub(_a);
    }
    for (final (marker, at) in world.markers.placed) {
      if (!marker.onScreen) continue;
      // Up is −y.
      _v.setValues(at.x, at.y - marker.lift, at.z);
      var behind = false;
      Offset place;
      if (flat) {
        place = camera.worldToScreen(Offset(_v.x, _v.y));
      } else {
        behind =
            (_v.x - _a.x) * _b.x + (_v.y - _a.y) * _b.y + (_v.z - _a.z) * _b.z <
            0.01;
        camera.worldToScreen3(_v, _v);
        place = Offset(_v.x, _v.y);
      }
      place = place.scale(sx, sy);
      if (behind) {
        // Seen through the camera the wrong way round: on the other side,
        // and at the bottom, where one turns to.
        final off = size.center(Offset.zero) - place;
        place = size.center(Offset.zero) + Offset(off.dx, off.dy.abs()) * 1e4;
      }
      final beyond = behind || !inner.contains(place);
      if (beyond) {
        if (!marker.staysOnEdge) {
          if (behind || !(Offset.zero & size).contains(place)) continue;
        } else {
          place =
              inner.topLeft +
              WorldMapPainter.keepInside(
                place - inner.topLeft,
                inner.size,
                0,
                round: false,
              );
        }
      }
      world.context.markerIcons.draw(
        canvas,
        marker.icon,
        place,
        layer.size,
        marker.color,
      );
      final say = layer.distanceText;
      if (say == null || player == null) continue;
      final dx = at.x - player.x, dy = at.y - player.y;
      final dz = flat ? 0.0 : at.z - player.z;
      final text = TextPainter(
        text: TextSpan(
          text: say(math.sqrt(dx * dx + dy * dy + dz * dz)),
          style: layer.style,
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text
        ..paint(canvas, place + Offset(-text.width / 2, layer.size + 3))
        ..dispose();
    }
  }

  @override
  bool shouldRepaint(_MarkerLayerPainter old) => true;
}
