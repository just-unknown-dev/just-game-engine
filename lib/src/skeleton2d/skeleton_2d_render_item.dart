/// Draws a 2-D skeleton: every part, in its slots' order, in one pass.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:just_dart/just_dart.dart' show Matrix4;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../ecs/ecs.dart';
import '../graphics/graphics_2d/lighting/lighting_2d_item.dart';
import '../rendering/render_items_component.dart';
import '../sprites/atlas/atlas.dart' show SpriteRegion;
import 'skeleton_2d_component.dart';

/// Draws a [Skeleton2DComponent]'s skeleton: each slot's part, where its
/// bones are between the last two fixed steps, as textured triangles — a
/// rectangle for a stiff part, its mesh (its points where the bones that
/// hold them put them) for one that bends — consecutive parts on one atlas
/// page and blend in one `drawVertices`. Lit and shadowed as 2-D lighting
/// asks ([Lighting2DItem]).
final class Skeleton2DRenderItem extends RenderItem implements Lighting2DItem {
  /// The item for [component].
  Skeleton2DRenderItem(this.component);

  /// What it draws.
  final Skeleton2DComponent component;

  @override
  int get layer => component.layer;

  @override
  int get zOrder => component.zOrder;

  @override
  bool get visible => component.instance?.atlas != null;

  final Matrix4 _owner = Matrix4.identity();
  final Map<ui.Image, ui.ImageShader> _shaders = {};
  Float64List _bones = Float64List(0), _points = Float64List(0);
  Float32List _positions = Float32List(0), _uvs = Float32List(0);
  Int32List _colors = Int32List(0);
  Uint16List _indices = Uint16List(0);
  int _vertices = 0, _indexCount = 0;

  @override
  void render(ui.Canvas canvas, RenderContext context, Entity owner) =>
      _draw(canvas, context, owner, null);

  @override
  bool paintNormals(
    ui.Canvas canvas,
    RenderContext context,
    Entity owner, {
    required bool flat,
  }) {
    if (!flat) return false;
    _draw(canvas, context, owner, const ui.Color(Lighting2DItem.flatNormal));
    return true;
  }

  @override
  bool paintSilhouette(ui.Canvas canvas, RenderContext context, Entity owner) {
    if (!component.castsShadows) return false;
    _draw(canvas, context, owner, ui.Color(Lighting2DItem.casterColor(8)));
    return true;
  }

