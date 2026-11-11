/// Steps that change a 3-D pose after its clips and layers are blended and
/// before it is skinned: IK, look-at, foot placement, spring bones, a
/// ragdoll's blend.
library;

import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Matrix4;
import 'package:just_graphics_engine/assets.dart';

/// What a [PoseModifier3D] works on: the pose a player's clips and layers
/// made, the model's node tree, and where the model stands.
///
/// [pose] is local: each node's translation, rotation and scale relative to
/// its parent, in the model's own axes (glTF: +Y up). [modelSpace] gives
/// every node's model-space matrix as the pose is now; a modifier that
/// changes a node's local transform calls [changed] so what is below it is
/// worked out again before the next modifier reads it.
final class PoseModifier3DContext {
  /// A context for poses of [model].
  PoseModifier3DContext(this.model)
    : topology = SkeletonTopology.of(model),
      _nodes = Float32List(model.nodes.length * 16);

  /// The model.
  final ModelData model;

  /// Its node tree.
  final SkeletonTopology topology;

  /// The pose being changed.
  Pose get pose => _pose!;
  Pose? _pose;

  /// Engine world from the model's own axes: the entity's world matrix
  /// times `gltfToEngine`. The identity for a player on no entity (an
  /// editor's preview).
  final Matrix4 modelRoot = Matrix4.identity();

  /// How far from the previous fixed step to the latest the pose is drawn
  /// at (1 = the latest).
  double alpha = 1;

  final Matrix4 _inverse = Matrix4.identity();
  bool _inverted = false;

  /// The model's space from the engine's world: [modelRoot] inverted, once
  /// a pass.
  Matrix4 get modelRootInverse {
    if (!_inverted) {
      _inverse
        ..setFrom(modelRoot)
        ..invert();
      _inverted = true;
    }
    return _inverse;
  }

  final Float32List _nodes;
  bool _evaluated = false;

  /// Starts a pass over [pose], drawn at [alpha] with its model at
  /// [modelRoot] (null: the identity).
  void begin(Pose pose, Matrix4? modelRoot, double alpha) {
    _pose = pose;
    _evaluated = false;
    _inverted = false;
    this.alpha = alpha;
    if (modelRoot == null) {
      this.modelRoot.setIdentity();
    } else {
      this.modelRoot.setFrom(modelRoot);
    }
  }

  /// Every node's model-space matrix in [pose] as it is now: column-major,
  /// 16 floats each. Worked out on first ask, then kept up to date by
  /// [changed].
  Float32List get modelSpace {
    if (!_evaluated) {
      topology.evaluate(pose, _nodes);
      _evaluated = true;
    }
    return _nodes;
  }

  /// Says [node]'s local transform in [pose] changed: its subtree's
  /// [modelSpace] matrices are worked out again.
  void changed(int node) {
    if (_evaluated) topology.evaluateSubtree(pose, _nodes, node);
  }
}

/// One step that changes a pose after its clips are blended: an IK solve,
/// a look-at, foot placement, a spring chain, a ragdoll's blend.
///
/// Runs in a [PoseModifierStack3D] on an `AnimationPlayerComponent`, every
/// time its pose is sampled — when drawn, and for its sockets — so it must
/// not keep state that depends on how often that is; state that moves with
/// time steps in a system's fixed update and is only read here.
abstract interface class PoseModifier3D {
  /// Whether it would change anything now: a step with no weight, or no
  /// target yet, is skipped — and a pose with none active is not resampled
  /// for nothing.
  bool get isActive;

  /// Changes [context]'s pose.
  void apply(PoseModifier3DContext context);
}

/// A player's [PoseModifier3D]s, run in order after its clips and layers.
final class PoseModifierStack3D {
  /// The steps, in the order they run.
  final List<PoseModifier3D> modifiers = [];

  /// Whether any step is active.
  bool get isActive {
    for (final m in modifiers) {
      if (m.isActive) return true;
    }
    return false;
  }

  /// Runs every active step over [context].
  void apply(PoseModifier3DContext context) {
    for (final m in modifiers) {
      if (m.isActive) m.apply(context);
    }
  }
}
