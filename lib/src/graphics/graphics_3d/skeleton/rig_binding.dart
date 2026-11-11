/// A model's rig bound to its nodes: which node is each humanoid bone.
library;

import 'dart:typed_data';

import 'package:just_game_engine_formats/just_game_engine_formats.dart';
import 'package:just_graphics_engine/assets.dart';

/// [rig]'s humanoid map on a model's nodes: the node index of each
/// [HumanoidBone], -1 where the rig maps none (or names a node the model
/// lacks).
final class RigBinding {
  RigBinding._(this.topology, this.rig)
    : humanoid = Int32List(HumanoidBone.values.length)
        ..fillRange(0, HumanoidBone.values.length, -1) {
    for (final e in rig.humanoid.entries) {
      final node = topology.indexOf(e.value);
      if (node < 0) continue;
      humanoid[e.key.index] = node;
      _bones[node] = e.key;
    }
  }

  /// [rig] on [model]'s nodes; the last one made for [model] is kept and
  /// handed back while [rig] stays the same.
  factory RigBinding.of(ModelData model, RigFile rig) {
    final known = _cache[model];
    if (known != null && known.rig == rig) return known;
    return _cache[model] = RigBinding._(SkeletonTopology.of(model), rig);
  }

  static final Expando<RigBinding> _cache = Expando('RigBinding');

  /// The model's node tree.
  final SkeletonTopology topology;

  /// The rig.
  final RigFile rig;

  /// Node index per [HumanoidBone] (by its index); -1 where none.
  final Int32List humanoid;

  final Map<int, HumanoidBone> _bones = {};

  /// The node [bone] is on, or -1.
  int nodeOf(HumanoidBone bone) => humanoid[bone.index];

  /// The humanoid bone on [node], or null.
  HumanoidBone? boneAt(int node) => _bones[node];

  /// Whether it maps any humanoid bone.
  bool get isHumanoid => _bones.isNotEmpty;
}
