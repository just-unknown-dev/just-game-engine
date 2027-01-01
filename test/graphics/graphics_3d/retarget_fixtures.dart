// A humanoid unlike the mannequin, for retargeting onto: Unity's bone
// names (the third-person hero's), 1.2 times as tall, standing in a
// T-pose, each bone's rest turned as Blender exports them (its +Y along
// the bone) — and a clip made for the mannequin in code.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_graphics_engine/just_graphics_engine.dart'
    show
        AnimationChannelData,
        AnimationData,
        AnimationInterpolation,
        AnimationPath,
        AnimationSamplerData;
import 'package:just_graphics_engine/testing.dart';

/// The hero-like figure's bones: name, parent, place (metres, glTF axes).
const _bones = <(String, String?, List<double>)>[
  ('Hips', null, [0, 1.14, 0]),
  ('Spine', 'Hips', [0, 1.32, 0]),
  ('Chest', 'Spine', [0, 1.62, 0]),
  ('Head', 'Chest', [0, 1.9, 0]),
  ('UpperArm.L', 'Chest', [0.24, 1.74, 0]),
  ('LowerArm.L', 'UpperArm.L', [0.56, 1.74, 0]),
  ('Hand.L', 'LowerArm.L', [0.86, 1.74, 0]),
  ('UpperArm.R', 'Chest', [-0.24, 1.74, 0]),
  ('LowerArm.R', 'UpperArm.R', [-0.56, 1.74, 0]),
  ('Hand.R', 'LowerArm.R', [-0.86, 1.74, 0]),
  ('UpperLeg.L', 'Hips', [0.12, 1.1, 0]),
  ('LowerLeg.L', 'UpperLeg.L', [0.12, 0.6, 0]),
  ('Foot.L', 'LowerLeg.L', [0.12, 0.1, 0]),
  ('UpperLeg.R', 'Hips', [-0.12, 1.1, 0]),
  ('LowerLeg.R', 'UpperLeg.R', [-0.12, 0.6, 0]),
  ('Foot.R', 'LowerLeg.R', [-0.12, 0.1, 0]),
];

/// The turn taking +Y onto the direction [d] (x, y, z, w).
List<double> _fromY(List<double> d) {
  final l = math.sqrt(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
  final x = d[0] / l, y = d[1] / l, z = d[2] / l;
  // axis = Y × d, angle = acos(Y · d).
  final dot = y;
  if (dot > 1 - 1e-9) return [0, 0, 0, 1];
  if (dot < -1 + 1e-9) return [1, 0, 0, 0];
  final ax = z, ay = 0.0, az = -x;
  final w = 1 + dot;
  final n = math.sqrt(ax * ax + ay * ay + az * az + w * w);
  return [ax / n, ay / n, az / n, w / n];
}

List<double> _mul(List<double> a, List<double> b) => [
  a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
  a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
  a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
  a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
];

List<double> _conj(List<double> q) => [-q[0], -q[1], -q[2], q[3]];

List<double> _turn(List<double> q, List<double> v) {
  final p = _mul(_mul(q, [v[0], v[1], v[2], 0]), _conj(q));
  return [p[0], p[1], p[2]];
}

/// The hero-like figure: no mesh, its bones Blender-turned, under an
/// `Armature` node.
Uint8List heroLikeGlb() {
  final w = GlbWriter();
  final index = {for (var i = 0; i < _bones.length; i++) _bones[i].$1: i};
  // Each bone's turn in the model: +Y toward its first child (or as its
  // parent points, at a tip).
  final global = <List<double>>[];
  for (var i = 0; i < _bones.length; i++) {
    final at = _bones[i].$3;
    final child = _bones.indexWhere((b) => b.$2 == _bones[i].$1);
    if (child >= 0) {
      final to = _bones[child].$3;
      global.add(_fromY([to[0] - at[0], to[1] - at[1], to[2] - at[2]]));
    } else {
      global.add(global[index[_bones[i].$2]!]);
    }
  }
  final nodes = List<int>.filled(_bones.length, -1);
  void make(int i) {
    final kids = [
      for (var c = 0; c < _bones.length; c++)
        if (_bones[c].$2 == _bones[i].$1) c,
    ];
    for (final c in kids) {
      make(c);
    }
    final parent = _bones[i].$2;
    final p = parent == null ? -1 : index[parent]!;
    final from = p < 0 ? const [0.0, 0.0, 0.0] : _bones[p].$3;
    final pg = p < 0 ? const [0.0, 0.0, 0.0, 1.0] : global[p];
    final at = _bones[i].$3;
    final t = _turn(_conj(pg), [
      at[0] - from[0],
      at[1] - from[1],
      at[2] - from[2],
    ]);
    nodes[i] = w.addNode({
      'name': _bones[i].$1,
      'translation': t,
      'rotation': _mul(_conj(pg), global[i]),
      if (kids.isNotEmpty) 'children': [for (final c in kids) nodes[c]],
    });
  }

  make(0);
  final armature = w.addNode({
    'name': 'Armature',
    'children': [nodes[0]],
  });
  w.setScene([armature]);
  return w.toGlb();
}

/// A clip for the mannequin (its node indices from [nodeOf]): the left
/// upper arm, hanging down at rest, raised to point forward (+Z), and the
/// hips 0.1 m up, over one second.
AnimationData raiseArm(int Function(String name) nodeOf, List<double> hips) {
  final times = Float32List.fromList([0, 1]);
  // -90° about +X takes (0, -1, 0) to (0, 0, 1).
  final h = -math.pi / 4;
  return AnimationData(
    name: 'raise',
    channels: [
      AnimationChannelData(
        sampler: 0,
        node: nodeOf('upper_arm.L'),
        path: AnimationPath.rotation,
      ),
      AnimationChannelData(
        sampler: 1,
        node: nodeOf('hips'),
        path: AnimationPath.translation,
      ),
    ],
    samplers: [
      AnimationSamplerData(
        input: times,
        output: Float32List.fromList([
          0,
          0,
          0,
          1,
          math.sin(h),
          0,
          0,
          math.cos(h),
        ]),
        interpolation: AnimationInterpolation.linear,
        width: 4,
      ),
      AnimationSamplerData(
        input: times,
        output: Float32List.fromList([
          hips[0],
          hips[1],
          hips[2],
          hips[0],
          hips[1] + 0.1,
          hips[2],
        ]),
        interpolation: AnimationInterpolation.linear,
        width: 3,
      ),
    ],
    duration: 1,
  );
}
