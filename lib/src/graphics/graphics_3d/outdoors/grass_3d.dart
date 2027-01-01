import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart' show Color;
import 'package:just_dart/just_dart.dart'
    show Aabb3, Matrix4, Matrix4Transforms, Vector3;
import 'package:just_graphics_engine/assets.dart';
import 'package:just_graphics_engine/renderer.dart';
import 'package:meta/meta.dart' show internal;

import '../../../ecs/ecs.dart';
import '../materials/linear_color.dart';
import 'outdoor_components.dart';

/// Grows the grass of [Grass3DComponent]s round the camera: squares of
/// tufts, made as it comes near and let go as it leaves.
@internal
final class Grass3D {
  /// On what [uploader] uploads to.
  Grass3D(this.uploader);

  /// Makes the tufts' meshes.
  final ModelUploader uploader;

  /// How much of the grass asked for grows, 0..1: less on a phone.
  double quality = 1;

  /// A square's side, metres.
  static const double cell = 8;

  /// How many squares are grown a frame at most: the nearest first.
  static const int perFrame = 6;

  /// The most tufts in one square.
  static const int most = 2048;

  /// What is drawn now.
  final List<InstanceBatch> batches = [];

  final Map<Grass3DComponent, _Field> _fields = Map.identity();
  final Map<Object, (GpuPrimitive, GpuMaterial)> _tufts = {};
  final Matrix4 _world = Matrix4.identity(), _inverse = Matrix4.identity();
  final Matrix4 _one = Matrix4.identity();
  final Vector3 _at = Vector3.zero();
  int _tick = 0;

  /// Tufts standing now, in all squares.
  int get tufts => batches.fold(0, (sum, b) => sum + b.count);

