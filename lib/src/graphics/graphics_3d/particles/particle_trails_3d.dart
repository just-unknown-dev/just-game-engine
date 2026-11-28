part of 'particles_3d.dart';

// Floats per trail point: where (the particles' space), then when it was
// taken (its effect's time).
const int _pointFloats = 4;

// Floats of a trail's look, kept from its particle while it lives: its
// width, then its colour (linear, intensity folded in).
const int _lookFloats = 5;

/// One emitter's trails ([ParticleTrailSpec]): a ring of points each, in
/// flat arrays made once — nothing is allocated as particles come and go.
///
/// A particle takes a free ring when it is born and lets go of it when it
/// dies; a ring let go of keeps fading (its points age out) before it is
/// free again, so there are more rings than particles. A particle born
/// when none is free has no trail.
final class _Trails {
  _Trails(this.spec, int particles)
    : cap = spec.points,
      rings = particles + math.min(particles, 256),
      _ringOf = Int32List(particles)..fillRange(0, particles, -1) {
    _points = Float32List(rings * cap * _pointFloats);
    _start = Int32List(rings);
    _length = Int32List(rings);
    _owner = Int32List(rings)..fillRange(0, rings, _free);
    _look = Float32List(rings * _lookFloats);
    _freeRings = Int32List(rings);
    clear();
  }

  final ParticleTrailSpec spec;

  /// Points a ring holds.
  final int cap;

  /// Rings held: more than particles, for trails fading after theirs died.
  final int rings;

  static const int _free = -2, _orphan = -1;

  late final Float32List _points;

  /// The world moved back by [by]: every point with it.
  void shiftOrigin(Vector3 by) {
    for (var o = 0; o + 2 < _points.length; o += _pointFloats) {
      _points[o] -= by.x;
      _points[o + 1] -= by.y;
      _points[o + 2] -= by.z;
    }
  }
  late final Int32List _start, _length, _owner;
  late final Float32List _look;
  late final Int32List _freeRings;
  final Int32List _ringOf;
  int _freeCount = 0;
  int _inUse = 0;

  /// Rings holding a trail: alive with their particle, or fading.
  int get inUse => _inUse;

  /// Every ring free, every particle without one.
  void clear() {
    _ringOf.fillRange(0, _ringOf.length, -1);
    _owner.fillRange(0, rings, _free);
    _length.fillRange(0, rings, 0);
    for (var r = 0; r < rings; r++) {
      _freeRings[r] = rings - 1 - r;
    }
    _freeCount = rings;
    _inUse = 0;
  }

  /// Particle [i] is born: a ring for it, with no points yet.
  void attach(int i) {
    if (_freeCount == 0) {
      _ringOf[i] = -1;
      return;
    }
    final r = _freeRings[--_freeCount];
    _ringOf[i] = r;
    _owner[r] = i;
    _start[r] = 0;
    _length[r] = 0;
    _inUse++;
  }

  /// Particle [i] dies and [last] (the store's last) takes its place: its
  /// ring keeps its last place and fades; [last]'s ring follows it to [i].
  void release(int i, int last, Float32List p, double now) {
    final r = _ringOf[i];
    if (r >= 0) {
      final o = i * _stride;
      _pushIfMoved(r, p[o + _px], p[o + _py], p[o + _pz], now, 1e-4);
      _owner[r] = _orphan;
    }
    if (i != last) {
      final moved = _ringOf[last];
      _ringOf[i] = moved;
      if (moved >= 0) _owner[moved] = i;
    }
    _ringOf[last] = -1;
  }

  void _push(int r, double x, double y, double z, double time) {
    final int slot;
    if (_length[r] < cap) {
      slot = (_start[r] + _length[r]) % cap;
      _length[r]++;
    } else {
      // Full: the oldest gives way.
      slot = _start[r];
      _start[r] = (slot + 1) % cap;
    }
    final o = (r * cap + slot) * _pointFloats;
    _points
      ..[o] = x
      ..[o + 1] = y
      ..[o + 2] = z
      ..[o + 3] = time;
  }

  void _pushIfMoved(
    int r,
    double x,
    double y,
    double z,
    double time,
    double least,
  ) {
    final n = _length[r];
    if (n > 0) {
      final o = (r * cap + (_start[r] + n - 1) % cap) * _pointFloats;
      final dx = x - _points[o],
          dy = y - _points[o + 1],
          dz = z - _points[o + 2];
      if (dx * dx + dy * dy + dz * dz < least * least) return;
    }
    _push(r, x, y, z, time);
  }

