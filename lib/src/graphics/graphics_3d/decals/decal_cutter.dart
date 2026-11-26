import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Aabb3, Matrix4, Vector3;
import 'package:just_graphics_engine/assets.dart'
    show PrimitiveData, VertexOffsets, kSkinFloats, kVertexFloats;
import 'package:just_graphics_engine/renderer.dart' show kPaletteFloats;

/// A decal's box in the world: where it sits ([cx], [cy], [cz]), its three
/// axes — [right] across it, [up] along it, [out] out of the surface it
/// lies on — and half its width, height and depth.
final class DecalBox {
  DecalBox._(
    this.cx,
    this.cy,
    this.cz,
    this.right,
    this.up,
    this.out,
    this.halfWidth,
    this.halfHeight,
    this.halfDepth,
  );

  /// A box at [center] facing out along [normal] (out of the surface),
  /// [width] by [height], reaching [depth] through it, turned [turn]
  /// radians about [normal]. With no turn, its up leans toward the world's
  /// up (-Y in the engine) where it can, else toward +Z.
  factory DecalBox.facing(
    Vector3 center,
    Vector3 normal,
    double width,
    double height,
    double depth,
    double turn,
  ) {
    final n = Vector3.copy(normal);
    if (n.length < 1e-9) n.setValues(0, 0, -1);
    n.normalize();
    // Up before the turn: the world's up (-Y) laid on the surface, or +Z on
    // a floor or a ceiling.
    final worldUp = n.y.abs() > 0.95 ? Vector3(0, 0, 1) : Vector3(0, -1, 0);
    final up = worldUp - n * worldUp.dot(n);
    up.normalize();
    final right = up.cross(n)..normalize();
    // Turned about the normal.
    final c = math.cos(turn), s = math.sin(turn);
    final r = right * c + up * s;
    final u = up * c - right * s;
    return DecalBox._(
      center.x,
      center.y,
      center.z,
      (r.x, r.y, r.z),
      (u.x, u.y, u.z),
      (n.x, n.y, n.z),
      width / 2,
      height / 2,
      depth / 2,
    );
  }

  /// Where it sits.
  final double cx, cy, cz;

  /// Its axes: across, along, and out of the surface (unit, square).
  final (double, double, double) right, up, out;

  /// Half its width, height and depth.
  final double halfWidth, halfHeight, halfDepth;

  /// The world box holding it.
  Aabb3 get bounds {
    final ex =
        (right.$1 * halfWidth).abs() +
        (up.$1 * halfHeight).abs() +
        (out.$1 * halfDepth).abs();
    final ey =
        (right.$2 * halfWidth).abs() +
        (up.$2 * halfHeight).abs() +
        (out.$2 * halfDepth).abs();
    final ez =
        (right.$3 * halfWidth).abs() +
        (up.$3 * halfHeight).abs() +
        (out.$3 * halfDepth).abs();
    return Aabb3()
      ..setValues(cx - ex, cy - ey, cz - ez, cx + ex, cy + ey, cz + ez);
  }
}

/// How a cut decal looks: where on its texture it is, its tint and
/// opacity, how it fades on surfaces it meets at an angle and toward the
/// ends of its depth, and how far it is lifted off them.
final class DecalLook {
  /// A look.
  const DecalLook({
    required this.uv,
    this.tint = (1, 1, 1),
    this.opacity = 1,
    this.cosStart = 0.42,
    this.cosEnd = 0.09,
    this.lift = 0.0025,
    this.depthFade = 0.6,
  });

  /// (u0, v0, u1, v1) on its texture.
  final (double, double, double, double) uv;

  /// Linear RGB.
  final (double, double, double) tint;

  /// 0–1.
  final double opacity;

  /// Fully shown on a surface whose normal is within this cosine of the
  /// decal's facing; not at all below [cosEnd].
  final double cosStart, cosEnd;

  /// Metres lifted off the surface along its facing, so it never fights it
  /// for depth.
  final double lift;

  /// From this share of its half-depth out from its middle, it fades, to
  /// nothing at its box's near and far faces: a surface that leaves the box
  /// (round a corner, over a bump) is not cut off with a hard line. 1 for
  /// no fade.
  final double depthFade;
}

