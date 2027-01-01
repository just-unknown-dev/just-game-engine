/// A 2-D skeleton file compiled for playing: bones, slots and clips as
/// flat arrays, looked up by index.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import 'mesh_2d.dart';

/// The channels a bone's pose holds, in [Pose2D.bones]' order.
abstract final class Bone2DChannel {
  /// Where it sits under its parent.
  static const int x = 0, y = 1;

  /// Its turn under its parent, degrees (clockwise on screen).
  static const int rotation = 2;

  /// Its stretch.
  static const int scaleX = 3, scaleY = 4;

  /// Its skew, degrees.
  static const int shearX = 5, shearY = 6;

  /// Floats per bone.
  static const int count = 7;
}

/// A [Skeleton2DFile] ready to play: its bones by index, parents first;
/// its slots, in draw order; its clips compiled for sampling.
final class Skeleton2DData {
  Skeleton2DData._(this.file, this.parents, this.setup, this.slotBones);

  /// Compiles [file]. Bones whose parent comes after them hang from the
  /// root; slots on no bone are dropped from drawing (left at bone 0).
  factory Skeleton2DData.of(Skeleton2DFile file) {
    final index = <String, int>{};
    for (var i = 0; i < file.bones.length; i++) {
      index.putIfAbsent(file.bones[i].name, () => i);
    }
    final parents = Int32List(file.bones.length);
    final setup = Float64List(file.bones.length * Bone2DChannel.count);
    for (var i = 0; i < file.bones.length; i++) {
      final b = file.bones[i];
      final p = index[b.parent] ?? -1;
      parents[i] = p < i ? p : -1;
      final o = i * Bone2DChannel.count;
      setup
        ..[o + Bone2DChannel.x] = b.x
        ..[o + Bone2DChannel.y] = b.y
        ..[o + Bone2DChannel.rotation] = b.rotation
        ..[o + Bone2DChannel.scaleX] = b.scaleX
        ..[o + Bone2DChannel.scaleY] = b.scaleY
        ..[o + Bone2DChannel.shearX] = b.shearX
        ..[o + Bone2DChannel.shearY] = b.shearY;
    }
    final data = Skeleton2DData._(
      file,
      parents,
      setup,
      Int32List.fromList([for (final s in file.slots) index[s.bone] ?? 0]),
    );
    data._boneIndex.addAll(index);
    for (var i = 0; i < file.slots.length; i++) {
      data._slotIndex.putIfAbsent(file.slots[i].name, () => i);
    }
    for (final clip in file.clips.values) {
      data.clips[clip.name] = Clip2DData._of(clip, data);
    }
    return data;
  }

  /// What it was compiled from.
  final Skeleton2DFile file;

  /// Each bone's parent, by index; -1 for a root.
  final Int32List parents;

  /// Each bone's setup pose, [Bone2DChannel.count] floats a bone.
  final Float64List setup;

  /// Each slot's bone, by index.
  final Int32List slotBones;

  /// Its clips, by name.
  final Map<String, Clip2DData> clips = {};

  final Map<String, int> _boneIndex = {};
  final Map<String, int> _slotIndex = {};

  /// How many bones.
  int get boneCount => parents.length;

  /// How many slots.
  int get slotCount => slotBones.length;

  /// The bone called [name]'s index, or -1.
  int boneIndex(String name) => _boneIndex[name] ?? -1;

  /// The slot called [name]'s index, or -1.
  int slotIndex(String name) => _slotIndex[name] ?? -1;

  /// The attachment [slot] shows called [name] in the skins [skin] names —
  /// one, or several separated by commas, a later one's part over an
  /// earlier's (a body, then a hat) — else the default skin's; null for
  /// none.
  Attachment2D? attachment(int slot, String name, {String skin = ''}) {
    if (name.isEmpty || slot < 0 || slot >= file.slots.length) return null;
    final slotName = file.slots[slot].name;
    if (skin.isNotEmpty) {
      final worn = skinsWorn(skin);
      for (var i = worn.length - 1; i >= 0; i--) {
        final a = worn[i].attachments[slotName]?[name];
        if (a != null) return a;
      }
    }
    return file.skins.isEmpty
        ? null
        : file.skins.first.attachments[slotName]?[name];
  }

