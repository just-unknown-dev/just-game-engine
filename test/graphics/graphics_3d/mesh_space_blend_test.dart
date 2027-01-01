// A layer blended in the model's space: a masked bone keeps the way its
// own clip faces it in the model, whatever its unmasked parent does — where
// a local blend would carry it round with the parent.
@Tags(['graphics3d'])
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/src/graphics/graphics_3d/pose_layers.dart'
    show blendOver, blendOverMeshSpace;
import 'package:just_graphics_engine/just_graphics_engine.dart'
    show ModelData, Pose, Quaternion, SkeletonTopology, Vector3, loadModelData;
import 'package:just_graphics_engine/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ModelData chain;
  late SkeletonTopology topology;
  late List<int> joints;

  setUpAll(() async {
    chain = await loadModelData(jointChainGlb(3), name: 'chain');
    topology = SkeletonTopology.of(chain);
    joints = chain.skins.single.joints;
  });

  void turn(Pose pose, int node, double degrees) {
    final q = Quaternion.axisAngle(Vector3(0, 0, 1), degrees * math.pi / 180);
    pose.rotations
      ..[node * 4] = q.x
      ..[node * 4 + 1] = q.y
      ..[node * 4 + 2] = q.z
      ..[node * 4 + 3] = q.w;
  }

  /// [node]'s turn about z in the model, in degrees.
  double modelTurn(Pose pose, int node) {
    var total = 0.0;
    for (var n = node; n >= 0; n = topology.parents[n]) {
      final o = n * 4;
      total += 2 * math.atan2(pose.rotations[o + 2], pose.rotations[o + 3]);
    }
    return total * 180 / math.pi;
  }

  test('a masked child keeps its model-space turn over a turning parent', () {
    final root = joints[0], mid = joints[1];
    // The body (root) leans 40° in the base; the layer's clip holds the
    // middle joint at 10° in the model, the root upright.
    final base = Pose.rest(chain);
    turn(base, root, 40);
    final over = Pose.rest(chain);
    turn(over, mid, 10);
    final mask = Float32List(topology.nodeCount);
    for (final n in topology.subtreeOf(mid)) {
      mask[n] = 1;
    }

    final local = Pose.rest(chain)..setFrom(base);
    blendOver(local, over, 1, mask);
    expect(modelTurn(local, mid), closeTo(50, 1e-3), reason: 'carried round');

    final mesh = Pose.rest(chain)..setFrom(base);
    blendOverMeshSpace(
      mesh,
      over,
      1,
      mask,
      topology,
      Float32List(topology.nodeCount * 12),
    );
    expect(modelTurn(mesh, root), closeTo(40, 1e-3), reason: 'base kept');
    expect(modelTurn(mesh, mid), closeTo(10, 1e-3), reason: 'as its clip');
    expect(
      modelTurn(mesh, joints[2]),
      closeTo(10, 1e-3),
      reason: 'below it follows it',
    );
  });

  test('half way turns half way in the model', () {
    final root = joints[0], mid = joints[1];
    final base = Pose.rest(chain);
    turn(base, root, 40);
    final over = Pose.rest(chain);
    turn(over, mid, 10);
    final mask = Float32List(topology.nodeCount)..[mid] = 1;
    final mesh = Pose.rest(chain)..setFrom(base);
    blendOverMeshSpace(
      mesh,
      over,
      0.5,
      mask,
      topology,
      Float32List(topology.nodeCount * 12),
    );
    // Base faces it at 40°, the clip at 10°: half way is 25°.
    expect(modelTurn(mesh, mid), closeTo(25, 1e-3));
  });
}