  /// Draws every part; [solid] in that colour where the parts are opaque
  /// (lighting's buffers), else as they look.
  void _draw(
    ui.Canvas canvas,
    RenderContext context,
    Entity owner,
    ui.Color? solid,
  ) {
    final instance = component.instance;
    final atlas = instance?.atlas;
    if (instance == null || atlas == null) return;
    final transform = owner.getComponent<TransformComponent>();
    if (transform == null) return;
    transform.interpolatedToWorldInto(_owner, context.interpolation);
    final m = _owner.storage;
    final data = instance.data;
    final pose = instance.pose;
    final flip = component.facesLeft ? -1.0 : 1.0;
    final scale = component.scale == 0 ? 1.0 : 1 / component.scale;
    final tint = component.tint?.toARGB32() ?? 0xFFFFFFFF;
    if (_bones.length != instance.world.length) {
      _bones = Float64List(instance.world.length);
    }
    instance.worldAt(context.interpolation, _bones);

    /// Puts the point at (x, y) in the skeleton's space into the world, as
    /// vertex [v].
    void place(int v, double x, double y) {
      final sx = x * flip * scale, sy = y * scale;
      _positions[v * 2] = m[0] * sx + m[4] * sy + m[12];
      _positions[v * 2 + 1] = m[1] * sx + m[5] * sy + m[13];
    }

    ui.Image? page;
    var blend = Slot2DBlend.normal;
    void flush() {
      final image = page;
      if (_indexCount == 0 || image == null) {
        _vertices = _indexCount = 0;
        return;
      }
      final shader = _shaders[image] ??= ui.ImageShader(
        image,
        ui.TileMode.clamp,
        ui.TileMode.clamp,
        Matrix4.identity().storage,
      );
      final paint = ui.Paint()
        ..shader = shader
        ..filterQuality = component.pixelArt
            ? ui.FilterQuality.none
            : ui.FilterQuality.low
        ..blendMode = solid != null ? ui.BlendMode.srcOver : _blendOf(blend);
      if (solid != null) {
        paint.colorFilter = ui.ColorFilter.mode(solid, ui.BlendMode.srcIn);
      }
      canvas.drawVertices(
        ui.Vertices.raw(
          ui.VertexMode.triangles,
          Float32List.sublistView(_positions, 0, _vertices * 2),
          textureCoordinates: Float32List.sublistView(_uvs, 0, _vertices * 2),
          colors: solid != null
              ? null
              : Int32List.sublistView(_colors, 0, _vertices),
          indices: Uint16List.sublistView(_indices, 0, _indexCount),
        ),
        ui.BlendMode.modulate,
        paint,
      );
      _vertices = _indexCount = 0;
    }

    for (var drawn = 0; drawn < data.slotCount; drawn++) {
      final s = pose.drawOrder[drawn];
      final attachment = data.attachment(
        s,
        pose.attachments[s],
        skin: component.skin,
      );
      if (attachment == null || attachment.kind == Attachment2DKind.box) {
        continue;
      }
      final region = atlas.getRegion(attachment.imageAt(instance.elapsed));
      if (region == null || region.pageIndex >= atlas.pages.length) continue;
      final image = atlas.pages[region.pageIndex].image;
      if (image == null) continue;
      final mesh = attachment.isMesh ? data.meshOf(attachment) : null;
      final adds = mesh?.pointCount ?? 4;
      // 16-bit indices: a batch holds at most 65535 vertices.
      if (adds > 65535) continue;
      final slot = data.file.slots[s];
      if (!identical(image, page) ||
          slot.blend != blend ||
          _vertices + adds > 65535) {
        flush();
        page = image;
        blend = slot.blend;
      }
      final first = _vertices;
      final color = _multiply(pose.colors[s], tint).toSigned(32);
      if (mesh != null) {
        _room(_vertices + adds, _indexCount + mesh.triangles.length);
        if (_points.length < adds * 2) _points = Float64List(adds * 2);
        mesh.skin(_bones, data.slotBones[s], _points);
        for (var i = 0; i < adds; i++) {
          place(first + i, _points[i * 2], _points[i * 2 + 1]);
          final (u, v) = _onPage(region, mesh.uvs[i * 2], mesh.uvs[i * 2 + 1]);
          _uvs[(first + i) * 2] = u;
          _uvs[(first + i) * 2 + 1] = v;
          _colors[first + i] = color;
        }
        for (final i in mesh.triangles) {
          _indices[_indexCount++] = first + i;
        }
        _vertices += adds;
        continue;
      }
      _room(_vertices + 4, _indexCount + 6);
      final o = data.slotBones[s] * 6;

      // The part's rectangle in its bone: its source size (or the size it
      // asks for), the trimmed frame placed within it.
      final sw = region.sourceSize.width, sh = region.sourceSize.height;
      final w = attachment.width > 0 ? attachment.width : sw;
      final h = attachment.height > 0 ? attachment.height : sh;
      final fx = sw > 0 ? w / sw : 1.0, fy = sh > 0 ? h / sh : 1.0;
      final frameW = region.rotated ? region.frame.height : region.frame.width;
      final frameH = region.rotated ? region.frame.width : region.frame.height;
      final left =
          -w / 2 + (region.trimmed ? region.spriteSourceOffset.dx * fx : 0);
      final top =
          -h / 2 + (region.trimmed ? region.spriteSourceOffset.dy * fy : 0);
      final right = left + frameW * fx, bottom = top + frameH * fy;
      final r = attachment.rotation * math.pi / 180;
      final cr = math.cos(r), sr = math.sin(r);
      var k = 0;
      for (final (lx, ly) in [
        (left, top),
        (right, top),
        (right, bottom),
        (left, bottom),
      ]) {
        // In the bone: stretched, turned, placed; then in the skeleton.
        final ax = lx * attachment.scaleX, ay = ly * attachment.scaleY;
        final bx = ax * cr - ay * sr + attachment.x;
        final by = ax * sr + ay * cr + attachment.y;
        place(
          first + k,
          _bones[o] * bx + _bones[o + 1] * by + _bones[o + 4],
          _bones[o + 2] * bx + _bones[o + 3] * by + _bones[o + 5],
        );
        k++;
      }
      // Where the corners are on the page: a rotated region is stored a
      // quarter turn clockwise.
      final f = region.frame;
      final corners = region.rotated
          ? [
              (f.right, f.top),
              (f.right, f.bottom),
              (f.left, f.bottom),
              (f.left, f.top),
            ]
          : [
              (f.left, f.top),
              (f.right, f.top),
              (f.right, f.bottom),
              (f.left, f.bottom),
            ];
      for (var c = 0; c < 4; c++) {
        _uvs[(first + c) * 2] = corners[c].$1;
        _uvs[(first + c) * 2 + 1] = corners[c].$2;
        _colors[first + c] = color;
      }
      final i = _indexCount;
      _indices
        ..[i] = first
        ..[i + 1] = first + 1
        ..[i + 2] = first + 2
        ..[i + 3] = first
        ..[i + 4] = first + 2
        ..[i + 5] = first + 3;
      _indexCount += 6;
      _vertices += 4;
    }
    flush();
  }