  final Map<Attachment2D, Mesh2DData> _meshes = Map.identity();
  final Map<String, Clip2DData?> _mirrored = {};

  /// The clip [key] names: a clip's name, or the name ending `~mirror`
  /// for it mirrored (its bones' keys on their twins:
  /// `Skeleton2DFile.mirroredClip`); null for none.
  Clip2DData? clipNamed(String key) {
    final clip = clips[key];
    if (clip != null || !key.endsWith(ClipRef.mirrorSuffix)) return clip;
    return _mirrored.putIfAbsent(key, () {
      final base = file
          .clips[key.substring(0, key.length - ClipRef.mirrorSuffix.length)];
      return base == null
          ? null
          : Clip2DData._of(file.mirroredClip(base).copyWith(name: key), this);
    });
  }

  final Map<String, List<Skin2D>> _worn = {};

  /// The skins [skin] names (separated by commas), in order; names of no
  /// skin left out.
  List<Skin2D> skinsWorn(String skin) {
    final known = _worn[skin];
    if (known != null) return known;
    // A skin swapped every frame through new strings stays bounded.
    if (_worn.length > 64) _worn.clear();
    return _worn[skin] = [
      for (final name in skin.split(','))
        for (final s in file.skins)
          if (s.name == name.trim()) s,
    ];
  }

  /// [attachment] (a mesh of this skeleton's) compiled, once.
  Mesh2DData meshOf(Attachment2D attachment) =>
      _meshes[attachment] ??= Mesh2DData.of(attachment, boneIndex);

  /// Bone [bone] and every bone below it, by index.
  List<int> subtreeOf(int bone) {
    final out = <int>[bone];
    for (var i = bone + 1; i < boneCount; i++) {
      var p = parents[i];
      while (p >= 0 && p != bone) {
        p = parents[p];
      }
      if (p == bone) out.add(i);
    }
    return out;
  }
}

/// One clip compiled: each keyed bone channel's times, values and curves
/// side by side; slots' attachment and colour changes; IK mixes; events.
final class Clip2DData {
  Clip2DData._(
    this.clip,
    this.tracks,
    this.attachments,
    this.colors,
    this.ik,
    this.drawOrder,
  );

  factory Clip2DData._of(Clip2D clip, Skeleton2DData data) {
    final tracks = <Track2D>[];
    for (final MapEntry(key: bone, value: channels) in clip.bones.entries) {
      final b = data.boneIndex(bone);
      if (b < 0) continue;
      for (final MapEntry(key: name, value: keys) in channels.entries) {
        final c = boneChannels2D.indexOf(name);
        if (c < 0 || keys.isEmpty) continue;
        tracks.add(Track2D._(b, _channelOf[c], keys));
      }
    }
    final attachments = <(int, List<(double, String)>)>[];
    for (final MapEntry(key: slot, value: changes)
        in clip.attachments.entries) {
      final s = data.slotIndex(slot);
      if (s >= 0 && changes.isNotEmpty) attachments.add((s, changes));
    }
    final colors = <(int, List<(double, int)>)>[];
    for (final MapEntry(key: slot, value: changes) in clip.colors.entries) {
      final s = data.slotIndex(slot);
      if (s >= 0 && changes.isNotEmpty) colors.add((s, changes));
    }
    final ik = <(int, Track2D)>[];
    for (final MapEntry(key: name, value: keys) in clip.ik.entries) {
      final i = data.file.ik.indexWhere((c) => c.name == name);
      if (i >= 0 && keys.isNotEmpty) ik.add((i, Track2D._(i, 0, keys)));
    }
    // Each draw order: the slots it names, then the rest in the skeleton's
    // order.
    final drawOrder = <(double, Int32List)>[
      for (final (time, names) in clip.drawOrder)
        () {
          final order = <int>[];
          for (final name in names) {
            final s = data.slotIndex(name);
            if (s >= 0 && !order.contains(s)) order.add(s);
          }
          for (var s = 0; s < data.slotCount; s++) {
            if (!order.contains(s)) order.add(s);
          }
          return (time, Int32List.fromList(order));
        }(),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return Clip2DData._(clip, tracks, attachments, colors, ik, drawOrder);
  }

  // rotate, x, y, scaleX, scaleY, shearX, shearY → the pose's channels.
  static const List<int> _channelOf = [
    Bone2DChannel.rotation,
    Bone2DChannel.x,
    Bone2DChannel.y,
    Bone2DChannel.scaleX,
    Bone2DChannel.scaleY,
    Bone2DChannel.shearX,
    Bone2DChannel.shearY,
  ];

  /// What it was compiled from.
  final Clip2D clip;

  /// Its bone channels' keys.
  final List<Track2D> tracks;

  /// Slot index → its attachment's changes.
  final List<(int, List<(double, String)>)> attachments;

  /// Slot index → its colour's changes.
  final List<(int, List<(double, int)>)> colors;

  /// IK constraint index → its mix's keys.
  final List<(int, Track2D)> ik;

  /// The slots' draw order (slot indices, first drawn first) from each
  /// time on, in time order.
  final List<(double, Int32List)> drawOrder;

  /// Its name.
  String get name => clip.name;

  /// How long, seconds.
  double get duration => clip.duration;
}

/// One channel's keys: times, values and how each eases to the next.
final class Track2D {
  Track2D._(this.target, this.channel, List<Key2D> keys)
    : times = Float64List.fromList([for (final k in keys) k.time]),
      values = Float64List.fromList([for (final k in keys) k.value]),
      curves = [for (final k in keys) k];

