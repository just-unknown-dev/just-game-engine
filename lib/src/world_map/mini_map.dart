/// The small map in the corner.
library;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';

import '../camera/output_camera.dart';
import '../ecs/ecs.dart';
import 'map_space.dart';
import 'world_map_painter.dart';
import 'world_map_picture.dart';

/// The map round the player, in a corner of the screen: the level's map as
/// the editor baked it, the way there (`world.guide`), the markers
/// (`world.markers`) and the player. In a level without a map it is a radar.
///
/// It is a picture laid under a few icons: the 3-D scene draws nothing for
/// it.
///
/// ```dart
/// Positioned(
///   right: 16, bottom: 16, width: 180, height: 180,
///   child: MiniMap(world: engine.world, camera: engine.camera.mainCamera),
/// )
/// ```
class MiniMap extends StatefulWidget {
  /// The map round the player of [world].
  const MiniMap({
    super.key,
    required this.world,
    this.camera,
    this.map,
    this.radius = 100,
    this.turns = true,
    this.shape = BoxShape.circle,
    this.style = const MapStyle(),
    this.border = const BorderSide(color: Color(0xCCE8ECF1), width: 2),
    this.who = EngineTags.player,
    this.facing,
    this.onTap,
  });

  /// The game's world.
  final World world;

  /// The game's camera: the map turns with it.
  final OutputCamera? camera;

  /// The map; when null, the level's own (`world.guide.map`).
  final WorldMapPicture? map;

  /// How far it shows from the player to its nearest edge, in the world's
  /// units.
  final double radius;

  /// Whether it turns so that up is where the camera looks; else north (+z)
  /// is up.
  final bool turns;

  /// Whether it is round or square.
  final BoxShape shape;

  /// How it looks.
  final MapStyle style;

  /// Its edge.
  final BorderSide border;

  /// The player's tag.
  final String who;

  /// Which way the player faces, in radians clockwise from north, when it is
  /// not the way the entity does (−z).
  final double Function(Entity player)? facing;

  /// Called when it is tapped: open the big map.
  final VoidCallback? onTap;

  @override
  State<MiniMap> createState() => _MiniMapState();
}

class _MiniMapState extends State<MiniMap> with SingleTickerProviderStateMixin {
  final MapSight _sight = MapSight();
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
  Widget build(BuildContext context) {
    final round = widget.shape == BoxShape.circle;
    final map = CustomPaint(
      size: Size.infinite,
      painter: _MiniMapPainter(
        radius: widget.radius,
        turns: widget.turns,
        space: MapSpace(widget.world, widget.camera),
        sight: _sight,
        style: widget.style,
        round: round,
        labels: false,
        map: widget.map,
        who: widget.who,
        facing: widget.facing,
        repaint: _frame,
      ),
    );
    return RepaintBoundary(
      child: GestureDetector(
        onTap: widget.onTap,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            shape: widget.shape,
            border: Border.fromBorderSide(widget.border),
          ),
          child: round ? ClipOval(child: map) : ClipRect(child: map),
        ),
      ),
    );
  }
}

class _MiniMapPainter extends WorldMapPainter {
  _MiniMapPainter({
    required this.radius,
    required this.turns,
    required super.space,
    required super.sight,
    required super.style,
    required super.round,
    required super.labels,
    super.map,
    super.who,
    super.facing,
    super.repaint,
  });

  final double radius;
  final bool turns;

  @override
  void paint(Canvas canvas, Size size) {
    if (space.world.context.isDisposed) return;
    final player = space.world.allTagged(who).firstOrNull;
    final at = player?.getComponent<TransformComponent>()?.position;
    if (at != null) sight.center = space.toMap(at);
    sight
      ..scale = size.shortestSide / 2 / radius
      ..turn = turns ? -space.heading : 0;
    super.paint(canvas, size);
  }
}