  /// Where a mesh point at ([u], [v]) on [region]'s whole picture is on
  /// its atlas page, in pixels — kept on the trimmed frame.
  static (double, double) _onPage(SpriteRegion region, double u, double v) {
    final f = region.frame;
    final frameW = region.rotated ? f.height : f.width;
    final frameH = region.rotated ? f.width : f.height;
    var px = u * region.sourceSize.width;
    var py = v * region.sourceSize.height;
    if (region.trimmed) {
      px -= region.spriteSourceOffset.dx;
      py -= region.spriteSourceOffset.dy;
    }
    px = px.clamp(0, frameW).toDouble();
    py = py.clamp(0, frameH).toDouble();
    // A rotated region is stored a quarter turn clockwise.
    return region.rotated
        ? (f.right - py, f.top + px)
        : (f.left + px, f.top + py);
  }

  void _room(int vertices, int indices) {
    if (_positions.length < vertices * 2) {
      final size = math.max(vertices, _positions.length);
      _positions = Float32List(size * 2)..setAll(0, _positions);
      _uvs = Float32List(size * 2)..setAll(0, _uvs);
      _colors = Int32List(size)..setAll(0, _colors);
    }
    if (_indices.length < indices) {
      final size = math.max(indices, _indices.length * 2);
      _indices = Uint16List(size)..setAll(0, _indices);
    }
  }

  static ui.BlendMode _blendOf(Slot2DBlend blend) => switch (blend) {
    Slot2DBlend.normal => ui.BlendMode.srcOver,
    Slot2DBlend.additive => ui.BlendMode.plus,
    Slot2DBlend.multiply => ui.BlendMode.multiply,
    Slot2DBlend.screen => ui.BlendMode.screen,
  };

  /// Two ARGB colours multiplied channel by channel (in arithmetic: the
  /// web's bit operators are 32-bit and signed).
  static int _multiply(int a, int b) {
    if (b == 0xFFFFFFFF) return a;
    var out = 0;
    for (final place in const [0x1000000, 0x10000, 0x100, 1]) {
      final x = (a ~/ place) % 256, y = (b ~/ place) % 256;
      out += (x * y / 255).round() * place;
    }
    return out;
  }
}