  /// The bone (or IK constraint) it moves.
  final int target;

  /// The pose channel ([Bone2DChannel]) it moves.
  final int channel;

  /// Each key's time and value.
  final Float64List times, values;

  /// Each key, for its curve.
  final List<Key2D> curves;

  int _last = 0;

  /// Its value at [time] (clamped to its keys).
  double valueAt(double time) {
    final n = times.length;
    if (n == 1 || time <= times[0]) return values[0];
    if (time >= times[n - 1]) return values[n - 1];
    var k = _last;
    if (!(k < n - 1 && times[k] <= time && time < times[k + 1])) {
      var lo = 0, hi = n - 2;
      while (lo < hi) {
        final mid = (lo + hi + 1) >> 1;
        if (times[mid] <= time) {
          lo = mid;
        } else {
          hi = mid - 1;
        }
      }
      k = _last = lo;
    }
    final key = curves[k];
    final a = values[k], b = values[k + 1];
    final span = times[k + 1] - times[k];
    final u = span > 0 ? (time - times[k]) / span : 0.0;
    return switch (key.curve) {
      Key2DCurve.stepped => a,
      Key2DCurve.linear => a + (b - a) * u,
      Key2DCurve.bezier =>
        a + (b - a) * _bezier(u, key.c1x, key.c1y, key.c2x, key.c2y),
    };
  }

  /// The eased share at [x] (0–1 in time) of a cubic Bézier from (0, 0)
  /// to (1, 1) through ([x1], [y1]) and ([x2], [y2]).
  static double _bezier(double x, double x1, double y1, double x2, double y2) {
    // Find t with Bx(t) = x: Newton's method, falling back to halving.
    double bx(double t) =>
        3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t;
    double dbx(double t) =>
        3 * (1 - t) * (1 - t) * x1 +
        6 * (1 - t) * t * (x2 - x1) +
        3 * t * t * (1 - x2);
    var t = x;
    for (var i = 0; i < 8; i++) {
      final d = dbx(t);
      if (d.abs() < 1e-6) break;
      t = (t - (bx(t) - x) / d).clamp(0.0, 1.0);
    }
    if ((bx(t) - x).abs() > 1e-4) {
      var lo = 0.0, hi = 1.0;
      for (var i = 0; i < 30; i++) {
        t = (lo + hi) / 2;
        if (bx(t) < x) {
          lo = t;
        } else {
          hi = t;
        }
      }
    }
    return 3 * (1 - t) * (1 - t) * t * y1 +
        3 * (1 - t) * t * t * y2 +
        t * t * t;
  }
}

/// A 2-D skeleton's pose: each bone's local channels, each slot's
/// attachment and tint, each IK constraint's mix.
final class Pose2D {
  /// A pose of [data]'s skeleton, in its setup pose.
  Pose2D(this.data)
    : bones = Float64List.fromList(data.setup),
      attachments = [for (final s in data.file.slots) s.attachment],
      colors = [for (final s in data.file.slots) s.color],
      ikMix = Float64List.fromList([for (final c in data.file.ik) c.mix]),
      drawOrder = Int32List.fromList([
        for (var i = 0; i < data.slotCount; i++) i,
      ]);