  /// After a step: each living particle's trail takes a point where it is
  /// once it has moved far enough, and keeps its particle's look; points
  /// older than the trail's lifetime go, and a ring let go of with none
  /// left is free again.
  void update(_EmitterRun run, ParticleEffectInstance3D fx) {
    final p = run.p;
    final data = run.data;
    final now = fx._time;
    final least = math.max(spec.minDistance, 1e-4);
    final sizes = data.sizeOverLife;
    final colors = data.colorOverLife;
    final plain = data.plainColor;
    final last = particleTableSize - 1;
    for (var i = 0; i < run.count; i++) {
      final r = _ringOf[i];
      if (r < 0) continue;
      final o = i * _stride;
      _pushIfMoved(r, p[o + _px], p[o + _py], p[o + _pz], now, least);
      final t = (p[o + _age] / p[o + _life]).clamp(0.0, 1.0);
      final ti = (t * last).round();
      final l = r * _lookFloats;
      var red = p[o + _r], green = p[o + _g], blue = p[o + _b];
      var alpha = p[o + _a];
      if (!plain) {
        red *= colors[ti * 4];
        green *= colors[ti * 4 + 1];
        blue *= colors[ti * 4 + 2];
        alpha *= colors[ti * 4 + 3];
      }
      _look
        ..[l] = p[o + _size] * sizes[ti]
        ..[l + 1] = red
        ..[l + 2] = green
        ..[l + 3] = blue
        ..[l + 4] = alpha;
    }
    final lifetime = spec.lifetime;
    for (var r = 0; r < rings; r++) {
      if (_owner[r] == _free) continue;
      // Points too old go, the oldest first.
      while (_length[r] > 0 &&
          now - _points[(r * cap + _start[r]) * _pointFloats + 3] > lifetime) {
        _start[r] = (_start[r] + 1) % cap;
        _length[r]--;
      }
      if (_owner[r] == _orphan && _length[r] == 0) {
        _owner[r] = _free;
        _freeRings[_freeCount++] = r;
        _inUse--;
      }
    }
  }

  /// Grows the bounds (x0, y0, z0, x1, y1, z1 in [into]) by every point
  /// held, padded by the widest trail.
  void measure(Float64List into) {
    var widest = 0.0;
    for (var r = 0; r < rings; r++) {
      final n = _length[r];
      if (_owner[r] == _free || n == 0) continue;
      final w = _look[r * _lookFloats];
      if (w > widest) widest = w;
      for (var k = 0; k < n; k++) {
        final o = (r * cap + (_start[r] + k) % cap) * _pointFloats;
        final x = _points[o], y = _points[o + 1], z = _points[o + 2];
        if (x < into[0]) into[0] = x;
        if (y < into[1]) into[1] = y;
        if (z < into[2]) into[2] = z;
        if (x > into[3]) into[3] = x;
        if (y > into[4]) into[4] = y;
        if (z > into[5]) into[5] = z;
      }
    }
    var most = 0.0;
    for (final (_, v) in spec.width.keys) {
      if (v > most) most = v;
    }
    into[6] = math.max(into[6], widest * most * 0.5);
  }

