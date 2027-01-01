/// A 2-D skeleton that can go limp.
library;

import 'dart:ui' show Offset;

import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';

/// Lets a 2-D skeleton go limp: [goLimp] makes its bones physics bodies —
/// capsules joined by hinges that bend no more than [limitDegrees] either
/// way — falling and tumbling from how they were moving, blended in over
/// [blendIn] seconds; [recover] lets them go and blends back to what the
/// clips play over [getUpSeconds], the entity moved to where the body lies.
/// Nothing of it exists until it goes limp. Needs 2-D physics.
///
/// On the entity with the `Skeleton2DComponent`; its own physics body (a
/// character's) rests while it is limp.
class Ragdoll2DComponent extends Component {
  /// A ragdoll of [bones].
  Ragdoll2DComponent({
    List<String>? bones,
    this.radius = 6,
    this.mass = 60,
    this.limitDegrees = 60,
    this.friction = 0.6,
    this.layer = 0,
    this.blendIn = 0.1,
    this.getUpSeconds = 0.5,
    this.recoverTrigger = '',
  }) : bones = bones ?? [];

  /// The bones that become bodies, by name; empty for every bone with a
  /// length. A bone between them follows its parent.
  List<String> bones;

  /// How thick each body is round its bone, skeleton pixels.
  double radius;

  /// The whole body's mass, shared by the bones by length.
  double mass;

  /// How far each hinge bends either way from where it went limp, degrees.
  double limitDegrees;

  /// How the bodies grip what they lie on.
  double friction;

  /// The physics layer the bodies are on.
  int layer;

  /// Seconds from the clips' pose to the limp one.
  double blendIn;

  /// Seconds from where it lies back to the clips' pose.
  double getUpSeconds;

  /// An animator trigger fired when it gets up (a get-up state); empty for
  /// none.
  String recoverTrigger;

  /// Whether it is limp now (runtime).
  bool get isLimp => limpNow;

  /// Whether it is limp: kept by its system (runtime, not saved).
  @internal
  bool limpNow = false;

  /// What [goLimp] asked, until its system takes it (runtime).
  @internal
  ({Offset impulse, String bone})? limpAsked;

  /// Whether [recover] was asked, until its system takes it (runtime).
  @internal
  bool recoverAsked = false;

  /// Goes limp at the next step, [impulse] (world units of momentum) given
  /// to [bone]'s body — the hips' (the topmost body) when empty: a hit
  /// that knocks it down.
  void goLimp({Offset impulse = Offset.zero, String bone = ''}) {
    limpAsked = (impulse: impulse, bone: bone);
    recoverAsked = false;
  }

  /// Gets up at the next step, when limp.
  void recover() {
    recoverAsked = true;
    limpAsked = null;
  }
}
