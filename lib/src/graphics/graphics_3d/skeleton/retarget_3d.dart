/// Retargeting: a clip made for one skeleton baked onto another, bone by
/// bone through their rigs.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

import '../../../skeleton/ik_math.dart';
import 'rig_binding.dart';

/// Bakes clips made for one skeleton onto another.
///
/// [humanoid] works through the two models' humanoid maps, as Unreal's IK
/// Retargeter and three-vrm do:
///
/// - The two models' axes are lined up first (their rigs' forward and up).
/// - With [Retarget3DOptions.autoAlign], the target's limbs are turned, in
///   a pose of its own, to lie as the source's do at rest: a T-posed clip
///   on an A-posed model keeps its arms where the clip puts them.
/// - Each mapped bone then turns, in the model's space, as the source's
///   turns from its rest: `target = A · (source · sourceRest⁻¹) · A⁻¹ ·
///   targetRest`, worked back into each bone's own space under its parent.
/// - The hips move as the source's do, scaled by how much higher the
///   target's stand; no other bone moves (only turns), so a long-legged
///   character keeps its own proportions.
///
/// [chains] works through named runs of bones ([RigChain]) instead, for
/// rigs that are not both humanoid — a tail, a tentacle, a dog's legs —
/// as Unreal's IK Rig chains do: a chain of the same name in each rig, the
/// target's bones each turning as the source's at the same share of the
/// chain's length. A humanoid pair takes the chains its humanoid bones
/// leave (a tail on both).
///
/// A chain marked [RigChain.ik] then has its end moved, by IK, to where
/// the source's is — measured from the retarget root's rest and scaled as
/// the body is — so a planted foot stays planted on a body of other
/// proportions.
///
/// The result is plain animation data on the target's nodes — linear
/// keys at [Retarget3DOptions.rate] — so it fades, blends, layers and
/// carries root motion as any clip of the target's own.
abstract final class Retarget3D {
  /// [clip], made for [source] (whose rig is [sourceRig]), baked onto
  /// [target] (rig [targetRig]) and called [name] (the clip's own when
  /// null); null when the two rigs share no hips.
  static AnimationData? humanoid({
    required ModelData source,
    required RigFile sourceRig,
    required ModelData target,
    required RigFile targetRig,
    required AnimationData clip,
    String? name,
    Retarget3DOptions options = const Retarget3DOptions(),
  }) {
    final st = SkeletonTopology.of(source), tt = SkeletonTopology.of(target);
    final sb = RigBinding.of(source, sourceRig);
    final tb = RigBinding.of(target, targetRig);
    final sHips = sb.nodeOf(HumanoidBone.hips);
    final tHips = tb.nodeOf(HumanoidBone.hips);
    if (sHips < 0 || tHips < 0) return null;

    // Target node → source node, for every humanoid bone both map; then
    // the chains both name, for what those leave.
    final map = _Mapping(tt.nodeCount);
    for (final b in HumanoidBone.values) {
      final s = sb.nodeOf(b), t = tb.nodeOf(b);
      if (s >= 0 && t >= 0) map.direct(t, s);
    }
    final aims = <_Aim>[
      for (final (bone, tip) in _limbs)
        if (sb.nodeOf(bone) >= 0 &&
            sb.nodeOf(tip) >= 0 &&
            tb.nodeOf(bone) >= 0 &&
            tb.nodeOf(tip) >= 0)
          (sb.nodeOf(bone), sb.nodeOf(tip), tb.nodeOf(bone), tb.nodeOf(tip)),
    ];
    final chains = _chainPairs(st, sourceRig, tt, targetRig, options);
    for (final c in chains) {
      final humanoidStart = map.has(c.target.first);
      _mapChain(map, c, st.restModelSpace, tt.restModelSpace);
      if (!humanoidStart) aims.add(c.aim);
    }

    // The bone the body moves by: the rigs' root when both name one, else
    // the hips.
    var sRoot = _named(st, sourceRig.root), tRoot = _named(tt, targetRig.root);
    if (sRoot < 0 || tRoot < 0) {
      sRoot = sHips;
      tRoot = tHips;
    }
    // How much higher the target's hips stand than the source's.
    final sRest = st.restModelSpace, tRest = tt.restModelSpace;
    final scale =
        options.hipScale ??
        _hipHeight(tb, tRest, targetRig.up) /
            math.max(1e-6, _hipHeight(sb, sRest, sourceRig.up));
    return _Bake(
      source: source,
      sourceRig: sourceRig,
      target: target,
      targetRig: targetRig,
      map: map,
      aims: aims,
      chains: chains,
      sourceRoot: sRoot,
      targetRoot: tRoot,
      scale: scale,
      options: options,
    ).run(clip, name ?? clip.name);
  }