  /// Writes the trails into [draw] as strips facing a camera at (cx, cy,
  /// cz), [alpha] of the way into a step of [step] seconds; how many
  /// segments it wrote.
  int write(
    ParticleRibbonDraw3D draw,
    _EmitterRun run,
    ParticleEffectInstance3D fx,
    _Pose pose,
    Float32List scratch,
    double alpha,
    double step,
    double cx,
    double cy,
    double cz,
  ) {
    if (_inUse == 0) return 0;
    final data = run.data;
    final p = run.p;
    final local = data.spec.space == ParticleSpace.local;
    final s = local ? pose.s : 1.0;
    final additive = data.spec.render.blend == ParticleBlend.additive;
    final widths = data.trailWidth!;
    final colors = data.trailColor!;
    final cell = data.trailCell;
    final builtIn = spec.texture.isEmpty;
    final lut = particleTableSize - 1;
    final lifetime = math.max(spec.lifetime, 1e-4);
    // The time the frame shows: a little behind the last step.
    final now = fx._time - (1 - alpha) * step * fx.speed;
    var segments = 0;
    for (var r = 0; r < rings; r++) {
      final held = _length[r];
      final owner = _owner[r];
      if (owner == _free) continue;
      final head = owner >= 0 && owner < run.count ? 1 : 0;
      if (held + head < 2) continue;
      // The points, newest first, each 12 floats of scratch: where (world),
      // how far along (0–1), half its width, its colour. A point taken
      // where the particle is drawn now is the particle's own.
      var k = 0;
      var stored = held;
      if (head == 1) {
        final o = owner * _stride;
        final hx = p[o + _qx] + (p[o + _px] - p[o + _qx]) * alpha,
            hy = p[o + _qy] + (p[o + _py] - p[o + _qy]) * alpha,
            hz = p[o + _qz] + (p[o + _pz] - p[o + _qz]) * alpha;
        _place(scratch, 0, hx, hy, hz, local, pose);
        scratch[3] = 0;
        k = 1;
        final newest = (r * cap + (_start[r] + held - 1) % cap) * _pointFloats;
        final dx = _points[newest] - hx,
            dy = _points[newest + 1] - hy,
            dz = _points[newest + 2] - hz;
        if (dx * dx + dy * dy + dz * dz < 1e-8) stored--;
      }
      final n = stored + head;
      if (n < 2) continue;
      for (var j = stored - 1; j >= 0; j--, k++) {
        final o = (r * cap + (_start[r] + j) % cap) * _pointFloats;
        _place(
          scratch,
          k * 12,
          _points[o],
          _points[o + 1],
          _points[o + 2],
          local,
          pose,
        );
        scratch[k * 12 + 3] = ((now - _points[o + 3]) / lifetime).clamp(
          0.0,
          1.0,
        );
      }
      final l = r * _lookFloats;
      final width = _look[l] * s;
      for (var j = 0; j < n; j++) {
        final b = j * 12;
        final ti = (scratch[b + 3] * lut).round();
        scratch[b + 4] = 0.5 * width * widths[ti];
        final a = _look[l + 4] * colors[ti * 4 + 3];
        // Premultiplied; light added keeps no alpha.
        scratch[b + 5] = _look[l + 1] * colors[ti * 4] * a;
        scratch[b + 6] = _look[l + 2] * colors[ti * 4 + 1] * a;
        scratch[b + 7] = _look[l + 3] * colors[ti * 4 + 2] * a;
        scratch[b + 8] = additive ? 0 : a;
      }
      // Across each point: square to the trail and to the camera — where
      // that is no way at all (the trail along the view), the way across
      // its neighbour's.
      var sx = 0.0, sy = 0.0, sz = 0.0;
      var unknown = 0;
      for (var j = 0; j < n; j++) {
        final b = j * 12;
        final f = (j > 0 ? j - 1 : j) * 12, t = (j < n - 1 ? j + 1 : j) * 12;
        final tx = scratch[f] - scratch[t],
            ty = scratch[f + 1] - scratch[t + 1],
            tz = scratch[f + 2] - scratch[t + 2];
        final ex = cx - scratch[b],
            ey = cy - scratch[b + 1],
            ez = cz - scratch[b + 2];
        var ax = ty * ez - tz * ey,
            ay = tz * ex - tx * ez,
            az = tx * ey - ty * ex;
        final al = math.sqrt(ax * ax + ay * ay + az * az);
        if (al > 1e-9) {
          sx = ax / al;
          sy = ay / al;
          sz = az / al;
          for (var u = 0; u < unknown; u++) {
            scratch[u * 12 + 9] = sx;
            scratch[u * 12 + 10] = sy;
            scratch[u * 12 + 11] = sz;
          }
          unknown = -1;
        } else if (unknown >= 0) {
          unknown++;
        }
        scratch[b + 9] = sx;
        scratch[b + 10] = sy;
        scratch[b + 11] = sz;
      }
      // Seen end on all along: any way across will do.
      for (var u = 0; u < unknown; u++) {
        scratch[u * 12 + 9] = 1;
        scratch[u * 12 + 10] = 0;
        scratch[u * 12 + 11] = 0;
      }
      final start = draw.vertexCount;
      draw.reserve(start + (n - 1) * 6);
      final out = draw.data;
      var w = start * kRibbonVertexFloats;
      for (var j = 0; j + 1 < n; j++) {
        final a = j * 12, b = a + 12;
        w = _vertex(out, w, scratch, a, -1, cell, builtIn);
        w = _vertex(out, w, scratch, a, 1, cell, builtIn);
        w = _vertex(out, w, scratch, b, -1, cell, builtIn);
        w = _vertex(out, w, scratch, a, 1, cell, builtIn);
        w = _vertex(out, w, scratch, b, 1, cell, builtIn);
        w = _vertex(out, w, scratch, b, -1, cell, builtIn);
      }
      draw.vertexCount = start + (n - 1) * 6;
      segments += n - 1;
    }
    return segments;
  }

  /// One vertex at [w] of [out]: point [b] of [scratch] moved [side] of
  /// its half width across; where the next vertex goes.
  static int _vertex(
    Float32List out,
    int w,
    Float32List scratch,
    int b,
    double side,
    Float32List cell,
    bool builtIn,
  ) {
    final hw = scratch[b + 4] * side;
    out
      ..[w] = scratch[b] + scratch[b + 9] * hw
      ..[w + 1] = scratch[b + 1] + scratch[b + 10] * hw
      ..[w + 2] = scratch[b + 2] + scratch[b + 11] * hw
      ..[w + 3] = side < 0 ? cell[0] : cell[2]
      ..[w + 4] = builtIn ? cell[1] : scratch[b + 3]
      ..[w + 5] = scratch[b + 5]
      ..[w + 6] = scratch[b + 6]
      ..[w + 7] = scratch[b + 7]
      ..[w + 8] = scratch[b + 8];
    return w + kRibbonVertexFloats;
  }

  /// (x, y, z) in the particles' space, placed in the world at [b] of
  /// [into].
  static void _place(
    Float32List into,
    int b,
    double x,
    double y,
    double z,
    bool local,
    _Pose pose,
  ) {
    if (local) {
      final s = pose.s;
      final w = pose.rotate(x * s, y * s, z * s);
      x = pose.x + w.$1;
      y = pose.y + w.$2;
      z = pose.z + w.$3;
    }
    into
      ..[b] = x
      ..[b + 1] = y
      ..[b + 2] = z;
  }
}
