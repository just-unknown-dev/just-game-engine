/// Bone masks on a model's nodes: each node's share of a layer.
library;

import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

import 'rig_binding.dart';

/// Each node's share of a layer through [mask], 0–1, on a model with node
/// tree [topology]; groups (body parts, humanoid bones) are found through
/// [rig] and cover nothing without one.
///
/// Every node starts at the mask's default weight; each entry then sets the
/// nodes it covers, a later one over an earlier one. A body part covers its
/// bones and what hangs below them that is not a humanoid bone of another
/// part; a bone or a humanoid bone covers everything below it when
/// recursive. A blend depth ramps the weight up over that many bones.
Float32List resolveBoneMask(
  BoneMaskFile mask,
  SkeletonTopology topology,
  RigBinding? rig,
) {
  final out = Float32List(topology.nodeCount)
    ..fillRange(0, topology.nodeCount, mask.defaultWeight.clamp(0.0, 1.0));
  for (final entry in mask.entries) {
    final weight = entry.weight.clamp(0.0, 1.0);
    final depth = entry.blendDepth < 0 ? 0 : entry.blendDepth;
    if (entry.bone.isNotEmpty) {
      final node = topology.indexOf(entry.bone);
      if (node >= 0) {
        _cover(out, topology, node, weight, depth, entry.recursive, null);
      }
      continue;
    }
    if (rig == null) continue;
    final part = entry.bodyPart;
    if (part != null) {
      // From each of the part's bones whose parent bone is not in it, down
      // to where another part starts.
      bool stop(int node) {
        final bone = rig.boneAt(node);
        return bone != null && bone.part != part;
      }

      for (final bone in HumanoidBone.values) {
        if (bone.part != part) continue;
        final node = rig.nodeOf(bone);
        if (node < 0 || _hasPartAbove(rig, node, part)) continue;
        _cover(out, topology, node, weight, depth, entry.recursive, stop);
      }
      continue;
    }
    final bone = entry.humanoidBone;
    if (bone == null) continue;
    final node = rig.nodeOf(bone);
    if (node >= 0) {
      _cover(out, topology, node, weight, depth, entry.recursive, null);
    }
  }
  return out;
}

/// Each node's share of a layer through the inline [bones] (by node name,
/// each with everything below it when [recursive]): 1 or 0. Null for no
/// bones: every node.
Float32List? resolveBoneList(
  List<String> bones,
  bool recursive,
  SkeletonTopology topology,
) {
  if (bones.isEmpty) return null;
  final out = Float32List(topology.nodeCount);
  final wanted = bones.toSet();
  for (var n = 0; n < topology.nodeCount; n++) {
    if (wanted.contains(topology.nameOf(n))) {
      _cover(out, topology, n, 1, 0, recursive, null);
    }
  }
  return out;
}

/// Whether a bone of [part] is mapped above [node].
bool _hasPartAbove(RigBinding rig, int node, HumanoidBodyPart part) {
  final parents = rig.topology.parents;
  for (var p = parents[node]; p >= 0; p = parents[p]) {
    if (rig.boneAt(p)?.part == part) return true;
  }
  return false;
}

/// Sets [start] (and, when [recursive], everything below it short of where
/// [stop] says) to [weight], ramped over [depth] bones.
void _cover(
  Float32List out,
  SkeletonTopology topology,
  int start,
  double weight,
  int depth,
  bool recursive,
  bool Function(int node)? stop,
) {
  double at(int level) => depth <= 0 || level >= depth
      ? weight
      : weight * (level + 1) / (depth + 1);
  out[start] = at(0);
  if (!recursive) return;
  final stack = <(int, int)>[];
  for (final c in topology.childrenOf(start)) {
    stack.add((c, 1));
  }
  while (stack.isNotEmpty) {
    final (node, level) = stack.removeLast();
    if (stop != null && stop(node)) continue;
    out[node] = at(level);
    for (final c in topology.childrenOf(node)) {
      stack.add((c, level + 1));
    }
  }
}
