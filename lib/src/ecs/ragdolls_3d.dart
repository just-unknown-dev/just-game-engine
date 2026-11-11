/// What turns a 3-D character into a ragdoll and back: the skeleton side
/// says what the parts are, the physics side makes and moves them.
library;

import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Quaternion, Vector3;

import 'engine_context.dart';
import 'world.dart';

/// One part of a ragdoll as a skeleton describes it: a capsule along its
/// own +Y, where it starts in the world (engine axes), and how it hangs
/// from the part before it.
final class RagdollPart3D {
  /// A capsule of [radius] whose straight part is twice [halfHeight] long,
  /// at [position] turned by [rotation], hanging from part [parent] (-1
  /// for the root) at [pivot].
  RagdollPart3D({
    required this.parent,
    required this.radius,
    required this.halfHeight,
    required this.position,
    required this.rotation,
    required this.mass,
    required this.pivot,
    required this.twistAxis,
    required this.planeAxis,
    this.normalHalfCone = 0.5,
    this.planeHalfCone = 0.5,
    this.twistMin = -0.3,
    this.twistMax = 0.3,
  });

  /// The part it hangs from, by index (lower than its own); -1 for the
  /// root.
  final int parent;

  /// The capsule's radius, metres.
  final double radius;

  /// Half its straight part's length, metres.
  final double halfHeight;

  /// Where it starts.
  final Vector3 position;

  /// How it starts turned.
  final Quaternion rotation;

  /// Its mass, kg.
  final double mass;

  /// Where it is joined to its parent.
  final Vector3 pivot;

  /// Along the part, away from its parent: what it twists about.
  final Vector3 twistAxis;

  /// Square to [twistAxis]: what its plane cone opens about.
  final Vector3 planeAxis;

  /// How far it swings, radians, each way of its two cones.
  final double normalHalfCone, planeHalfCone;

  /// How far it twists, radians.
  final double twistMin, twistMax;
}

/// Makes ragdolls in the 3-D world and reads them back. 3-D physics
/// registers one ([ContextRagdolls3D.ragdolls3D]); without it, nothing
/// goes limp.
abstract interface class Ragdolls3D {
  /// Makes a ragdoll of [parts] for [owner] on [layer], its parts moving
  /// at [velocities] (six floats a part: linear, then angular) or at rest;
  /// a handle, 0 when it cannot be made.
  int create(
    Entity owner,
    List<RagdollPart3D> parts, {
    Float32List? velocities,
    int layer = 0,
    double friction = 0.6,
  });

  /// Destroys [ragdoll] and its bodies.
  void destroy(int ragdoll);

  /// Whether [ragdoll] is alive (the world it was made in still is).
  bool isAlive(int ragdoll);

  /// Every part's position and rotation, seven floats a part (world,
  /// engine axes), into [out]; whether it could.
  bool read(int ragdoll, Float32List out);

  /// Pushes part [part] by [impulse] (N s).
  void push(int ragdoll, int part, Vector3 impulse);
}

/// An engine's ragdolls, on its [EngineContext].
extension ContextRagdolls3D on EngineContext {
  /// What makes ragdolls in the 3-D world; null without 3-D physics.
  Ragdolls3D? get ragdolls3D => slot(_key, _Ragdolls.new).ragdolls;

  set ragdolls3D(Ragdolls3D? ragdolls) =>
      slot(_key, _Ragdolls.new).ragdolls = ragdolls;
}

final class _Ragdolls {
  Ragdolls3D? ragdolls;
}

final Object _key = Object();
