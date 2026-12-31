import 'package:just_physics_engine/physics_3d.dart';

import '../../ecs/ecs.dart';

/// Which wheels a [WheeledVehicle3DComponent]'s engine turns.
enum VehicleDrive3D {
  /// The rear wheels: a racing car, a pickup.
  rear,

  /// The front wheels: a hatchback, a van.
  front,

  /// All four: a rally car, a tractor, a monster truck.
  all,
}

/// Makes a rigid body a wheeled vehicle: four wheels on suspension, an
/// engine, a gearbox that shifts by itself, and differentials.
///
/// It goes on an entity with a [RigidBody3DComponent] (dynamic, with a
/// mass: a car is about 1200 kg) and a `Collider3DComponent`, its body.
/// `Physics3DSystem` makes the vehicle once the body exists, and makes it
/// again when a setting changes (its wheels stop spinning then).
///
/// Drive it by writing [throttle], [steering], [brake] and [handBrake]
/// each update, before physics runs; read what it does from [forwardSpeed],
/// [rpm], [gear], [wheelsOnGround] and [state]. Draw its wheels with
/// [VehicleWheel3DComponent]s.
///
/// Its axes are its entity's: [up] and [forward] (-Y and -Z by default,
/// which is how a glTF car facing +Z sits once loaded); its right is
/// forward × up (+X is its left by default). The wheels are given by the
/// front and rear **left** wheels' attachment points ([frontWheel],
/// [rearWheel]); the right wheels are those mirrored in X.
class WheeledVehicle3DComponent extends Component {
  /// A vehicle; the defaults are a small rear-driven car on 0.3 m wheels.
  WheeledVehicle3DComponent({
    Vector3? up,
    Vector3? forward,
    Vector3? frontWheel,
    Vector3? rearWheel,
    this.frontWheelRadius = 0.3,
    this.rearWheelRadius = 0.3,
    this.wheelWidth = 0.2,
    this.suspensionMinLength = 0.05,
    this.suspensionMaxLength = 0.3,
    this.suspensionFrequency = 1.5,
    this.suspensionDamping = 0.5,
    this.maxSteerAngle = 0.6,
    this.drive = VehicleDrive3D.rear,
    this.frontGrip = 1.0,
    this.rearGrip = 1.0,
    this.traction = 1.0,
    this.maxBrakeTorque = 1500.0,
    this.maxHandBrakeTorque = 4000.0,
    this.engineTorque = 500.0,
    this.engineMinRpm = 1000.0,
    this.engineMaxRpm = 6000.0,
    List<double>? gearRatios,
    this.reverseGearRatio = -2.9,
    this.shiftUpRpm = 4000.0,
    this.shiftDownRpm = 2000.0,
    this.differentialRatio = 3.42,
    this.antiRollStiffness = 1000.0,
    this.maxPitchRollAngle = 3.141592653589793,
    Vector3? centerOfMassOffset,
  }) : up = up ?? Vector3(0, -1, 0),
       forward = forward ?? Vector3(0, 0, -1),
       frontWheel = frontWheel ?? Vector3(0.8, 0, -1.3),
       rearWheel = rearWheel ?? Vector3(0.8, 0, 1.3),
       gearRatios = gearRatios ?? [2.66, 1.78, 1.3, 1.0, 0.74],
       centerOfMassOffset = centerOfMassOffset ?? Vector3.zero();

  /// Its up and forward, in its entity's space.
  Vector3 up, forward;

  /// Where the front-left and rear-left wheels' suspension is attached, in
  /// its entity's space; the right wheels mirror them in X.
  Vector3 frontWheel, rearWheel;

  /// The wheels' radii and width, metres.
  double frontWheelRadius, rearWheelRadius, wheelWidth;

  /// How far each wheel hangs below its attachment point, pushed all the
  /// way up and hanging all the way down (metres).
  double suspensionMinLength, suspensionMaxLength;

  /// The springs' frequency (Hz; 1.5 soft, 3 a stiff racer) and damping.
  double suspensionFrequency, suspensionDamping;

  /// How far the front wheels steer each way, radians.
  double maxSteerAngle;

  /// Which wheels the engine turns.
  VehicleDrive3D drive;

  /// Cornering grip of the front and rear tyres: 1 is a road tyre, below 1
  /// slides (a rear below the front drifts).
  double frontGrip, rearGrip;

  /// The tyres' grip along their rolling: acceleration and braking.
  double traction;

  /// The most torque each brake, and each rear hand brake, puts on its
  /// wheel (N·m).
  double maxBrakeTorque, maxHandBrakeTorque;

  /// The engine's most torque (N·m), its idle and its redline (rpm).
  double engineTorque, engineMinRpm, engineMaxRpm;

  /// The forward gears' ratios, first gear first (1 to 8).
  List<double> gearRatios;

  /// The reverse gear's ratio, below 0.
  double reverseGearRatio;