/// Vertices ([kVertexFloats] each, the renderer's layout), triangles and —
/// for a decal cut from a skinned mesh — each vertex's joints and weights
/// ([kSkinFloats] each), that a decal is cut into.
final class DecalGeometry {
  Float32List _vertices = Float32List(64 * kVertexFloats);
  Float32List _skin = Float32List(0);
  Uint32List _indices = Uint32List(96);
  int _vertexCount = 0;
  int _indexCount = 0;
  bool _skinned = false;

  /// Vertices written.
  int get vertexCount => _vertexCount;

  /// Indices written: three a triangle.
  int get indexCount => _indexCount;

  /// The vertices written ([vertexCount] × [kVertexFloats] floats).
  Float32List get vertices =>
      Float32List.sublistView(_vertices, 0, _vertexCount * kVertexFloats);

  /// The indices written.
  Uint32List get indices => Uint32List.sublistView(_indices, 0, _indexCount);

  /// Each vertex's joints and weights ([kSkinFloats] floats each), for one
  /// cut from a skinned mesh; null otherwise.
  Float32List? get skin => _skinned
      ? Float32List.sublistView(_skin, 0, _vertexCount * kSkinFloats)
      : null;

  /// Forgets what was written.
  void clear() {
    _vertexCount = 0;
    _indexCount = 0;
    _skinned = false;
  }

  int _addVertex() {
    final need = (_vertexCount + 1) * kVertexFloats;
    if (need > _vertices.length) {
      _vertices = Float32List(_vertices.length * 2)..setAll(0, _vertices);
    }
    if (_skinned && (_vertexCount + 1) * kSkinFloats > _skin.length) {
      var length = math.max(64 * kSkinFloats, _skin.length * 2);
      while (length < (_vertexCount + 1) * kSkinFloats) {
        length *= 2;
      }
      _skin = Float32List(length)..setAll(0, _skin);
    }
    return _vertexCount++;
  }

  void _addTriangle(int a, int b, int c) {
    if (_indexCount + 3 > _indices.length) {
      _indices = Uint32List(_indices.length * 2)..setAll(0, _indices);
    }
    _indices
      ..[_indexCount++] = a
      ..[_indexCount++] = b
      ..[_indexCount++] = c;
  }
}

// Vertex offsets in floats.
const int _pos = VertexOffsets.position ~/ 4;
const int _nrm = VertexOffsets.normal ~/ 4;
const int _tan = VertexOffsets.tangent ~/ 4;
const int _uv = VertexOffsets.uv ~/ 4;
const int _col = VertexOffsets.color ~/ 4;

// Floats a clipped point holds: a, b, c (along the box's right, up and out
// from its middle), its normal in the world, and how much of each of its
// triangle's three corners it is (to find a skinned point's bind pose).
const int _k = 9;

/// Cuts a decal from triangles: those of a primitive's that lie in its box
/// and face it, clipped to the box, with the decal's texture laid over them
/// as seen along its facing.
final class DecalCutter {
  // A clipped polygon (up to 9 points of [_k] floats) and the next one.
  Float64List _poly = Float64List(16 * _k);
  Float64List _next = Float64List(16 * _k);
  final Matrix4 _inverse = Matrix4.identity();
  final Aabb3 _local = Aabb3();
  // A skinned mesh posed: each vertex in the world, its normal, and its
  // blended skin matrix's turn (3 × 3, rows).
  Float64List _posed = Float64List(0);
  Float64List _turns = Float64List(0);