  /// [clip], made for [source] (rig [sourceRig]), baked onto [target]
  /// (rig [targetRig]) through the chains the two rigs both name (or
  /// [Retarget3DOptions.chainMap] pairs), called [name] (the clip's own
  /// when null); null when they share none.
  ///
  /// The retarget root — each rig's [RigFile.root], else its skeleton's
  /// top joint — turns as the source's does and moves as it does, scaled
  /// by how much higher it stands above the skeleton's lowest joint (or,
  /// where it is the lowest, by how much longer the chains are). Bones on
  /// no chain keep their rest.
  static AnimationData? chains({
    required ModelData source,
    required RigFile sourceRig,
    required ModelData target,
    required RigFile targetRig,
    required AnimationData clip,
    String? name,
    Retarget3DOptions options = const Retarget3DOptions(),
  }) {
    final st = SkeletonTopology.of(source), tt = SkeletonTopology.of(target);
    final chains = _chainPairs(st, sourceRig, tt, targetRig, options);
    if (chains.isEmpty) return null;
    final sRest = st.restModelSpace, tRest = tt.restModelSpace;
    final map = _Mapping(tt.nodeCount);
    for (final c in chains) {
      _mapChain(map, c, sRest, tRest);
    }
    var sRoot = _named(st, sourceRig.root), tRoot = _named(tt, targetRig.root);
    if (sRoot < 0) sRoot = st.rootJoint;
    if (tRoot < 0) tRoot = tt.rootJoint;
    if (sRoot >= 0 && tRoot >= 0 && !map.has(tRoot)) map.direct(tRoot, sRoot);

    var scale = options.hipScale;
    if (scale == null) {
      final hs = _heightAboveGround(st, sRest, sRoot, sourceRig.up);
      final ht = _heightAboveGround(tt, tRest, tRoot, targetRig.up);
      if (hs > 1e-6 && ht > 1e-6) {
        scale = ht / hs;
      } else {
        // The root is the lowest joint (a snake, a chain): the chains'
        // lengths are the body's size.
        var sum = 0.0, count = 0;
        for (final c in chains) {
          final sl = _lengthOf(sRest, c.source);
          if (sl < 1e-9) continue;
          sum += _lengthOf(tRest, c.target) / sl;
          count++;
        }
        scale = count == 0 ? 1.0 : sum / count;
      }
    }
    return _Bake(
      source: source,
      sourceRig: sourceRig,
      target: target,
      targetRig: targetRig,
      map: map,
      aims: [for (final c in chains) c.aim],
      chains: chains,
      sourceRoot: sRoot,
      targetRoot: tRoot,
      scale: scale,
      options: options,
    ).run(clip, name ?? clip.name);
  }

  /// Whether [clip] of [source] plays on [target] as it is, its channels
  /// moved to the target's nodes of the same names: every node it moves
  /// is in [target] by name, at the same rest turn. The nodes it moves,
  /// by index in [target], when it does; else null.
  static Int32List? sameBones(
    ModelData source,
    ModelData target,
    AnimationData clip,
  ) {
    final st = SkeletonTopology.of(source), tt = SkeletonTopology.of(target);
    final map = Int32List(st.nodeCount)..fillRange(0, st.nodeCount, -1);
    for (final c in clip.channels) {
      if (c.node < 0 || c.node >= st.nodeCount || map[c.node] >= 0) continue;
      final name = st.nameOf(c.node);
      final t = name == null ? -1 : tt.indexOf(name);
      if (t < 0) return null;
      final a = source.nodes[c.node].rotation, b = target.nodes[t].rotation;
      if ((a == null) != (b == null)) return null;
      if (a != null && b != null) {
        final dot = (a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w).abs();
        if (dot < 0.9995) return null;
      }
      map[c.node] = t;
    }
    return map;
  }

  /// [clip] with its channels moved to the target's nodes [map] gives
  /// (from [sameBones]), sharing its keys.
  static AnimationData remap(
    AnimationData clip,
    Int32List map, {
    String? name,
  }) => AnimationData(
    name: name ?? clip.name,
    channels: [
      for (final c in clip.channels)
        if (c.node >= 0 && c.node < map.length && map[c.node] >= 0)
          AnimationChannelData(
            sampler: c.sampler,
            node: map[c.node],
            path: c.path,
          ),
    ],
    samplers: clip.samplers,
    duration: clip.duration,
  );
}

/// How [Retarget3D] bakes.
final class Retarget3DOptions {
  /// Options.
  const Retarget3DOptions({
    this.rate = 30,
    this.autoAlign = true,
    this.hipScale,
    this.chainMap = const {},
  });

  /// Keys per second.
  final double rate;

  /// Whether the target's limbs (and chains) are turned to lie as the
  /// source's do at rest first (an A-pose model taking a T-posed clip).
  final bool autoAlign;

  /// How far the root moves for each metre the source's does; null for
  /// the ratio of the two bodies' sizes (their hip heights).
  final double? hipScale;

  /// Which source chain each target chain takes its turns from, by name,
  /// where they are not called the same.
  final Map<String, String> chainMap;
}

/// The humanoid bones whose direction auto-alignment matches, with the
/// bone that shows where each points.
const List<(HumanoidBone, HumanoidBone)> _limbs = [
  (HumanoidBone.leftUpperArm, HumanoidBone.leftLowerArm),
  (HumanoidBone.leftLowerArm, HumanoidBone.leftHand),
  (HumanoidBone.rightUpperArm, HumanoidBone.rightLowerArm),
  (HumanoidBone.rightLowerArm, HumanoidBone.rightHand),
  (HumanoidBone.leftUpperLeg, HumanoidBone.leftLowerLeg),
  (HumanoidBone.leftLowerLeg, HumanoidBone.leftFoot),
  (HumanoidBone.rightUpperLeg, HumanoidBone.rightLowerLeg),
  (HumanoidBone.rightLowerLeg, HumanoidBone.rightFoot),
  (HumanoidBone.leftFoot, HumanoidBone.leftToes),
  (HumanoidBone.rightFoot, HumanoidBone.rightToes),
];