  /// Grows and lets go for a camera at [eye]; whether [batches] changed.
  bool update(World world, Vector3 eye) {
    final tick = ++_tick;
    var changed = false;
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      Grass3DComponent,
    ])) {
      final grasses = archetype.getColumn(Grass3DComponent)!;
      final transforms = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < archetype.length; row++) {
        final c = grasses[row] as Grass3DComponent;
        if (!c.visible || !archetype.entityAt(row).isActiveInHierarchy) {
          continue;
        }
        (transforms[row] as TransformComponent).localToWorldInto(_world);
        final field = _fields[c] ??= _Field();
        field.tick = tick;
        if (_grow(c, field, eye)) changed = true;
      }
    }
    if (_fields.isNotEmpty) {
      final before = _fields.length;
      _fields.removeWhere((_, field) => field.tick != tick);
      if (_fields.length != before) changed = true;
    }
    if (changed) {
      batches.clear();
      for (final field in _fields.values) {
        for (final batch in field.cells.values) {
          if (batch != null) batches.add(batch);
        }
      }
    }
    return changed;
  }

  /// The world's origin moved: all of it is grown again at once.
  void shifted() {
    for (final field in _fields.values) {
      field.key = null;
    }
  }

  bool _grow(Grass3DComponent c, _Field field, Vector3 eye) {
    var changed = false;
    final key = Object.hash(
      c.width,
      c.depth,
      c.density,
      c.height,
      c.unevenness,
      c.reach,
      c.color,
      c.tipColor,
      c.sway,
      c.seed,
      c.revision,
      quality,
      Object.hashAll(_world.storage),
    );
    var atOnce = false;
    if (key != field.key) {
      changed = field.cells.isNotEmpty;
      atOnce = true;
      field
        ..key = key
        ..cells.clear();
      final (mesh, material) = _tuft(c);
      field
        ..mesh = mesh
        ..material = material;
    }
    // The camera over the field, in the field's own space.
    _inverse
      ..setFrom(_world)
      ..invert();
    _inverse.transformPointInto(eye, _at);
    final reach = c.reach.clamp(4.0, 200.0);
    final halfW = c.width / 2, halfD = c.depth / 2;
    final x0 = (math.max(_at.x - reach, -halfW) / cell).floor();
    final x1 = ((math.min(_at.x + reach, halfW)) / cell).ceil();
    final z0 = (math.max(_at.z - reach, -halfD) / cell).floor();
    final z1 = ((math.min(_at.z + reach, halfD)) / cell).ceil();
    double off(int x, int z) {
      final dx = (x + 0.5) * cell - _at.x, dz = (z + 0.5) * cell - _at.z;
      return math.sqrt(dx * dx + dz * dz);
    }

    // Kept a little further than grown, so that a step back and forth
    // grows nothing.
    final before = field.cells.length;
    field.cells.removeWhere((at, _) => off(at.$1, at.$2) > reach + cell * 1.5);
    if (field.cells.length != before) changed = true;
    final wanted = field.wanted..clear();
    for (var z = z0; z < z1; z++) {
      for (var x = x0; x < x1; x++) {
        if (field.cells.containsKey((x, z))) continue;
        final d = off(x, z);
        if (d < reach + cell * 0.7) wanted.add((d, x, z));
      }
    }
    if (wanted.isEmpty) return changed;
    wanted.sort((a, b) => a.$1.compareTo(b.$1));
    final now = atOnce ? wanted.length : math.min(perFrame, wanted.length);
    for (var i = 0; i < now; i++) {
      final (_, x, z) = wanted[i];
      field.cells[(x, z)] = _cell(c, field, x, z, reach);
    }
    return true;
  }

  InstanceBatch? _cell(
    Grass3DComponent c,
    _Field field,
    int x,
    int z,
    double reach,
  ) {
    final count = (c.density * quality * cell * cell).round().clamp(0, most);
    if (count == 0) return null;
    final random = math.Random(Object.hash(c.seed, x, z) & 0x3fffffff);
    final batch = InstanceBatch(field.mesh!, field.material!)
      ..castShadows = false
      ..maxDistance = reach
      ..thinFrom = reach * 0.3;
    final data = batch.reserve(count);
    final ground = c.ground, bounds = batch.bounds..setEmpty();
    final halfW = c.width / 2, halfD = c.depth / 2;
    final uneven = c.unevenness.clamp(0.0, 1.0);
    final m = _world.storage;
    var n = 0;
    for (var i = 0; i < count; i++) {
      final px = (x + random.nextDouble()) * cell;
      final pz = (z + random.nextDouble()) * cell;
      final turn = random.nextDouble() * 2 * math.pi;
      final tall = c.height * (1 - uneven * random.nextDouble());
      if (px.abs() > halfW || pz.abs() > halfD) continue;
      final wx = m[0] * px + m[8] * pz + m[12];
      final wz = m[2] * px + m[10] * pz + m[14];
      var wy = m[1] * px + m[9] * pz + m[13];
      if (ground != null) {
        final y = ground(wx, wz);
        if (y == null || !y.isFinite) continue;
        wy = y;
      }
      final cos = math.cos(turn) * tall, sin = math.sin(turn) * tall;
      _one.storage
        ..[0] = cos
        ..[1] = 0
        ..[2] = -sin
        ..[4] = 0
        ..[5] = tall
        ..[6] = 0
        ..[8] = sin
        ..[9] = 0
        ..[10] = cos
        ..[12] = wx
        ..[13] = wy
        ..[14] = wz;
      InstanceBatch.writeInstance(data, n * kBatchInstanceFloats, _one);
      bounds
        ..addXYZ(wx - tall, wy - tall * 1.1, wz - tall)
        ..addXYZ(wx + tall, wy, wz + tall);
      n++;
    }
    if (n == 0) return null;
    // Its lean is written with the instances.
    return batch
      ..setWritten(n)
      ..sway = c.sway;
  }

  /// A tuft a metre high of seven bent blades, dark at the foot.
  (GpuPrimitive, GpuMaterial) _tuft(Grass3DComponent c) =>
      _tufts[(c.color, c.tipColor)] ??= () {
        final data = tuftOf(c.color, c.tipColor);
        return (
          uploader.uploadPrimitive(data),
          uploader.material(
            const Material3DData(
              name: 'grass',
              metallic: 0,
              roughness: 0.75,
              doubleSided: true,
            ),
          ),
        );
      }();

  /// The mesh of a tuft from [foot] to [tip].
  static PrimitiveData tuftOf(Color foot, Color tip) {
    const blades = 7, rows = 3;
    final random = math.Random(5);
    final vertices = <double>[];
    final indices = <int>[];
    final (fr, fg, fb) = LinearColor.of(foot);
    final (tr, tg, tb) = LinearColor.of(tip);
    final bounds = Aabb3();
    for (var b = 0; b < blades; b++) {
      final turn = b / blades * 2 * math.pi + random.nextDouble() * 0.8;
      final out = 0.1 + random.nextDouble() * 0.6;
      final x = math.cos(turn) * out, z = math.sin(turn) * out;
      final lean = turn + (random.nextDouble() - 0.5) * 1.4;
      final bend = 0.15 + random.nextDouble() * 0.45;
      final high = 0.6 + random.nextDouble() * 0.4;
      final wide = 0.045 + random.nextDouble() * 0.03;
      final shade = 0.85 + random.nextDouble() * 0.3;
      final lx = math.cos(lean), lz = math.sin(lean);
      final first = vertices.length ~/ kVertexFloats;
      void vertex(double side, double t) {
        final w = wide * (1 - t * t) * side;
        final px = x + lx * bend * t * t - lz * w;
        final pz = z + lz * bend * t * t + lx * w;
        final py = -high * t * (1 - 0.12 * bend * t);
        // Lit as the ground it stands on, a little its own way.
        final nx = lx * 0.25 - lz * side * 0.3,
            nz = lz * 0.25 + lx * side * 0.3;
        final n = 1 / math.sqrt(nx * nx + nz * nz + 1);
        final k = shade * (0.7 + 0.3 * t);
        vertices.addAll([
          px, py, pz, //
          nx * n, -n, nz * n,
          0, 0, 0, 0,
          side * 0.5 + 0.5, t,
          (fr + (tr - fr) * t) * k,
          (fg + (tg - fg) * t) * k,
          (fb + (tb - fb) * t) * k,
          1,
        ]);
        bounds.addXYZ(px, py, pz);
      }

      for (var row = 0; row < rows; row++) {
        final t = row / rows;
        vertex(-1, t);
        vertex(1, t);
      }
      vertex(0, 1);
      for (var row = 0; row < rows - 1; row++) {
        final a = first + row * 2;
        indices.addAll([a, a + 1, a + 3, a, a + 3, a + 2]);
      }
      final last = first + (rows - 1) * 2;
      indices.addAll([last, last + 1, last + 2]);
    }
    return PrimitiveData(
      vertices: Float32List.fromList(vertices),
      indices: Uint32List.fromList(indices),
      material: null,
      bounds: bounds,
      hasTangents: false,
    );
  }
}

final class _Field {
  Object? key;
  int tick = 0;
  GpuPrimitive? mesh;
  GpuMaterial? material;
  final Map<(int, int), InstanceBatch?> cells = {};
  final List<(double, int, int)> wanted = [];
}