  /// The skeleton it poses.
  final Skeleton2DData data;

  /// [Bone2DChannel.count] floats a bone, under its parent.
  final Float64List bones;

  /// Each slot's attachment's name; empty for none.
  final List<String> attachments;

  /// Each slot's tint, ARGB (a plain list: 64-bit typed lists are not on
  /// the web).
  final List<int> colors;

  /// Each IK constraint's mix.
  final Float64List ikMix;

  /// The slots in the order they are drawn, by index: first drawn first.
  final Int32List drawOrder;

  /// Back to the setup pose.
  void setSetup() {
    bones.setAll(0, data.setup);
    for (var i = 0; i < attachments.length; i++) {
      attachments[i] = data.file.slots[i].attachment;
      colors[i] = data.file.slots[i].color;
    }
    for (var i = 0; i < ikMix.length; i++) {
      ikMix[i] = data.file.ik[i].mix;
    }
    for (var i = 0; i < drawOrder.length; i++) {
      drawOrder[i] = i;
    }
  }

  /// Copies [other].
  void setFrom(Pose2D other) {
    bones.setAll(0, other.bones);
    attachments.setAll(0, other.attachments);
    colors.setAll(0, other.colors);
    ikMix.setAll(0, other.ikMix);
    drawOrder.setAll(0, other.drawOrder);
  }

  /// Writes [clip] at [time] over this pose, which should start at the
  /// setup pose: rotations, places and shears add to the setup's, scales
  /// multiply it; slots take the attachment and tint they have then.
  void sample(Clip2DData clip, double time) {
    final setup = data.setup;
    for (final track in clip.tracks) {
      final o = track.target * Bone2DChannel.count + track.channel;
      final v = track.valueAt(time);
      bones[o] = switch (track.channel) {
        Bone2DChannel.scaleX || Bone2DChannel.scaleY => setup[o] * v,
        _ => setup[o] + v,
      };
    }
    for (final (slot, changes) in clip.attachments) {
      String? name;
      for (final (t, a) in changes) {
        if (t <= time + 1e-9) name = a;
      }
      if (name != null) attachments[slot] = name;
    }
    for (final (slot, changes) in clip.colors) {
      colors[slot] = _colorAt(changes, time);
    }
    for (final (c, track) in clip.ik) {
      ikMix[c] = track.valueAt(time);
    }
    Int32List? order;
    for (final (t, o) in clip.drawOrder) {
      if (t > time + 1e-9) break;
      order = o;
    }
    if (order != null) drawOrder.setAll(0, order);
  }

  static int _colorAt(List<(double, int)> changes, double time) {
    if (time <= changes.first.$1) return changes.first.$2;
    for (var i = 0; i < changes.length - 1; i++) {
      final (t0, a) = changes[i];
      final (t1, b) = changes[i + 1];
      if (time < t1) {
        final u = t1 > t0 ? (time - t0) / (t1 - t0) : 0.0;
        // Channel by channel, in arithmetic (the web's bit operators are
        // 32-bit and signed).
        var out = 0;
        for (final place in const [0x1000000, 0x10000, 0x100, 1]) {
          final x = (a ~/ place) % 256, y = (b ~/ place) % 256;
          out += (x + (y - x) * u).round().clamp(0, 255) * place;
        }
        return out;
      }
    }
    return changes.last.$2;
  }

