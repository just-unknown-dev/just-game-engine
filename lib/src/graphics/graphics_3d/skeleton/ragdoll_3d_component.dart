/// A 3-D character that can go limp: a ragdoll made when it does.
library;

import 'package:just_dart/just_dart.dart' show Vector3;
import 'package:meta/meta.dart' show internal;

import '../../../ecs/ecs.dart';

/// Lets a humanoid model go limp — knocked down, killed — and get up again.
///
/// Nothing is in the physics world until [goLimp]: then a ragdoll is made
/// from the model's humanoid bones where the clips have them (hips, chest,
/// head, arms, legs and feet, each a capsule joined to the one it hangs from),
/// moving as the character was, and the pose blends into it over
/// [blendIn] seconds. [recover] takes the ragdoll away, moves the entity
/// to where the hips lie, tells the animator which way up it is
/// ([faceUpParam]) and to get up ([recoverTrigger]), and blends from the
/// pose it fell into back to the clips over [getUpSeconds].
///
/// Needs 3-D physics in the game; goes on the model's entity.
class Ragdoll3DComponent extends Component {
  /// A character that can go limp.
  Ragdoll3DComponent({
    this.mass = 70,
    this.layer = 0,
    this.blendIn = 0.1,
    this.getUpSeconds = 0.6,
    this.recoverTrigger = '',
    this.faceUpParam = '',
  });

  /// The body's mass, kg, shared among its parts as a person's is.
  double mass;

  /// The ragdoll's collision layer.
  int layer;

  /// Seconds the pose takes to fall into the ragdoll's.
  double blendIn;

  /// Seconds the pose takes to go from where it fell back to the clips'.
  double getUpSeconds;

  /// An animator trigger set when it [recover]s; empty for none.
  String recoverTrigger;

  /// An animator bool parameter set when it [recover]s: whether it lies
  /// face up. Empty for none.
  String faceUpParam;

  /// Whether it is a ragdoll now.
  bool get isLimp => limp;

  /// Goes limp at the next step, pushed by [impulse] (N s, world) — at the
  /// humanoid [bone] (`chest`, `head`, `leftLowerLeg`…), else at the hips.
  void goLimp({Vector3? impulse, String bone = ''}) {
    wantLimp = true;
    wantRecover = false;
    pushImpulse = impulse == null ? null : Vector3.copy(impulse);
    pushBone = bone;
  }

  /// Gets up at the next step, if limp.
  void recover() {
    wantRecover = true;
    wantLimp = false;
  }

  /// Runtime state the pose-modifier system keeps: not saved.
  @internal
  bool limp = false, wantLimp = false, wantRecover = false;

  /// The push [goLimp] asked for.
  @internal
  Vector3? pushImpulse;

  /// Where [pushImpulse] lands.
  @internal
  String pushBone = '';
}
