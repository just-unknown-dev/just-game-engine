library;

import 'dart:ui' show Offset;

import '../../ecs/ecs.dart';

/// What a joint holds its entity's body to — in step with the 3-D
/// `Joint3DComponent`. The joint is on one entity (A, which has a body: a
/// [RigidBody2DComponent] and a [Collider2DComponent]) and names the other ([connectedBody],
/// B). `Physics2DSystem` makes it once both bodies exist, and again when
/// a setting changes ([Physics2DJoints]). Which of [anchor],
/// [connectedAnchor] and [collideConnected] the physics engine takes, for
/// which joint, is said there.
abstract class Joint2DComponent extends Component {
  /// A joint to [connectedBody].
  Joint2DComponent({
    this.connectedBody = EntityTarget.none,
    this.anchor = Offset.zero,
    this.connectedAnchor = Offset.zero,
    this.collideConnected = false,
    this.enabled = true,
  });

  /// The other body's entity — by name or by tag.
  EntityTarget connectedBody;

  /// Where on this entity the joint holds, in its own space.
  Offset anchor;

  /// Where on the other entity it holds, in that entity's space.
  Offset connectedAnchor;

  /// Whether the two bodies still collide with each other.
  bool collideConnected;

  /// Whether the joint acts.
  bool enabled;
}

/// Keeps two bodies a set distance apart, springily.
class DistanceJoint2DComponent extends Joint2DComponent {
  /// A distance joint [length] long.
  DistanceJoint2DComponent({
    super.connectedBody,
    super.anchor,
    super.connectedAnchor,
    super.collideConnected,
    super.enabled,
    this.length = 48.0,
    this.stiffness = 80.0,
    this.damping = 0.25,
  });

  /// How far apart the anchors are kept.
  double length;

  /// How stiff the spring holding them there is: how fast it pulls back,
  /// in hertz. 0 holds the length rigidly.
  double stiffness;

  /// How much the spring's swing is damped: a damping ratio, 0 swinging on,
  /// 1 settling without overshoot.
  double damping;
}

/// Holds two bodies rigidly together (Box2D calls it a weld).
class FixedJoint2DComponent extends Joint2DComponent {
  /// A fixed joint.
  FixedJoint2DComponent({
    super.connectedBody,
    super.anchor,
    super.connectedAnchor,
    super.collideConnected,
    super.enabled,
  });
}

/// Lets two bodies slide along one axis: a drawer, a piston, a lift (Box2D
/// calls it prismatic).
class SliderJoint2DComponent extends Joint2DComponent {
  /// A slider along [axis].
  SliderJoint2DComponent({
    super.connectedBody,
    super.anchor,
    super.connectedAnchor,
    super.collideConnected,
    super.enabled,
    this.axis = const Offset(1, 0),
    this.useLimits = false,
    this.minPosition = -20.0,
    this.maxPosition = 20.0,
    this.enableMotor = false,
    this.motorSpeed = 0.0,
    this.motorMaxForce = 200.0,
  });

  /// The axis it slides along, in this entity's space.
  Offset axis;

  /// Whether it slides only between [minPosition] and [maxPosition].
  bool useLimits;

  /// The limits along [axis].
  double minPosition, maxPosition;

  /// Whether a motor drives it at [motorSpeed].
  bool enableMotor;

  /// The motor's speed along [axis].
  double motorSpeed;

  /// The most force the motor uses.
  double motorMaxForce;
}

/// Lets two bodies turn about one point — a hinge: a door, a pendulum, a
/// swinging sign, a chain's links. The point is [anchor] on this body;
/// with limits it turns only between [minAngle] and [maxAngle] degrees
/// (from how the bodies sat when it was made); a motor can turn it.
class HingeJoint2DComponent extends Joint2DComponent {
  /// A hinge at [anchor].
  HingeJoint2DComponent({
    super.connectedBody,
    super.anchor,
    super.connectedAnchor,
    super.collideConnected,
    super.enabled,
    this.useLimits = false,
    this.minAngle = -45.0,
    this.maxAngle = 45.0,
    this.enableMotor = false,
    this.motorSpeed = 0.0,
    this.motorMaxTorque = 1000.0,
  });

  /// Whether it turns only between [minAngle] and [maxAngle].
  bool useLimits;

  /// The limits, degrees, from how the bodies sat when it was made
  /// (clockwise on screen is positive).
  double minAngle, maxAngle;

  /// Whether a motor turns it at [motorSpeed].
  bool enableMotor;

  /// The motor's speed, degrees a second.
  double motorSpeed;

  /// The most torque the motor uses.
  double motorMaxTorque;
}

/// A wheel on a suspension along [axis].
class WheelJoint2DComponent extends Joint2DComponent {
  /// A wheel joint.
  WheelJoint2DComponent({
    super.connectedBody,
    super.anchor,
    super.connectedAnchor,
    super.collideConnected,
    super.enabled,
    this.axis = const Offset(0, 1),
    this.stiffness = 45.0,
    this.damping = 0.65,
    this.enableMotor = true,
    this.motorSpeed = 12.0,
    this.motorMaxTorque = 250.0,
  });

  /// The suspension's axis, in this entity's space.
  Offset axis;

  /// How stiff the suspension is: how fast it springs back, in hertz. 0 is
  /// no spring.
  double stiffness;

  /// How much the suspension's swing is damped: a damping ratio, 0 bouncing
  /// on, 1 settling without overshoot.
  double damping;

  /// Whether a motor turns the wheel at [motorSpeed].
  bool enableMotor;

  /// The motor's speed, radians per second.
  double motorSpeed;

  /// The most torque the motor uses.
  double motorMaxTorque;
}