  /// Cuts [box] from [data]'s triangles, placed in the world by [world],
  /// into [into] — its vertices in the world, or through [toSpace] (world to
  /// another space: a moving thing's own) when given. Returns how many
  /// triangles it added.
  int cut(
    DecalBox box,
    PrimitiveData data,
    Matrix4 world,
    DecalLook look,
    DecalGeometry into, {
    Matrix4? toSpace,
  }) {
    final v = data.vertices;
    final idx = data.indices;
    final w = world.storage;
    // The box's world bounds, taken into the primitive's own space, to skip
    // triangles nowhere near it without moving them.
    _inverse
      ..setFrom(world)
      ..invert();
    final local = _local;
    box.bounds.transformInto(_inverse, local);
    final lx0 = local.min.x, ly0 = local.min.y, lz0 = local.min.z;
    final lx1 = local.max.x, ly1 = local.max.y, lz1 = local.max.z;
    // Normals go through the inverse transpose of the world's turn.
    final iv = _inverse.storage;
    final s = toSpace?.storage;
    var added = 0;
    for (var t = 0; t + 2 < idx.length; t += 3) {
      final i0 = idx[t] * kVertexFloats;
      final i1 = idx[t + 1] * kVertexFloats;
      final i2 = idx[t + 2] * kVertexFloats;
      final x0 = v[i0 + _pos], y0 = v[i0 + _pos + 1], z0 = v[i0 + _pos + 2];
      final x1 = v[i1 + _pos], y1 = v[i1 + _pos + 1], z1 = v[i1 + _pos + 2];
      final x2 = v[i2 + _pos], y2 = v[i2 + _pos + 1], z2 = v[i2 + _pos + 2];
      if (math.max(x0, math.max(x1, x2)) < lx0 ||
          math.min(x0, math.min(x1, x2)) > lx1 ||
          math.max(y0, math.max(y1, y2)) < ly0 ||
          math.min(y0, math.min(y1, y2)) > ly1 ||
          math.max(z0, math.max(z1, z2)) < lz0 ||
          math.min(z0, math.min(z1, z2)) > lz1) {
        continue;
      }
      for (var corner = 0; corner < 3; corner++) {
        final o = corner == 0 ? i0 : (corner == 1 ? i1 : i2);
        final px = v[o + _pos], py = v[o + _pos + 1], pz = v[o + _pos + 2];
        final nx0 = v[o + _nrm], ny0 = v[o + _nrm + 1], nz0 = v[o + _nrm + 2];
        _corner(
          box,
          corner,
          w[0] * px + w[4] * py + w[8] * pz + w[12],
          w[1] * px + w[5] * py + w[9] * pz + w[13],
          w[2] * px + w[6] * py + w[10] * pz + w[14],
          // Inverse transpose: the inverse's columns as rows.
          iv[0] * nx0 + iv[1] * ny0 + iv[2] * nz0,
          iv[4] * nx0 + iv[5] * ny0 + iv[6] * nz0,
          iv[8] * nx0 + iv[9] * ny0 + iv[10] * nz0,
        );
      }
      added += _cutTriangle(box, look, into, (k, angleAlpha) {
        _emit(into, box, look, angleAlpha, k * _k, s);
      });
    }
    return added;
  }

  /// Cuts [box] from a skinned primitive's triangles as [palette] poses
  /// them ([kPaletteFloats] floats a joint: the top three rows of each
  /// joint's matrix, as the renderer skins by), placed by [world], into
  /// [into] — its vertices in the primitive's bind pose, each with the
  /// joints and weights of where it lies, so the renderer skins the decal
  /// with the same palette and it moves as the body does. Returns how many
  /// triangles it added.
  int cutSkinned(
    DecalBox box,
    PrimitiveData data,
    Matrix4 world,
    Float32List palette,
    DecalLook look,
    DecalGeometry into,
  ) {
    final skin = data.skin;
    if (skin == null) return cut(box, data, world, look, into);
    final v = data.vertices;
    final idx = data.indices;
    final count = v.length ~/ kVertexFloats;
    _pose(v, skin, count, world, palette);
    final b = box.bounds;
    final bx0 = b.min.x, by0 = b.min.y, bz0 = b.min.z;
    final bx1 = b.max.x, by1 = b.max.y, bz1 = b.max.z;
    if (!into._skinned) {
      if (into._vertexCount > 0) {
        throw StateError('A skinned cut into geometry holding a rigid one.');
      }
      into._skinned = true;
      final room = into._vertices.length ~/ kVertexFloats * kSkinFloats;
      if (into._skin.length < room) into._skin = Float32List(room);
    }
    var added = 0;
    for (var t = 0; t + 2 < idx.length; t += 3) {
      final a0 = idx[t], a1 = idx[t + 1], a2 = idx[t + 2];
      final p = _posed;
      final o0 = a0 * 6, o1 = a1 * 6, o2 = a2 * 6;
      if (math.max(p[o0], math.max(p[o1], p[o2])) < bx0 ||
          math.min(p[o0], math.min(p[o1], p[o2])) > bx1 ||
          math.max(p[o0 + 1], math.max(p[o1 + 1], p[o2 + 1])) < by0 ||
          math.min(p[o0 + 1], math.min(p[o1 + 1], p[o2 + 1])) > by1 ||
          math.max(p[o0 + 2], math.max(p[o1 + 2], p[o2 + 2])) < bz0 ||
          math.min(p[o0 + 2], math.min(p[o1 + 2], p[o2 + 2])) > bz1) {
        continue;
      }
      for (var corner = 0; corner < 3; corner++) {
        final o = (corner == 0 ? a0 : (corner == 1 ? a1 : a2)) * 6;
        _corner(
          box,
          corner,
          p[o],
          p[o + 1],
          p[o + 2],
          p[o + 3],
          p[o + 4],
          p[o + 5],
        );
      }
      added += _cutTriangle(box, look, into, (k, angleAlpha) {
        _emitSkinned(
          into,
          box,
          look,
          angleAlpha,
          k * _k,
          v,
          skin,
          a0,
          a1,
          a2,
          world,
        );
      });
    }
    return added;
  }