  /// The rpm it shifts up and down at.
  double shiftUpRpm, shiftDownRpm;

  /// The differentials' ratio: higher pulls harder, tops out sooner.
  double differentialRatio;

  /// Each axle's anti-roll bar: it leans less in corners. Not a force but
  /// how fast the bar rights a lean (1/s²), so one number holds back any
  /// weight: 3000 suits a car and a bus alike. A bar moves no more than the
  /// lighter wheel carries, so none lifts the vehicle.
  double antiRollStiffness;

  /// How far it may pitch or roll before it is held, radians; π is free.
  double maxPitchRollAngle;

  /// Moves its centre of mass (its entity's space; +Y lowers it): lower is
  /// harder to tip over.
  Vector3 centerOfMassOffset;

  // ── Driving: written by gameplay each update, never saved ──────────────

  /// The accelerator, -1 to 1: below 0 drives backwards (the gearbox picks
  /// reverse once it stands still enough).
  double throttle = 0.0;

  /// The steering, -1 (full left) to 1 (full right).
  double steering = 0.0;

  /// The brake and the hand brake (rear wheels), 0 to 1.
  double brake = 0.0, handBrake = 0.0;

  /// Stops the engine and the wheels spinning at the next update: for a
  /// vehicle put back on the road.
  void reset() => resetPending = true;

  /// Set by [reset]; the physics system clears it.
  bool resetPending = false;

  // ── Read after each step; runtime only ────────────────────────────────

  /// The physics engine's vehicle, or 0 before it is made.
  int vehicle = 0;

  /// Its speed along its forward, m/s (below 0 reversing).
  double forwardSpeed = 0.0;

  /// The engine's rpm.
  double rpm = 0.0;

  /// The gear: 0 neutral, below 0 reverse.
  int gear = 0;

  /// How many wheels touch the ground.
  int wheelsOnGround = 0;

  /// Everything the physics engine says about it, its wheels included
  /// (each wheel's contact, slip and where it is drawn). Wheels 0 and 1 are
  /// the front left and right, 2 and 3 the rear.
  final Vehicle3DState state = Vehicle3DState();

  /// The vehicle the physics engine makes from these settings.
  Vehicle3DSettings toSettings() {
    VehicleWheel3DSettings wheel(int i) {
      final front = i < 2;
      final left = i.isEven;
      final at = front ? frontWheel : rearWheel;
      final driven = switch (drive) {
        VehicleDrive3D.rear => !front,
        VehicleDrive3D.front => front,
        VehicleDrive3D.all => true,
      };
      return VehicleWheel3DSettings(
        position: Vector3(left ? at.x : -at.x, at.y, at.z),
        radius: front ? frontWheelRadius : rearWheelRadius,
        width: wheelWidth,
        suspensionMinLength: suspensionMinLength,
        suspensionMaxLength: suspensionMaxLength,
        suspensionFrequency: suspensionFrequency,
        suspensionDamping: suspensionDamping,
        maxSteerAngle: front ? maxSteerAngle : 0,
        driven: driven,
        maxBrakeTorque: maxBrakeTorque,
        maxHandBrakeTorque: front ? 0 : maxHandBrakeTorque,
        longitudinalGrip: traction,
        lateralGrip: front ? frontGrip : rearGrip,
      );
    }

    return Vehicle3DSettings(
      wheels: [for (var i = 0; i < 4; i++) wheel(i)],
      up: Vector3.copy(up),
      forward: Vector3.copy(forward),
      maxPitchRollAngle: maxPitchRollAngle,
      centerOfMassOffset: Vector3.copy(centerOfMassOffset),
      engineMaxTorque: engineTorque,
      engineMinRpm: engineMinRpm,
      engineMaxRpm: engineMaxRpm,
      gearRatios: List.of(gearRatios),
      reverseGearRatio: reverseGearRatio,
      shiftUpRpm: shiftUpRpm,
      shiftDownRpm: shiftDownRpm,
      differentialRatio: differentialRatio,
      antiRollStiffness: antiRollStiffness,
    );
  }
}

/// Draws one wheel of a [WheeledVehicle3DComponent]: `Physics3DSystem`
/// puts its entity where the wheel is after every step, steered and
/// rolling, so a wheel model on it (made in the vehicle's own axes) turns
/// as the wheel does. Its own transform is written, never read.
class VehicleWheel3DComponent extends Component {
  /// Wheel [wheel] (0 front left, 1 front right, 2 rear left, 3 rear right)
  /// of [vehicle]'s entity, or of its parent's when [vehicle] is none.
  VehicleWheel3DComponent({this.vehicle = EntityTarget.none, this.wheel = 0});

  /// The vehicle's entity; none means this entity's parent.
  EntityTarget vehicle;

  /// Which wheel: 0 front left, 1 front right, 2 rear left, 3 rear right.
  int wheel;
}