/// A direction auto-alignment matches: the source's from node `$1` to
/// `$2` at rest, the target's from `$3` to `$4`.
typedef _Aim = (int, int, int, int);

/// Which source bones each target node turns as: one ([direct]), or a
/// share of the way from one to the next ([between], along a chain);
/// -1 where none.
final class _Mapping {
  _Mapping(int count)
    : from = Int32List(count)..fillRange(0, count, -1),
      to = Int32List(count)..fillRange(0, count, -1),
      share = Float64List(count);

  final Int32List from, to;
  final Float64List share;

  bool has(int node) => from[node] >= 0;

  void direct(int node, int source) {
    from[node] = source;
    to[node] = source;
    share[node] = 0;
  }

  void between(int node, int a, int b, double t) {
    from[node] = a;
    to[node] = b;
    share[node] = t;
  }
}

/// A chain both rigs name: its nodes in each, start to end.
final class _ChainPair {
  _ChainPair(this.source, this.target, {required this.ik});

  final List<int> source, target;

  /// Whether its end is moved by IK to where the source's is.
  final bool ik;

  _Aim get aim => (source.first, source.last, target.first, target.last);
}

/// The node called [name] in [t]; -1 for none (or an empty name).
int _named(SkeletonTopology t, String name) =>
    name.isEmpty ? -1 : t.indexOf(name);

/// The chains of [targetRig] whose partner (by name, or [Retarget3DOptions
/// .chainMap]) is in [sourceRig], each found in both skeletons.
List<_ChainPair> _chainPairs(
  SkeletonTopology st,
  RigFile sourceRig,
  SkeletonTopology tt,
  RigFile targetRig,
  Retarget3DOptions options,
) {
  List<int> path(SkeletonTopology t, RigChain c) {
    final a = _named(t, c.start), b = _named(t, c.end);
    if (a < 0 || b < 0) return const [];
    return t.pathBetween(a, b);
  }

  return [
    for (final tc in targetRig.chains)
      if (sourceRig.chainNamed(options.chainMap[tc.name] ?? tc.name)
          case final sc?)
        if ((path(st, sc), path(tt, tc)) case (
          final s,
          final t,
        ) when s.isNotEmpty && t.isNotEmpty)
          _ChainPair(s, t, ik: tc.ik),
  ];
}

/// How far along [path] each of its joints is at rest ([rest]: model-space
/// matrices), from 0 at its start to 1 at its end; evenly spaced when its
/// joints all sit in one place.
List<double> _shares(Float32List rest, List<int> path) {
  final at = List<double>.filled(path.length, 0);
  var total = 0.0;
  for (var i = 1; i < path.length; i++) {
    total += _distance(rest, path[i - 1], path[i]);
    at[i] = total;
  }
  if (total < 1e-9) {
    return [
      for (var i = 0; i < path.length; i++)
        path.length == 1 ? 0 : i / (path.length - 1),
    ];
  }
  return [for (final d in at) d / total];
}

double _distance(Float32List m, int a, int b) {
  final dx = m[b * 16 + 12] - m[a * 16 + 12];
  final dy = m[b * 16 + 13] - m[a * 16 + 13];
  final dz = m[b * 16 + 14] - m[a * 16 + 14];
  return math.sqrt(dx * dx + dy * dy + dz * dz);
}

double _lengthOf(Float32List rest, List<int> path) {
  var total = 0.0;
  for (var i = 1; i < path.length; i++) {
    total += _distance(rest, path[i - 1], path[i]);
  }
  return total;
}

/// Maps each node of [c]'s target chain not yet mapped to the source
/// bones at the same share of the chain's length.
void _mapChain(
  _Mapping map,
  _ChainPair c,
  Float32List sourceRest,
  Float32List targetRest,
) {
  final su = _shares(sourceRest, c.source);
  final tu = _shares(targetRest, c.target);
  for (var j = 0; j < c.target.length; j++) {
    final node = c.target[j];
    if (map.has(node)) continue;
    if (c.source.length == 1) {
      map.direct(node, c.source.first);
      continue;
    }
    final u = tu[j];
    var i = 0;
    while (i < su.length - 2 && su[i + 1] <= u) {
      i++;
    }
    final span = su[i + 1] - su[i];
    final t = span < 1e-9 ? 0.0 : ((u - su[i]) / span).clamp(0.0, 1.0);
    if (t <= 1e-9) {
      map.direct(node, c.source[i]);
    } else if (t >= 1 - 1e-9) {
      map.direct(node, c.source[i + 1]);
    } else {
      map.between(node, c.source[i], c.source[i + 1], t);
    }
  }
}

/// How high [node] stands above the lowest joint of [t] at rest, along
/// [up].
double _heightAboveGround(
  SkeletonTopology t,
  Float32List rest,
  int node,
  RigAxis up,
) {
  if (node < 0) return 0;
  final (ux, uy, uz) = up.vector;
  double along(int n) =>
      rest[n * 16 + 12] * ux + rest[n * 16 + 13] * uy + rest[n * 16 + 14] * uz;
  var ground = along(node);
  for (var n = 0; n < t.nodeCount; n++) {
    if (t.isJoint[n] == 1) ground = math.min(ground, along(n));
  }
  return along(node) - ground;
}