  /// Every vertex posed by [palette] and placed by [world]: its place and
  /// normal into [_posed], its skin's turn into [_turns].
  void _pose(
    Float32List v,
    Float32List skin,
    int count,
    Matrix4 world,
    Float32List palette,
  ) {
    if (_posed.length < count * 6) {
      _posed = Float64List(count * 6);
      _turns = Float64List(count * 9);
    }
    final w = world.storage;
    _inverse
      ..setFrom(world)
      ..invert();
    final iv = _inverse.storage;
    final joints = palette.length ~/ kPaletteFloats;
    final m = Float64List(12);
    for (var i = 0; i < count; i++) {
      m.fillRange(0, 12, 0);
      final so = i * kSkinFloats;
      for (var k = 0; k < 4; k++) {
        final weight = skin[so + 4 + k];
        if (weight <= 0) continue;
        final j = skin[so + k].round();
        if (j < 0 || j >= joints) continue;
        final r = j * kPaletteFloats;
        for (var e = 0; e < 12; e++) {
          m[e] += palette[r + e] * weight;
        }
      }
      final o = i * kVertexFloats;
      final x = v[o + _pos], y = v[o + _pos + 1], z = v[o + _pos + 2];
      final sx = m[0] * x + m[1] * y + m[2] * z + m[3];
      final sy = m[4] * x + m[5] * y + m[6] * z + m[7];
      final sz = m[8] * x + m[9] * y + m[10] * z + m[11];
      final nx0 = v[o + _nrm], ny0 = v[o + _nrm + 1], nz0 = v[o + _nrm + 2];
      final snx = m[0] * nx0 + m[1] * ny0 + m[2] * nz0;
      final sny = m[4] * nx0 + m[5] * ny0 + m[6] * nz0;
      final snz = m[8] * nx0 + m[9] * ny0 + m[10] * nz0;
      final p = i * 6;
      _posed
        ..[p] = w[0] * sx + w[4] * sy + w[8] * sz + w[12]
        ..[p + 1] = w[1] * sx + w[5] * sy + w[9] * sz + w[13]
        ..[p + 2] = w[2] * sx + w[6] * sy + w[10] * sz + w[14]
        ..[p + 3] = iv[0] * snx + iv[1] * sny + iv[2] * snz
        ..[p + 4] = iv[4] * snx + iv[5] * sny + iv[6] * snz
        ..[p + 5] = iv[8] * snx + iv[9] * sny + iv[10] * snz;
      final r = i * 9;
      _turns
        ..[r] = m[0]
        ..[r + 1] = m[1]
        ..[r + 2] = m[2]
        ..[r + 3] = m[4]
        ..[r + 4] = m[5]
        ..[r + 5] = m[6]
        ..[r + 6] = m[8]
        ..[r + 7] = m[9]
        ..[r + 8] = m[10];
    }
  }

  /// Writes a triangle's [corner] — at world (x, y, z), its world normal
  /// (nx, ny, nz) — into the polygon in the box's space.
  void _corner(
    DecalBox box,
    int corner,
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
  ) {
    final wx = x - box.cx, wy = y - box.cy, wz = z - box.cz;
    final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (nl > 1e-12) {
      nx /= nl;
      ny /= nl;
      nz /= nl;
    }
    final p = corner * _k;
    _poly
      ..[p] = wx * box.right.$1 + wy * box.right.$2 + wz * box.right.$3
      ..[p + 1] = wx * box.up.$1 + wy * box.up.$2 + wz * box.up.$3
      ..[p + 2] = wx * box.out.$1 + wy * box.out.$2 + wz * box.out.$3
      ..[p + 3] = nx
      ..[p + 4] = ny
      ..[p + 5] = nz
      ..[p + 6] = corner == 0 ? 1 : 0
      ..[p + 7] = corner == 1 ? 1 : 0
      ..[p + 8] = corner == 2 ? 1 : 0;
  }

