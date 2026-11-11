/// A 2-D skeleton's bendable parts: mesh attachments compiled to flat
/// arrays, their points placed by the bones that hold them.
library;

import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';

/// A mesh attachment ready to draw: its points' places on the picture,
/// its triangles, and either its points in its slot's bone or each
/// point's bones and weights.
final class Mesh2DData {
  Mesh2DData._(
    this.pointCount,
    this.uvs,
    this.triangles,
    this.vertices,
    this.offsets,
    this.bones,
    this.local,
    this.weights,
  );

  /// Compiles [attachment]; [boneIndex] finds a bone by name (-1 for
  /// none). A bone it does not find lets go of its points; a point no bone
  /// holds stays where bone 0 would put it.
  factory Mesh2DData.of(
    Attachment2D attachment,
    int Function(String name) boneIndex,
  ) {
    final count = attachment.pointCount;
    final uvs = Float32List(count * 2);
    for (var i = 0; i < count * 2 && i < attachment.uvs.length; i++) {
      uvs[i] = attachment.uvs[i];
    }
    // Triangles naming a point it has not are left out.
    final tris = <int>[];
    final t = attachment.triangles;
    for (var k = 0; k + 2 < t.length; k += 3) {
      final a = t[k], b = t[k + 1], c = t[k + 2];
      if (a < 0 || b < 0 || c < 0 || a >= count || b >= count || c >= count) {
        continue;
      }
      tris.addAll([a, b, c]);
    }
    if (!attachment.isWeighted) {
      final v = Float64List(count * 2);
      for (var i = 0; i < count * 2 && i < attachment.vertices.length; i++) {
        v[i] = attachment.vertices[i];
      }
      return Mesh2DData._(
        count,
        uvs,
        Uint16List.fromList(tris),
        v,
        Int32List(0),
        Int32List(0),
        Float64List(0),
        Float64List(0),
      );
    }
    final offsets = Int32List(count + 1);
    final bones = <int>[];
    final local = <double>[];
    final weights = <double>[];
    for (var i = 0; i < count; i++) {
      offsets[i] = bones.length;
      final held = [
        for (final w in attachment.weights[i])
          if (boneIndex(w.bone) >= 0) w,
      ];
      final sum = held.fold(0.0, (s, w) => s + w.weight);
      if (held.isEmpty || sum <= 0) {
        final first = attachment.weights[i].isEmpty
            ? null
            : attachment.weights[i].first;
        bones.add(0);
        local.addAll([first?.x ?? 0, first?.y ?? 0]);
        weights.add(1);
        continue;
      }
      for (final w in held) {
        bones.add(boneIndex(w.bone));
        local.addAll([w.x, w.y]);
        weights.add(w.weight / sum);
      }
    }
    offsets[count] = bones.length;
    return Mesh2DData._(
      count,
      uvs,
      Uint16List.fromList(tris),
      null,
      offsets,
      Int32List.fromList(bones),
      Float64List.fromList(local),
      Float64List.fromList(weights),
    );
  }

  /// How many points.
  final int pointCount;

  /// Each point's place on the region's picture, 0–1 across its whole
  /// (untrimmed) size: u v pairs.
  final Float32List uvs;

  /// Three point indices a triangle.
  final Uint16List triangles;

  /// Each point in the slot's bone (x y pairs); null when bones hold them.
  final Float64List? vertices;

  /// Where each point's bones start in [bones], [local] (pairs) and
  /// [weights]; one more than [pointCount], the last the end.
  final Int32List offsets;

  /// The bones holding the points, by index.
  final Int32List bones;

  /// Each hold's point in its bone (pairs).
  final Float64List local;

  /// Each hold's weight; a point's add up to 1.
  final Float64List weights;

  /// Whether bones hold the points.
  bool get isWeighted => vertices == null;

  /// Every point in the skeleton's space (pairs, into [out]) for the bone
  /// transforms [world] (six floats a bone: see `worldOf2D`), its slot on
  /// bone [slotBone].
  void skin(Float64List world, int slotBone, Float64List out) {
    final v = vertices;
    if (v != null) {
      final o = slotBone * 6;
      final a = world[o], b = world[o + 1], c = world[o + 2];
      final d = world[o + 3], x = world[o + 4], y = world[o + 5];
      for (var i = 0; i < pointCount; i++) {
        final lx = v[i * 2], ly = v[i * 2 + 1];
        out[i * 2] = a * lx + b * ly + x;
        out[i * 2 + 1] = c * lx + d * ly + y;
      }
      return;
    }
    for (var i = 0; i < pointCount; i++) {
      var px = 0.0, py = 0.0;
      for (var k = offsets[i]; k < offsets[i + 1]; k++) {
        final o = bones[k] * 6;
        final lx = local[k * 2], ly = local[k * 2 + 1];
        final w = weights[k];
        px += (world[o] * lx + world[o + 1] * ly + world[o + 4]) * w;
        py += (world[o + 2] * lx + world[o + 3] * ly + world[o + 5]) * w;
      }
      out[i * 2] = px;
      out[i * 2 + 1] = py;
    }
  }
}