/// One clip baked through a [_Mapping]: what [Retarget3D.humanoid] and
/// [Retarget3D.chains] share.
final class _Bake {
  _Bake({
    required this.source,
    required this.sourceRig,
    required this.target,
    required this.targetRig,
    required this.map,
    required this.aims,
    required this.chains,
    required this.sourceRoot,
    required this.targetRoot,
    required this.scale,
    required this.options,
  });

  final ModelData source, target;
  final RigFile sourceRig, targetRig;
  final _Mapping map;
  final List<_Aim> aims;
  final List<_ChainPair> chains;
  final int sourceRoot, targetRoot;
  final double scale;
  final Retarget3DOptions options;

  AnimationData run(AnimationData clip, String name) {
    final st = SkeletonTopology.of(source), tt = SkeletonTopology.of(target);
    final align = _alignment(sourceRig, targetRig);
    final alignInverse = _conjugate(align);
    final sRest = st.restModelSpace, tRest = tt.restModelSpace;

    // The target's retarget pose, in model space: its rest, limbs turned
    // to lie as the source's do.
    final tPoseRot = Float64List(tt.nodeCount * 4);
    final tPosePos = Float64List(tt.nodeCount * 3);
    for (var n = 0; n < tt.nodeCount; n++) {
      _rotationOf(tRest, n, tPoseRot, n * 4);
      tPosePos[n * 3] = tRest[n * 16 + 12];
      tPosePos[n * 3 + 1] = tRest[n * 16 + 13];
      tPosePos[n * 3 + 2] = tRest[n * 16 + 14];
    }
    if (options.autoAlign) {
      _align(aims, sRest, align, tt, tPoseRot, tPosePos);
    }
    // Each source node's rest, inverted: what its turn is measured from.
    final sRestInverse = Float64List(st.nodeCount * 4);
    for (var n = 0; n < st.nodeCount; n++) {
      _rotationOf(sRest, n, sRestInverse, n * 4);
      _conjugateInto(sRestInverse, n * 4);
    }
    // Each target node's rest rotation under its parent.
    final tRestLocal = Float64List(tt.nodeCount * 4);
    for (var n = 0; n < tt.nodeCount; n++) {
      final r = target.nodes[n].rotation;
      if (r != null) {
        tRestLocal
          ..[n * 4] = r.x
          ..[n * 4 + 1] = r.y
          ..[n * 4 + 2] = r.z
          ..[n * 4 + 3] = r.w;
      } else {
        _rotationOfMatrix(target.nodes[n].local.storage, tRestLocal, n * 4);
      }
    }

    // Keys: evenly, at the rate asked, ends included.
    final duration = clip.duration;
    final frames = math.max(2, (duration * options.rate).ceil() + 1);
    final times = Float32List(frames);
    for (var i = 0; i < frames; i++) {
      times[i] = duration * i / (frames - 1);
    }
    final mapped = [
      for (final n in tt.order)
        if (map.has(n)) n,
    ];
    final rotations = {for (final n in mapped) n: Float32List(frames * 4)};
    final moves = sourceRoot >= 0 && targetRoot >= 0;
    final rootMoves = Float32List(moves ? frames * 3 : 0);
    final ikChains = [
      for (final c in chains)
        if (c.ik && c.target.length > 1) c,
    ];

    final sampled = AnimationClip(clip);
    final pose = Pose(st.nodeCount);
    final sMatrices = Float32List(st.nodeCount * 16);
    final tPose = Pose(tt.nodeCount);
    final tMatrices = Float32List(ikChains.isEmpty ? 0 : tt.nodeCount * 16);
    final global = Float64List(tt.nodeCount * 4);
    final q = Float64List(4), q2 = Float64List(4), local = Float64List(4);
    // The root's parent's rest, inverted: root positions into its space.
    final parentMatrix = Float64List(16)
      ..setAll(0, [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    final rootParent = moves ? tt.parents[targetRoot] : -1;
    if (rootParent >= 0) _invertAffine(tRest, rootParent * 16, parentMatrix);
    final sRootRest = moves
        ? (
            sRest[sourceRoot * 16 + 12],
            sRest[sourceRoot * 16 + 13],
            sRest[sourceRoot * 16 + 14],
          )
        : (0.0, 0.0, 0.0);

    // Unmapped nodes: as at rest under their (maybe turned) parents.
    void restUnder(int n) {
      final p = tt.parents[n];
      if (p < 0) {
        _copy(tRestLocal, n * 4, global, n * 4);
      } else {
        _multiply(global, p * 4, tRestLocal, n * 4, global, n * 4);
      }
    }

    // [n]'s turn under its parent, from [global], into [local].
    void localOf(int n) {
      final p = tt.parents[n];
      if (p < 0) {
        _copy(global, n * 4, local, 0);
      } else {
        _copy(global, p * 4, q2, 0);
        _conjugateInto(q2, 0);
        _multiply(q2, 0, global, n * 4, local, 0);
      }
      _normalize(local, 0);
    }

    for (var i = 0; i < frames; i++) {
      pose.setRest(source);
      sampled.sample(times[i], pose);
      st.evaluate(pose, sMatrices);
      for (final n in tt.order) {
        if (!map.has(n)) {
          restUnder(n);
          continue;
        }
        // The source's turn from rest — one bone's, or a share of the way
        // between two along a chain.
        final a = map.from[n], b = map.to[n];
        _rotationOf(sMatrices, a, q, 0);
        _multiply(q, 0, sRestInverse, a * 4, q, 0);
        if (b != a) {
          _rotationOf(sMatrices, b, q2, 0);
          _multiply(q2, 0, sRestInverse, b * 4, q2, 0);
          _slerp(q, q2, map.share[n], q);
        }
        // target = A · turn · A⁻¹ · targetPose
        _multiply(align, 0, q, 0, q, 0);
        _multiply(q, 0, alignInverse, 0, q, 0);
        _multiply(q, 0, tPoseRot, n * 4, global, n * 4);
      }
      // The root: the source's travel from rest, turned and scaled.
      var gx = 0.0, gy = 0.0, gz = 0.0;
      if (moves) {
        final moved = _rotate(
          align,
          sMatrices[sourceRoot * 16 + 12] - sRootRest.$1,
          sMatrices[sourceRoot * 16 + 13] - sRootRest.$2,
          sMatrices[sourceRoot * 16 + 14] - sRootRest.$3,
        );
        gx = tPosePos[targetRoot * 3] + moved.$1 * scale;
        gy = tPosePos[targetRoot * 3 + 1] + moved.$2 * scale;
        gz = tPosePos[targetRoot * 3 + 2] + moved.$3 * scale;
        final m = parentMatrix;
        rootMoves
          ..[i * 3] = m[0] * gx + m[4] * gy + m[8] * gz + m[12]
          ..[i * 3 + 1] = m[1] * gx + m[5] * gy + m[9] * gz + m[13]
          ..[i * 3 + 2] = m[2] * gx + m[6] * gy + m[10] * gz + m[14];
      }

      if (ikChains.isNotEmpty) {
        // Where the turns put the target's joints.
        tPose.setRest(target);
        for (final n in mapped) {
          localOf(n);
          for (var k = 0; k < 4; k++) {
            tPose.rotations[n * 4 + k] = local[k];
          }
        }
        if (moves) {
          tPose.translations
            ..[targetRoot * 3] = rootMoves[i * 3]
            ..[targetRoot * 3 + 1] = rootMoves[i * 3 + 1]
            ..[targetRoot * 3 + 2] = rootMoves[i * 3 + 2];
        }
        tt.evaluate(tPose, tMatrices);
        for (final c in ikChains) {
          _reach(c, sMatrices, tMatrices, tRest, align, sRootRest, global);
        }
        // What hangs, unmapped, below a turned chain bone.
        for (final n in tt.order) {
          if (!map.has(n)) restUnder(n);
        }
      }

      for (final n in mapped) {
        localOf(n);
        final out = rotations[n]!;
        // The short way from the last key.
        if (i > 0) {
          final dot =
              out[(i - 1) * 4] * local[0] +
              out[(i - 1) * 4 + 1] * local[1] +
              out[(i - 1) * 4 + 2] * local[2] +
              out[(i - 1) * 4 + 3] * local[3];
          if (dot < 0) {
            for (var k = 0; k < 4; k++) {
              local[k] = -local[k];
            }
          }
        }
        for (var k = 0; k < 4; k++) {
          out[i * 4 + k] = local[k];
        }
      }
    }

    final samplers = <AnimationSamplerData>[];
    final channels = <AnimationChannelData>[];
    for (final n in mapped) {
      channels.add(
        AnimationChannelData(
          sampler: samplers.length,
          node: n,
          path: AnimationPath.rotation,
        ),
      );
      samplers.add(
        AnimationSamplerData(
          input: times,
          output: rotations[n]!,
          interpolation: AnimationInterpolation.linear,
          width: 4,
        ),
      );
    }
    if (moves) {
      channels.add(
        AnimationChannelData(
          sampler: samplers.length,
          node: targetRoot,
          path: AnimationPath.translation,
        ),
      );
      samplers.add(
        AnimationSamplerData(
          input: times,
          output: rootMoves,
          interpolation: AnimationInterpolation.linear,
          width: 3,
        ),
      );
    }
    return AnimationData(
      name: name,
      channels: channels,
      samplers: samplers,
      duration: duration,
    );
  }

  /// Moves [c]'s target chain (its joints where [tMatrices] has them) so
  /// its end reaches where the source's is ([sMatrices]) — from the root's
  /// rest, turned and scaled as the body is — by FABRIK, then turns each
  /// of its bones but the last in [global] to point as the solve put it
  /// (the end keeps the turn the clip gave it).
  void _reach(
    _ChainPair c,
    Float32List sMatrices,
    Float32List tMatrices,
    Float32List tRest,
    Float64List align,
    (double, double, double) sRootRest,
    Float64List global,
  ) {
    final count = c.target.length;
    final points = Float64List(count * 3);
    for (var j = 0; j < count; j++) {
      final n = c.target[j];
      points
        ..[j * 3] = tMatrices[n * 16 + 12]
        ..[j * 3 + 1] = tMatrices[n * 16 + 13]
        ..[j * 3 + 2] = tMatrices[n * 16 + 14];
    }
    final lengths = Float64List(count - 1);
    for (var j = 0; j < count - 1; j++) {
      final dx = points[j * 3 + 3] - points[j * 3];
      final dy = points[j * 3 + 4] - points[j * 3 + 1];
      final dz = points[j * 3 + 5] - points[j * 3 + 2];
      lengths[j] = math.sqrt(dx * dx + dy * dy + dz * dz);
    }
    final se = c.source.last;
    final double ox, oy, oz;
    final double fx, fy, fz;
    final double k;
    if (sourceRoot >= 0 && targetRoot >= 0) {
      // From the root's rest, scaled as the body is: where the source's
      // end stays put, the target's does.
      (ox, oy, oz) = (
        tRest[targetRoot * 16 + 12],
        tRest[targetRoot * 16 + 13],
        tRest[targetRoot * 16 + 14],
      );
      (fx, fy, fz) = sRootRest;
      k = scale;
    } else {
      // No root: from the chain's start, scaled by the chains' lengths.
      final ss = c.source.first;
      (ox, oy, oz) = (points[0], points[1], points[2]);
      (fx, fy, fz) = (
        sMatrices[ss * 16 + 12],
        sMatrices[ss * 16 + 13],
        sMatrices[ss * 16 + 14],
      );
      var sl = 0.0;
      for (var j = 1; j < c.source.length; j++) {
        final a = c.source[j - 1], b = c.source[j];
        final dx = sMatrices[b * 16 + 12] - sMatrices[a * 16 + 12];
        final dy = sMatrices[b * 16 + 13] - sMatrices[a * 16 + 13];
        final dz = sMatrices[b * 16 + 14] - sMatrices[a * 16 + 14];
        sl += math.sqrt(dx * dx + dy * dy + dz * dz);
      }
      var tl = 0.0;
      for (final l in lengths) {
        tl += l;
      }
      k = sl < 1e-9 ? 1.0 : tl / sl;
    }
    final d = _rotate(
      align,
      sMatrices[se * 16 + 12] - fx,
      sMatrices[se * 16 + 13] - fy,
      sMatrices[se * 16 + 14] - fz,
    );
    final goal = [ox + d.$1 * k, oy + d.$2 * k, oz + d.$3 * k];

    final before = Float64List.fromList(points);
    solveFabrik(points, 3, count, lengths, goal);
    // Each bone turned, start first, to point where the solve put it;
    // what is below it on the chain carried round with it.
    for (var j = 0; j < count - 1; j++) {
      final turn = _between(
        (
          before[j * 3 + 3] - before[j * 3],
          before[j * 3 + 4] - before[j * 3 + 1],
          before[j * 3 + 5] - before[j * 3 + 2],
        ),
        (
          points[j * 3 + 3] - points[j * 3],
          points[j * 3 + 4] - points[j * 3 + 1],
          points[j * 3 + 5] - points[j * 3 + 2],
        ),
      );
      if (turn == null) continue;
      for (var m = j; m < count - 1; m++) {
        final n = c.target[m];
        _multiply(turn, 0, global, n * 4, global, n * 4);
      }
      final cx = before[j * 3], cy = before[j * 3 + 1], cz = before[j * 3 + 2];
      for (var m = j + 1; m < count; m++) {
        final p = _rotate(
          turn,
          before[m * 3] - cx,
          before[m * 3 + 1] - cy,
          before[m * 3 + 2] - cz,
        );
        before
          ..[m * 3] = cx + p.$1
          ..[m * 3 + 1] = cy + p.$2
          ..[m * 3 + 2] = cz + p.$3;
      }
    }
  }
}

/// Turns the target's bones ([rot], [pos]: its pose in model space) to
/// point as the source's do at rest ([aims], parents first), each turn
/// carrying what hangs below.
void _align(
  List<_Aim> aims,
  Float32List sRest,
  Float64List align,
  SkeletonTopology tt,
  Float64List rot,
  Float64List pos,
) {
  for (final (s0, s1, t0, t1) in aims) {
    final want = _rotate(
      align,
      sRest[s1 * 16 + 12] - sRest[s0 * 16 + 12],
      sRest[s1 * 16 + 13] - sRest[s0 * 16 + 13],
      sRest[s1 * 16 + 14] - sRest[s0 * 16 + 14],
    );
    final have = (
      pos[t1 * 3] - pos[t0 * 3],
      pos[t1 * 3 + 1] - pos[t0 * 3 + 1],
      pos[t1 * 3 + 2] - pos[t0 * 3 + 2],
    );
    final turn = _between(have, want);
    if (turn == null) continue;
    final ox = pos[t0 * 3], oy = pos[t0 * 3 + 1], oz = pos[t0 * 3 + 2];
    for (final n in tt.subtreeOf(t0)) {
      _multiply(turn, 0, rot, n * 4, rot, n * 4);
      final p = _rotate(
        turn,
        pos[n * 3] - ox,
        pos[n * 3 + 1] - oy,
        pos[n * 3 + 2] - oz,
      );
      pos
        ..[n * 3] = ox + p.$1
        ..[n * 3 + 1] = oy + p.$2
        ..[n * 3 + 2] = oz + p.$3;
    }
  }
}

/// How high [b]'s hips stand above its lowest foot (or the origin), along
/// [up].
double _hipHeight(RigBinding b, Float32List rest, RigAxis up) {
  final (ux, uy, uz) = up.vector;
  double along(int node) =>
      rest[node * 16 + 12] * ux +
      rest[node * 16 + 13] * uy +
      rest[node * 16 + 14] * uz;
  final hips = along(b.nodeOf(HumanoidBone.hips));
  var ground = 0.0;
  var found = false;
  for (final foot in const [HumanoidBone.leftFoot, HumanoidBone.rightFoot]) {
    final n = b.nodeOf(foot);
    if (n < 0) continue;
    final h = along(n);
    ground = found ? math.min(ground, h) : h;
    found = true;
  }
  final height = hips - (found ? ground : 0);
  return height.abs() < 1e-6 ? hips.abs() : height.abs();
}

/// The shorter way from [a] to [b] (unit quaternions), [t] of the way,
/// into [out] (which may be [a]).
void _slerp(Float64List a, Float64List b, double t, Float64List out) {
  var bx = b[0], by = b[1], bz = b[2], bw = b[3];
  var dot = a[0] * bx + a[1] * by + a[2] * bz + a[3] * bw;
  if (dot < 0) {
    bx = -bx;
    by = -by;
    bz = -bz;
    bw = -bw;
    dot = -dot;
  }
  double wa, wb;
  if (dot > 0.9995) {
    wa = 1 - t;
    wb = t;
  } else {
    final theta = math.acos(dot);
    final s = math.sin(theta);
    wa = math.sin((1 - t) * theta) / s;
    wb = math.sin(t * theta) / s;
  }
  out
    ..[0] = a[0] * wa + bx * wb
    ..[1] = a[1] * wa + by * wb
    ..[2] = a[2] * wa + bz * wb
    ..[3] = a[3] * wa + bw * wb;
  _normalize(out, 0);
}

/// The turn taking a model whose rig is [source] to one whose rig is
/// [target]: forward onto forward, up onto up.
Float64List _alignment(RigFile source, RigFile target) {
  List<double> basis(RigFile r) {
    final (fx, fy, fz) = r.forward.vector;
    final (ux, uy, uz) = r.up.vector;
    // right = up × forward
    final rx = uy * fz - uz * fy,
        ry = uz * fx - ux * fz,
        rz = ux * fy - uy * fx;
    return [rx, ry, rz, ux, uy, uz, fx, fy, fz];
  }

  final s = basis(source), t = basis(target);
  // M = T · Sᵀ, columns of each the right, up and forward axes.
  final m = Float64List(16);
  for (var r = 0; r < 3; r++) {
    for (var c = 0; c < 3; c++) {
      var v = 0.0;
      for (var k = 0; k < 3; k++) {
        v += t[k * 3 + r] * s[k * 3 + c];
      }
      m[c * 4 + r] = v;
    }
  }
  m[15] = 1;
  final out = Float64List(4);
  _rotationOfMatrix(m, out, 0);
  return out;
}

/// The shortest turn taking direction [from] to [to]; null for a zero
/// length one.
Float64List? _between(
  (double, double, double) from,
  (double, double, double) to,
) {
  final (ax, ay, az) = from;
  final (bx, by, bz) = to;
  final la = math.sqrt(ax * ax + ay * ay + az * az);
  final lb = math.sqrt(bx * bx + by * by + bz * bz);
  if (la < 1e-9 || lb < 1e-9) return null;
  final x = ax / la, y = ay / la, z = az / la;
  final u = bx / lb, v = by / lb, w = bz / lb;
  final dot = x * u + y * v + z * w;
  if (dot > 1 - 1e-9) return Float64List.fromList([0, 0, 0, 1]);
  final out = Float64List(4);
  if (dot < -1 + 1e-9) {
    // Half a turn about any axis square to [from].
    var px = 0.0, py = -z, pz = y;
    if (px * px + py * py + pz * pz < 1e-12) {
      px = -z;
      py = 0;
      pz = x;
    }
    final l = math.sqrt(px * px + py * py + pz * pz);
    out
      ..[0] = px / l
      ..[1] = py / l
      ..[2] = pz / l
      ..[3] = 0;
    return out;
  }
  out
    ..[0] = y * w - z * v
    ..[1] = z * u - x * w
    ..[2] = x * v - y * u
    ..[3] = 1 + dot;
  _normalize(out, 0);
  return out;
}

/// The rotation of node [n]'s matrix in [m] (16 floats each, column-major,
/// maybe scaled), into [out] at [o].
void _rotationOf(Float32List m, int n, Float64List out, int o) {
  final s = Float64List(16);
  for (var i = 0; i < 16; i++) {
    s[i] = m[n * 16 + i];
  }
  _rotationOfMatrix(s, out, o);
}

/// The rotation of the column-major matrix [m] (maybe scaled) into [out]
/// at [o].
void _rotationOfMatrix(List<double> m, Float64List out, int o) {
  double len(int c) =>
      math.sqrt(m[c] * m[c] + m[c + 1] * m[c + 1] + m[c + 2] * m[c + 2]);
  final sx = math.max(len(0), 1e-12);
  final sy = math.max(len(4), 1e-12);
  final sz = math.max(len(8), 1e-12);
  final m00 = m[0] / sx, m10 = m[1] / sx, m20 = m[2] / sx;
  final m01 = m[4] / sy, m11 = m[5] / sy, m21 = m[6] / sy;
  final m02 = m[8] / sz, m12 = m[9] / sz, m22 = m[10] / sz;
  final trace = m00 + m11 + m22;
  double x, y, z, w;
  if (trace > 0) {
    final s = math.sqrt(trace + 1) * 2;
    w = 0.25 * s;
    x = (m21 - m12) / s;
    y = (m02 - m20) / s;
    z = (m10 - m01) / s;
  } else if (m00 > m11 && m00 > m22) {
    final s = math.sqrt(1 + m00 - m11 - m22) * 2;
    w = (m21 - m12) / s;
    x = 0.25 * s;
    y = (m01 + m10) / s;
    z = (m02 + m20) / s;
  } else if (m11 > m22) {
    final s = math.sqrt(1 + m11 - m00 - m22) * 2;
    w = (m02 - m20) / s;
    x = (m01 + m10) / s;
    y = 0.25 * s;
    z = (m12 + m21) / s;
  } else {
    final s = math.sqrt(1 + m22 - m00 - m11) * 2;
    w = (m10 - m01) / s;
    x = (m02 + m20) / s;
    y = (m12 + m21) / s;
    z = 0.25 * s;
  }
  out
    ..[o] = x
    ..[o + 1] = y
    ..[o + 2] = z
    ..[o + 3] = w;
  _normalize(out, o);
}

/// [m] at [mo] (a column-major affine matrix) inverted into [out].
void _invertAffine(Float32List m, int mo, Float64List out) {
  final a = Float64List(16);
  for (var i = 0; i < 16; i++) {
    a[i] = m[mo + i];
  }
  // The 3×3 part by cofactors, then the translation.
  final a00 = a[0], a01 = a[4], a02 = a[8];
  final a10 = a[1], a11 = a[5], a12 = a[9];
  final a20 = a[2], a21 = a[6], a22 = a[10];
  final c00 = a11 * a22 - a12 * a21;
  final c01 = a12 * a20 - a10 * a22;
  final c02 = a10 * a21 - a11 * a20;
  final det = a00 * c00 + a01 * c01 + a02 * c02;
  final inv = det.abs() < 1e-18 ? 0.0 : 1 / det;
  final i00 = c00 * inv;
  final i01 = (a02 * a21 - a01 * a22) * inv;
  final i02 = (a01 * a12 - a02 * a11) * inv;
  final i10 = c01 * inv;
  final i11 = (a00 * a22 - a02 * a20) * inv;
  final i12 = (a02 * a10 - a00 * a12) * inv;
  final i20 = c02 * inv;
  final i21 = (a01 * a20 - a00 * a21) * inv;
  final i22 = (a00 * a11 - a01 * a10) * inv;
  final tx = a[12], ty = a[13], tz = a[14];
  out
    ..[0] = i00
    ..[1] = i10
    ..[2] = i20
    ..[3] = 0
    ..[4] = i01
    ..[5] = i11
    ..[6] = i21
    ..[7] = 0
    ..[8] = i02
    ..[9] = i12
    ..[10] = i22
    ..[11] = 0
    ..[12] = -(i00 * tx + i01 * ty + i02 * tz)
    ..[13] = -(i10 * tx + i11 * ty + i12 * tz)
    ..[14] = -(i20 * tx + i21 * ty + i22 * tz)
    ..[15] = 1;
}

/// `a · b` into [out] at [o] (any of them may be the same list).
void _multiply(
  Float64List a,
  int ao,
  Float64List b,
  int bo,
  Float64List out,
  int o,
) {
  final ax = a[ao], ay = a[ao + 1], az = a[ao + 2], aw = a[ao + 3];
  final bx = b[bo], by = b[bo + 1], bz = b[bo + 2], bw = b[bo + 3];
  out
    ..[o] = aw * bx + ax * bw + ay * bz - az * by
    ..[o + 1] = aw * by - ax * bz + ay * bw + az * bx
    ..[o + 2] = aw * bz + ax * by - ay * bx + az * bw
    ..[o + 3] = aw * bw - ax * bx - ay * by - az * bz;
}

/// [q] turned round.
Float64List _conjugate(Float64List q) =>
    Float64List.fromList([-q[0], -q[1], -q[2], q[3]]);

void _conjugateInto(Float64List q, int o) {
  q
    ..[o] = -q[o]
    ..[o + 1] = -q[o + 1]
    ..[o + 2] = -q[o + 2];
}

void _copy(Float64List from, int fo, Float64List to, int o) {
  to
    ..[o] = from[fo]
    ..[o + 1] = from[fo + 1]
    ..[o + 2] = from[fo + 2]
    ..[o + 3] = from[fo + 3];
}

void _normalize(Float64List q, int o) {
  final l = math.sqrt(
    q[o] * q[o] +
        q[o + 1] * q[o + 1] +
        q[o + 2] * q[o + 2] +
        q[o + 3] * q[o + 3],
  );
  if (l < 1e-12) {
    q
      ..[o] = 0
      ..[o + 1] = 0
      ..[o + 2] = 0
      ..[o + 3] = 1;
    return;
  }
  for (var k = 0; k < 4; k++) {
    q[o + k] /= l;
  }
}

/// ([x], [y], [z]) turned by [q].
(double, double, double) _rotate(Float64List q, double x, double y, double z) {
  final qx = q[0], qy = q[1], qz = q[2], qw = q[3];
  // t = 2 · (q × v); v' = v + w·t + q × t
  final tx = 2 * (qy * z - qz * y);
  final ty = 2 * (qz * x - qx * z);
  final tz = 2 * (qx * y - qy * x);
  return (
    x + qw * tx + (qy * tz - qz * ty),
    y + qw * ty + (qz * tx - qx * tz),
    z + qw * tz + (qx * ty - qy * tx),
  );
}