  /// Clips the triangle in the polygon to the box and writes its points
  /// through [emit] (each point's index and how much the angle leaves of
  /// it), then its fan; how many triangles it added.
  int _cutTriangle(
    DecalBox box,
    DecalLook look,
    DecalGeometry into,
    void Function(int point, double angleAlpha) emit,
  ) {
    // How squarely the triangle faces the decal: its normals' average.
    final fx = _poly[3] + _poly[_k + 3] + _poly[2 * _k + 3];
    final fy = _poly[4] + _poly[_k + 4] + _poly[2 * _k + 4];
    final fz = _poly[5] + _poly[_k + 5] + _poly[2 * _k + 5];
    final fl = math.sqrt(fx * fx + fy * fy + fz * fz);
    if (fl < 1e-9) return 0;
    final facing = (fx * box.out.$1 + fy * box.out.$2 + fz * box.out.$3) / fl;
    if (facing <= look.cosEnd) return 0;
    final angleAlpha = _smooth(look.cosEnd, look.cosStart, facing);
    // Clipped to the box's six sides.
    var count = 3;
    count = _clip(count, 0, -box.halfWidth, 1);
    count = _clip(count, 0, box.halfWidth, -1);
    count = _clip(count, 1, -box.halfHeight, 1);
    count = _clip(count, 1, box.halfHeight, -1);
    count = _clip(count, 2, -box.halfDepth, 1);
    count = _clip(count, 2, box.halfDepth, -1);
    if (count < 3) return 0;
    final first = into._vertexCount;
    for (var k = 0; k < count; k++) {
      emit(k, angleAlpha);
    }
    var added = 0;
    for (var k = 1; k + 1 < count; k++) {
      into._addTriangle(first, first + k, first + k + 1);
      added++;
    }
    return added;
  }

  /// Keeps the part of the polygon where its [axis] value, times [sign],
  /// is at least [limit] × [sign]; how many points are left.
  int _clip(int count, int axis, double limit, double sign) {
    if (count == 0) return 0;
    var out = 0;
    double side(int p) => (_poly[p + axis] - limit) * sign;
    for (var k = 0; k < count; k++) {
      final a = k * _k, b = ((k + 1) % count) * _k;
      final da = side(a), db = side(b);
      if (da >= 0) out = _copy(a, out);
      if ((da >= 0) != (db >= 0)) {
        final t = da / (da - db);
        _ensure(out + 1);
        final o = out * _k;
        for (var c = 0; c < _k; c++) {
          _next[o + c] = _poly[a + c] + (_poly[b + c] - _poly[a + c]) * t;
        }
        out++;
      }
    }
    final swap = _poly;
    _poly = _next;
    _next = swap;
    return out;
  }

  int _copy(int from, int out) {
    _ensure(out + 1);
    final o = out * _k;
    for (var c = 0; c < _k; c++) {
      _next[o + c] = _poly[from + c];
    }
    return out + 1;
  }

  void _ensure(int points) {
    if (points * _k <= _next.length) return;
    _next = Float64List(points * 2 * _k)..setAll(0, _next);
    _poly = Float64List(points * 2 * _k)..setAll(0, _poly);
  }

  /// How much of a point toward the ends of the box's depth still shows.
  double _depthAlpha(DecalBox box, DecalLook look, double c) =>
      look.depthFade >= 1 || box.halfDepth <= 0
      ? 1.0
      : 1 - _smooth(look.depthFade, 1, c.abs() / box.halfDepth);

