/// The vehicles side of `Physics3DSystem`.
library;

import 'dart:typed_data';

import 'package:just_physics_engine/physics_3d.dart';
import 'package:meta/meta.dart' show internal;

import '../../ecs/ecs.dart';
import 'vehicle_3d_components.dart';

/// The [WheeledVehicle3DComponent]s side of `Physics3DSystem`, which owns
/// one and keeps them in step each update: after the bodies are brought up
/// to date it makes, makes again and takes down vehicles and hands them
/// their driver's input; after the step it reads them back and puts each
/// [VehicleWheel3DComponent]'s entity where its wheel is.
///
/// A vehicle is made once its entity's body exists, and made again when a
/// setting changes or the body is made again (a new shape or scale: the
/// physics engine took the vehicle with it).
@internal
final class Physics3DVehicles {
  /// Vehicles in the world [physics] gives, on the bodies [bodyOf] names.
  Physics3DVehicles(this._physics, this._bodyOf);

  final Physics3DWorld Function() _physics;
  final int Function(Entity entity) _bodyOf;

  final Map<WheeledVehicle3DComponent, _VehicleLink> _vehicles =
      Map.identity();
  final Map<VehicleWheel3DComponent, _WheelLink> _wheels = Map.identity();
  final Float64List _now = Float64List(_VehicleLink._capacity);
  final Quaternion _q = Quaternion.identity();

  /// Whether there is nothing to keep.
  bool get isEmpty => _vehicles.isEmpty;

  /// Brings the links up to date with [world] at structure [version].
  void refresh(World world, int version) {
    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      WheeledVehicle3DComponent,
    ])) {
      final ids = archetype.entityIds;
      final comps = archetype.getColumn(WheeledVehicle3DComponent)!;
      for (var row = 0; row < ids.length; row++) {
        final comp = comps[row] as WheeledVehicle3DComponent;
        final link = _vehicles[comp] ??= _VehicleLink(
          archetype.entityAt(row),
          comp,
        );
        link.version = version;
      }
    }
    _vehicles.removeWhere((_, link) {
      if (link.version == version) return false;
      _remove(link);
      return true;
    });

    for (final archetype in world.queryArchetypes(const [
      TransformComponent,
      VehicleWheel3DComponent,
    ])) {
      final ids = archetype.entityIds;
      final comps = archetype.getColumn(VehicleWheel3DComponent)!;
      final transforms = archetype.getColumn(TransformComponent)!;
      for (var row = 0; row < ids.length; row++) {
        final comp = comps[row] as VehicleWheel3DComponent;
        final link = _wheels[comp] ??= _WheelLink(
          archetype.entityAt(row),
          comp,
          transforms[row] as TransformComponent,
        );
        link.version = version;
      }
    }
    _wheels.removeWhere((_, link) => link.version != version);
  }

  /// Makes, makes again and takes down vehicles to match their components
  /// and bodies, and hands each its input for the coming step.
  void sync() {
    if (_vehicles.isEmpty) return;
    final physics = _physics();
    for (final link in _vehicles.values) {
      final comp = link.comp;
      final body = link.entity.isActiveInHierarchy ? _bodyOf(link.entity) : 0;
      if (body == 0) {
        _remove(link);
        continue;
      }
      if (link.vehicle != 0 &&
          (link.body != body ||
              !link.madeFrom(comp, _now) ||
              !physics.isVehicle(link.vehicle))) {
        _remove(link);
      }
      if (link.vehicle == 0) {
        final vehicle = physics.createVehicle(body, comp.toSettings());
        if (vehicle == 0) continue;
        link
          ..vehicle = vehicle
          ..body = body
          ..remember(comp);
        comp.vehicle = vehicle;
      }
      if (comp.resetPending) {
        comp.resetPending = false;
        physics.resetVehicle(link.vehicle);
      }
      physics.setVehicleInput(
        link.vehicle,
        forward: comp.throttle,
        right: comp.steering,
        brake: comp.brake,
        handBrake: comp.handBrake,
      );
    }
  }

  /// Reads each vehicle back after the step, and puts its wheels' entities
  /// where its wheels are (drawn between their last two poses, as bodies).
  void readBack(World world) {
    if (_vehicles.isEmpty) return;
    final physics = _physics();
    for (final link in _vehicles.values) {
      final comp = link.comp;
      if (link.vehicle == 0) continue;
      final state = comp.state;
      physics.readVehicle(link.vehicle, state);
      comp
        ..forwardSpeed = state.forwardSpeed
        ..rpm = state.rpm
        ..gear = state.gear
        ..wheelsOnGround = state.wheelsOnGround;
    }
    for (final wheel in _wheels.values) {
      final owner = _ownerOf(world, wheel);
      if (owner == null || owner.vehicle == 0) continue;
      final wheels = owner.comp.state.wheels;
      final index = wheel.comp.wheel;
      if (index < 0 || index >= wheels.length) continue;
      final w = wheels[index];
      final t = wheel.transform;
      t.capturePrevious();
      t.position.setFrom(w.position);
      _q.setFrom(w.rotation);
      t.setRotation(_q);
    }
  }

  /// The vehicle [wheel] belongs to: its target's, or its parent's.
  _VehicleLink? _ownerOf(World world, _WheelLink wheel) {
    final target = wheel.comp.vehicle;
    Entity? entity;
    if (target.isNone) {
      final parent = wheel.entity.getComponent<ParentComponent>()?.parentId;
      entity = parent == null ? null : world.getEntity(parent);
    } else {
      entity = target.resolve(world, wheel.entity);
    }
    if (entity == null) return null;
    final comp = entity.getComponent<WheeledVehicle3DComponent>();
    return comp == null ? null : _vehicles[comp];
  }

  /// Takes every vehicle down — unless the world is gone already
  /// ([worldGone]) — and forgets every component.
  void removeAll({required bool worldGone}) {
    if (!worldGone) {
      for (final link in _vehicles.values) {
        _remove(link);
      }
    }
    _vehicles.clear();
    _wheels.clear();
  }

  void _remove(_VehicleLink link) {
    if (link.vehicle == 0) return;
    // Gone already when its body was destroyed: a no-op then.
    _physics().destroyVehicle(link.vehicle);
    link
      ..vehicle = 0
      ..body = 0;
    link.comp
      ..vehicle = 0
      ..state.clear();
  }
}

