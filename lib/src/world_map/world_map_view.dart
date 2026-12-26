/// The big map.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/widgets.dart';
import 'package:just_dart/just_dart.dart' show Vector3;

import '../camera/output_camera.dart';
import '../ecs/ecs.dart';
import 'map_guide.dart';
import 'map_space.dart';
import 'world_map_painter.dart';
import 'world_map_picture.dart';
import 'world_markers.dart';

/// Moves a [WorldMapView]: for keys, a controller, buttons.
final class WorldMapController extends ChangeNotifier {
  /// A controller for a view that starts at [center], or at the player.
  WorldMapController({Offset? center, double? scale, this.closest = 8})
    : _center = center,
      _scale = scale;

  Offset? _center;
  double? _scale;
  double _furthest = 0;

  /// The most pixels a unit can have.
  final double closest;

  /// The place in the middle, on the map; null before it was shown.
  Offset? get center => _center;

  /// Pixels a unit; null before it was shown.
  double? get scale => _scale;

  /// Goes to [place], a place on the map (`MapSpace.toMap`).
  void goTo(Offset place) {
    _center = place;
    notifyListeners();
  }

  /// Moves what is shown by [pixels].
  void pan(Offset pixels) {
    final center = _center, scale = _scale;
    if (center == null || scale == null) return;
    goTo(center + pixels / scale);
  }

  /// Zooms by [factor], more than 1 to come closer, keeping what is
  /// [from] the middle, in pixels, where it is.
  void zoom(double factor, {Offset from = Offset.zero}) {
    final center = _center, scale = _scale;
    if (center == null || scale == null) return;
    final double to = (scale * factor)
        .clamp(math.min<double>(_furthest, closest), closest)
        .toDouble();
    _center = center + from / scale - from / to;
    _scale = to;
    notifyListeners();
  }
}

/// All of a level's map, to look at and move about in: as the editor baked
/// it, the markers with their names, and the way there. A tap puts the
/// player's waypoint, or takes it away.
///
/// ```dart
/// showDialog(context: context, builder: (_) => Dialog.fullscreen(
///   child: WorldMapView(world: engine.world)));
/// ```
class WorldMapView extends StatefulWidget {
  /// The map of [world].
  const WorldMapView({
    super.key,
    required this.world,
    this.camera,
    this.map,
    this.controller,
    this.style = const MapStyle(playerSize: 11, markerSize: 11),
    this.who = EngineTags.player,
    this.facing,
    this.onTap,
  });

  /// The game's world.
  final World world;

  /// The game's camera; only needed to tell a 2-D world made in code from
  /// a 3-D one.
  final OutputCamera? camera;

  /// The map; when null, the level's own (`world.guide.map`).
  final WorldMapPicture? map;

  /// Moves it by keys or buttons.
  final WorldMapController? controller;

  /// How it looks.
  final MapStyle style;

  /// The player's tag.
  final String who;

  /// Which way the player faces; see `MiniMap.facing`.
  final double Function(Entity player)? facing;

  /// What a tap on [place], in the world, does instead of moving the
  /// waypoint.
  final void Function(Vector3 place)? onTap;

  @override
  State<WorldMapView> createState() => _WorldMapViewState();
}

class _WorldMapViewState extends State<WorldMapView>
    with SingleTickerProviderStateMixin {
  final MapSight _sight = MapSight();
  final ValueNotifier<int> _frame = ValueNotifier(0);
  late final Ticker _ticker;
  WorldMapController? _own;
  Size _size = Size.zero;
  double _zoomed = 1;

  WorldMapController get _controller =>
      widget.controller ?? (_own ??= WorldMapController());

  MapSpace get _space => MapSpace(widget.world, widget.camera);

  @override
  void initState() {
    super.initState();
    // The game may go on behind it; and while it is paused a new waypoint
    // has its way as well.
    _ticker = createTicker((_) {
      if (!widget.world.context.isDisposed) widget.world.guide.update(0);
      _frame.value++;
    })..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _own?.dispose();
    super.dispose();
  }

  Vector3? get _player =>
      _space.find(widget.who)?.getComponent<TransformComponent>()?.position;

  /// The first look: the player in the middle, and all of the map or 500
  /// units of it across.
  void _start(Size size) {
    _size = size;
    final controller = _controller;
    final file = (widget.map ?? widget.world.guide.map)?.file;
    final all = file == null
        ? size.shortestSide / 2000
        : math.min(size.width / file.width, size.height / file.height);
    controller
      .._furthest = all * 0.8
      .._scale ??= math.max(all, math.min(size.shortestSide / 500, 2))
      .._center ??= switch (_player) {
        final at? => _space.toMap(at),
        null when file != null => Offset(
          file.left + file.width / 2,
          file.top + file.height / 2,
        ),
        null => Offset.zero,
      };
  }

  void _tap(Offset at) {
    final markers = widget.world.markers;
    final space = _space;
    final place = space.toWorld(
      _sight.toMap(at, _size),
      height: _player?.y ?? 0,
    );
    if (widget.onTap case final onTap?) return onTap(place);
    final own = switch (markers[WorldMarkers.waypointId]) {
      null => null,
      final own => markers.placeOf(own),
    };
    final again =
        own != null &&
        (_sight.toView(space.toMap(own), _size) - at).distance < 22;
    markers.setWaypoint(again ? null : place);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      _start(size);
      final controller = _controller;
      return Listener(
        onPointerSignal: (event) {
          if (event is! PointerScrollEvent) return;
          controller.zoom(
            math.exp(-event.scrollDelta.dy / 400),
            from: event.localPosition - _size.center(Offset.zero),
          );
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tap(d.localPosition),
          onScaleStart: (_) => _zoomed = 1,
          onScaleUpdate: (d) {
            controller.pan(-d.focalPointDelta);
            if (d.scale != _zoomed) {
              controller.zoom(
                d.scale / _zoomed,
                from: d.localFocalPoint - _size.center(Offset.zero),
              );
              _zoomed = d.scale;
            }
          },
          child: ClipRect(
            child: CustomPaint(
              size: size,
              painter: _WorldMapViewPainter(
                controller: controller,
                space: _space,
                sight: _sight,
                style: widget.style,
                round: false,
                labels: true,
                map: widget.map,
                who: widget.who,
                facing: widget.facing,
                repaint: _frame,
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _WorldMapViewPainter extends WorldMapPainter {
  _WorldMapViewPainter({
    required this.controller,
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

  final WorldMapController controller;

  @override
  void paint(Canvas canvas, Size size) {
    if (space.world.context.isDisposed) return;
    sight
      ..center = controller._center!
      ..scale = controller._scale!;
    super.paint(canvas, size);
  }
}