  void _emit(
    DecalGeometry into,
    DecalBox box,
    DecalLook look,
    double angleAlpha,
    int p,
    Float64List? s,
  ) {
    final a = _poly[p], b = _poly[p + 1], c = _poly[p + 2] + look.lift;
    // Toward the ends of its depth, less and less of it.
    final depthAlpha = _depthAlpha(box, look, _poly[p + 2]);
    var nx = _poly[p + 3], ny = _poly[p + 4], nz = _poly[p + 5];
    final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (nl > 1e-12) {
      nx /= nl;
      ny /= nl;
      nz /= nl;
    } else {
      (nx, ny, nz) = box.out;
    }
    // Back into the world.
    var x = box.cx + box.right.$1 * a + box.up.$1 * b + box.out.$1 * c;
    var y = box.cy + box.right.$2 * a + box.up.$2 * b + box.out.$2 * c;
    var z = box.cz + box.right.$3 * a + box.up.$3 * b + box.out.$3 * c;
    // The tangent: the decal's right laid on the surface.
    var (tx, ty, tz) = _laid(box.right, nx, ny, nz);
    if (s != null) {
      final px = s[0] * x + s[4] * y + s[8] * z + s[12];
      final py = s[1] * x + s[5] * y + s[9] * z + s[13];
      final pz = s[2] * x + s[6] * y + s[10] * z + s[14];
      x = px;
      y = py;
      z = pz;
      (nx, ny, nz) = _turn(s, nx, ny, nz);
      (tx, ty, tz) = _turn(s, tx, ty, tz);
    }
    _write(
      into,
      look,
      a,
      b,
      box,
      x,
      y,
      z,
      nx,
      ny,
      nz,
      tx,
      ty,
      tz,
      look.opacity * angleAlpha * depthAlpha,
    );
  }

  /// A point of a skinned cut, put back in the bind pose: where it is and
  /// its normal from its triangle's corners (by how much of each it is),
  /// lifted along that normal; its tangent turned back through its skin;
  /// its joints the corners' strongest.
  void _emitSkinned(
    DecalGeometry into,
    DecalBox box,
    DecalLook look,
    double angleAlpha,
    int p,
    Float32List v,
    Float32List skin,
    int a0,
    int a1,
    int a2,
    Matrix4 world,
  ) {
    final w0 = _poly[p + 6], w1 = _poly[p + 7], w2 = _poly[p + 8];
    final o0 = a0 * kVertexFloats, o1 = a1 * kVertexFloats;
    final o2 = a2 * kVertexFloats;
    double blend(int at) => v[o0 + at] * w0 + v[o1 + at] * w1 + v[o2 + at] * w2;
    var nx = blend(_nrm), ny = blend(_nrm + 1), nz = blend(_nrm + 2);
    final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (nl > 1e-12) {
      nx /= nl;
      ny /= nl;
      nz /= nl;
    }
    final x = blend(_pos) + nx * look.lift;
    final y = blend(_pos + 1) + ny * look.lift;
    final z = blend(_pos + 2) + nz * look.lift;
    // The decal's right, from the world into the bind pose: back through
    // the world's turn, then through the skin's here.
    final iv = _inverse.storage; // world inverted by _pose
    final (rx, ry, rz) = box.right;
    final mx = iv[0] * rx + iv[4] * ry + iv[8] * rz;
    final my = iv[1] * rx + iv[5] * ry + iv[9] * rz;
    final mz = iv[2] * rx + iv[6] * ry + iv[10] * rz;
    final t = _turns;
    final r0 = a0 * 9, r1 = a1 * 9, r2 = a2 * 9;
    double turn(int e) => t[r0 + e] * w0 + t[r1 + e] * w1 + t[r2 + e] * w2;
    final (bx, by, bz) = _solve(
      turn(0),
      turn(1),
      turn(2),
      turn(3),
      turn(4),
      turn(5),
      turn(6),
      turn(7),
      turn(8),
      mx,
      my,
      mz,
    );
    final (tx, ty, tz) = _laid((bx, by, bz), nx, ny, nz);
    final i = into._vertexCount;
    _write(
      into,
      look,
      _poly[p],
      _poly[p + 1],
      box,
      x,
      y,
      z,
      nx,
      ny,
      nz,
      tx,
      ty,
      tz,
      look.opacity * angleAlpha * _depthAlpha(box, look, _poly[p + 2]),
    );
    // Its joints: the corners', weighted by how much of each it is; the
    // strongest four, summing to one.
    final js = <int, double>{};
    for (final (corner, share) in [(a0, w0), (a1, w1), (a2, w2)]) {
      if (share <= 0) continue;
      final so = corner * kSkinFloats;
      for (var k = 0; k < 4; k++) {
        final weight = skin[so + 4 + k] * share;
        if (weight <= 0) continue;
        final j = skin[so + k].round();
        js[j] = (js[j] ?? 0) + weight;
      }
    }
    final strongest = js.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    var total = 0.0;
    for (var k = 0; k < math.min(4, strongest.length); k++) {
      total += strongest[k].value;
    }
    final so = i * kSkinFloats;
    for (var k = 0; k < 4; k++) {
      final has = k < strongest.length && total > 0;
      into._skin[so + k] = has ? strongest[k].key.toDouble() : 0;
      into._skin[so + 4 + k] = has ? strongest[k].value / total : 0;
    }
    if (strongest.isEmpty) into._skin[so + 4] = 1;
  }