  /// This pose made [t] of the way to [other], bone by bone through [mask]
  /// (every bone when null): rotations the short way round, the rest in
  /// straight lines; slots and IK take [other]'s from half way.
  void blendTo(Pose2D other, double t, [Float32List? mask]) {
    if (t <= 0) return;
    const n = Bone2DChannel.count;
    for (var b = 0; b < data.boneCount; b++) {
      final w = t * (mask == null ? 1.0 : (b < mask.length ? mask[b] : 0));
      if (w <= 0) continue;
      for (var c = 0; c < n; c++) {
        final o = b * n + c;
        final from = bones[o], to = other.bones[o];
        bones[o] = c == Bone2DChannel.rotation
            ? from + _shortest(to - from) * w
            : from + (to - from) * w;
      }
    }
    if (t >= 0.5 && mask == null) {
      attachments.setAll(0, other.attachments);
      colors.setAll(0, other.colors);
      drawOrder.setAll(0, other.drawOrder);
    }
    for (var i = 0; i < ikMix.length; i++) {
      ikMix[i] += (other.ikMix[i] - ikMix[i]) * t;
    }
  }

  /// [clip]'s difference from [reference], [weight] of it, added bone by
  /// bone through [mask]: rotations, places and shears add, scales
  /// multiply.
  void addFrom(
    Pose2D clip,
    Pose2D reference,
    double weight, [
    Float32List? mask,
  ]) {
    if (weight <= 0) return;
    const n = Bone2DChannel.count;
    for (var b = 0; b < data.boneCount; b++) {
      final w = weight * (mask == null ? 1.0 : (b < mask.length ? mask[b] : 0));
      if (w <= 0) continue;
      for (var c = 0; c < n; c++) {
        final o = b * n + c;
        if (c == Bone2DChannel.scaleX || c == Bone2DChannel.scaleY) {
          final r = reference.bones[o];
          final ratio = r.abs() > 1e-9 ? clip.bones[o] / r : 1.0;
          bones[o] *= 1 + (ratio - 1) * w;
        } else if (c == Bone2DChannel.rotation) {
          bones[o] += _shortest(clip.bones[o] - reference.bones[o]) * w;
        } else {
          bones[o] += (clip.bones[o] - reference.bones[o]) * w;
        }
      }
    }
  }

  /// [degrees] brought into −180…180.
  static double _shortest(double degrees) {
    var d = degrees % 360;
    if (d > 180) d -= 360;
    if (d < -180) d += 360;
    return d;
  }
}

/// Every bone's world transform for a pose: six floats a bone — `a b c d`
/// (the 2×2 part: x axis (a, c), y axis (b, d)) then `x y` — in the
/// skeleton's own space (pixels, +Y down), parents first.
void worldOf2D(Pose2D pose, Float64List out) {
  final data = pose.data;
  const n = Bone2DChannel.count;
  final p = pose.bones;
  for (var b = 0; b < data.boneCount; b++) {
    final o = b * n;
    final r = p[o + Bone2DChannel.rotation] * math.pi / 180;
    final sx = p[o + Bone2DChannel.scaleX], sy = p[o + Bone2DChannel.scaleY];
    final hx = p[o + Bone2DChannel.shearX] * math.pi / 180;
    final hy = p[o + Bone2DChannel.shearY] * math.pi / 180;
    // The bone's x axis turned by rotation + shearX, its y axis by
    // rotation + 90° + shearY: clockwise on screen, +Y down.
    final la = math.cos(r + hx) * sx, lc = math.sin(r + hx) * sx;
    final lb = math.cos(r + math.pi / 2 + hy) * sy;
    final ld = math.sin(r + math.pi / 2 + hy) * sy;
    final x = p[o + Bone2DChannel.x], y = p[o + Bone2DChannel.y];
    final w = b * 6;
    final parent = data.parents[b];
    if (parent < 0) {
      out
        ..[w] = la
        ..[w + 1] = lb
        ..[w + 2] = lc
        ..[w + 3] = ld
        ..[w + 4] = x
        ..[w + 5] = y;
      continue;
    }
    final q = parent * 6;
    final pa = out[q], pb = out[q + 1], pc = out[q + 2], pd = out[q + 3];
    out
      ..[w] = pa * la + pb * lc
      ..[w + 1] = pa * lb + pb * ld
      ..[w + 2] = pc * la + pd * lc
      ..[w + 3] = pc * lb + pd * ld
      ..[w + 4] = pa * x + pb * y + out[q + 4]
      ..[w + 5] = pc * x + pd * y + out[q + 5];
  }
}