/// A vehicle component and the physics engine's vehicle.
final class _VehicleLink {
  _VehicleLink(this.entity, this.comp);

  final Entity entity;
  final WheeledVehicle3DComponent comp;
  int version = -1;
  int vehicle = 0;
  int body = 0;

  // What it was made from, compared number by number each update.
  final Float64List _made = Float64List(_capacity);
  int _count = -1;

  static const int _capacity = 48;

  bool madeFrom(WheeledVehicle3DComponent c, Float64List now) {
    final n = _write(c, now);
    if (n != _count) return false;
    for (var i = 0; i < n; i++) {
      if (now[i] != _made[i]) return false;
    }
    return true;
  }

  void remember(WheeledVehicle3DComponent c) => _count = _write(c, _made);

  static int _write(WheeledVehicle3DComponent c, Float64List out) {
    var n = 0;
    void put3(Vector3 v) {
      out[n++] = v.x;
      out[n++] = v.y;
      out[n++] = v.z;
    }

    put3(c.up);
    put3(c.forward);
    put3(c.frontWheel);
    put3(c.rearWheel);
    put3(c.centerOfMassOffset);
    out[n++] = c.frontWheelRadius;
    out[n++] = c.rearWheelRadius;
    out[n++] = c.wheelWidth;
    out[n++] = c.suspensionMinLength;
    out[n++] = c.suspensionMaxLength;
    out[n++] = c.suspensionFrequency;
    out[n++] = c.suspensionDamping;
    out[n++] = c.maxSteerAngle;
    out[n++] = c.drive.index.toDouble();
    out[n++] = c.frontGrip;
    out[n++] = c.rearGrip;
    out[n++] = c.traction;
    out[n++] = c.maxBrakeTorque;
    out[n++] = c.maxHandBrakeTorque;
    out[n++] = c.engineTorque;
    out[n++] = c.engineMinRpm;
    out[n++] = c.engineMaxRpm;
    out[n++] = c.reverseGearRatio;
    out[n++] = c.shiftUpRpm;
    out[n++] = c.shiftDownRpm;
    out[n++] = c.differentialRatio;
    out[n++] = c.antiRollStiffness;
    out[n++] = c.maxPitchRollAngle;
    final gears = c.gearRatios;
    out[n++] = gears.length.toDouble();
    for (var i = 0; i < gears.length && i < 8; i++) {
      out[n++] = gears[i];
    }
    return n;
  }
}

/// A wheel component and its transform.
final class _WheelLink {
  _WheelLink(this.entity, this.comp, this.transform);

  final Entity entity;
  final VehicleWheel3DComponent comp;
  final TransformComponent transform;
  int version = -1;
}