  void _write(
    DecalGeometry into,
    DecalLook look,
    double a,
    double b,
    DecalBox box,
    double x,
    double y,
    double z,
    double nx,
    double ny,
    double nz,
    double tx,
    double ty,
    double tz,
    double alpha,
  ) {
    final (u0, v0, u1, v1) = look.uv;
    final u = u0 + (a / (2 * box.halfWidth) + 0.5) * (u1 - u0);
    final vv = v0 + (0.5 - b / (2 * box.halfHeight)) * (v1 - v0);
    final i = into._addVertex();
    final o = i * kVertexFloats;
    into._vertices
      ..[o + _pos] = x
      ..[o + _pos + 1] = y
      ..[o + _pos + 2] = z
      ..[o + _nrm] = nx
      ..[o + _nrm + 1] = ny
      ..[o + _nrm + 2] = nz
      ..[o + _tan] = tx
      ..[o + _tan + 1] = ty
      ..[o + _tan + 2] = tz
      ..[o + _tan + 3] = 1
      ..[o + _uv] = u
      ..[o + _uv + 1] = vv
      ..[o + _col] = look.tint.$1
      ..[o + _col + 1] = look.tint.$2
      ..[o + _col + 2] = look.tint.$3
      ..[o + _col + 3] = alpha;
  }

  /// [d] laid on the plane square to (nx, ny, nz), unit length.
  static (double, double, double) _laid(
    (double, double, double) d,
    double nx,
    double ny,
    double nz,
  ) {
    var (tx, ty, tz) = d;
    final along = tx * nx + ty * ny + tz * nz;
    tx -= nx * along;
    ty -= ny * along;
    tz -= nz * along;
    final tl = math.sqrt(tx * tx + ty * ty + tz * tz);
    return tl > 1e-9 ? (tx / tl, ty / tl, tz / tl) : d;
  }

  /// x solving M x = (dx, dy, dz) for M by rows; d itself when M can't be
  /// turned back.
  static (double, double, double) _solve(
    double m00,
    double m01,
    double m02,
    double m10,
    double m11,
    double m12,
    double m20,
    double m21,
    double m22,
    double dx,
    double dy,
    double dz,
  ) {
    final c00 = m11 * m22 - m12 * m21;
    final c01 = m12 * m20 - m10 * m22;
    final c02 = m10 * m21 - m11 * m20;
    final det = m00 * c00 + m01 * c01 + m02 * c02;
    if (det.abs() < 1e-12) return (dx, dy, dz);
    final inv = 1 / det;
    return (
      (c00 * dx + (m02 * m21 - m01 * m22) * dy + (m01 * m12 - m02 * m11) * dz) *
          inv,
      (c01 * dx + (m00 * m22 - m02 * m20) * dy + (m02 * m10 - m00 * m12) * dz) *
          inv,
      (c02 * dx + (m01 * m20 - m00 * m21) * dy + (m00 * m11 - m01 * m10) * dz) *
          inv,
    );
  }

  /// A direction (x, y, z) through [s]'s turn, kept unit length.
  static (double, double, double) _turn(
    Float64List s,
    double x,
    double y,
    double z,
  ) {
    final rx = s[0] * x + s[4] * y + s[8] * z;
    final ry = s[1] * x + s[5] * y + s[9] * z;
    final rz = s[2] * x + s[6] * y + s[10] * z;
    final l = math.sqrt(rx * rx + ry * ry + rz * rz);
    return l < 1e-12 ? (x, y, z) : (rx / l, ry / l, rz / l);
  }

  static double _smooth(double edge0, double edge1, double v) {
    if (edge1 == edge0) return v >= edge1 ? 1 : 0;
    final t = ((v - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}
