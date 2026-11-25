// The 3-D physics components save, load and describe themselves, and
// colliders become the shapes a backend is given.

@Tags(['physics3d'])
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

void main() {
  group('definitions', () {
    test(
      'the extension registers every component, 3-D only, with stable ids',
      () {
        final context = EngineContext(extensions: [BuiltInComponents.extension])..install(Physics3D());
        addTearDown(context.dispose);
        final ids = <String>{};
        for (final schema in Physics3DDefinitions.all) {
          expect(context.definitions.definitionByType(schema.type), isNotNull);
          expect(
            schema.hints.dimensions,
            Dimensions.threeD,
            reason: schema.type,
          );
          expect(schema.hints.group, 'Physics', reason: 'with the 2-D ones');
          expect(
            schema.id,
            matches(RegExp(r'^[a-z_0-9]+_3d_[0-9a-f]{8}$')),
            reason: schema.type,
          );
          expect(ids.add(schema.id!), isTrue, reason: 'unique id');
        }
        // Bodies, colliders, characters, six joints, a vehicle and its
        // wheels, and camera collision.
        expect(ids, hasLength(12));
      },
    );

    test('every component survives a save and a load', () {
      final samples = <Component>[
        RigidBody3DComponent(
          bodyType: Body3DType.kinematic,
          continuousCollision: true,
          mass: 3,
          friction: 0.8,
          restitution: 0.25,
          gravityScale: 0.5,
          isSensor: true,
          layer: 3,
          canSleep: false,
          lockRotation: true,
          initialVelocity: Vector3(1, 2, 3),
        ),
        Collider3DComponent(
          shape: Collider3DShape.heightField,
          size: Vector3(2, 3, 4),
          radius: 0.7,
          model: 'assets/models/rock.glb',
          meshName: 'Rock',
          heights: [0, 1, 2, 3],
          heightFieldSize: 2,
          cellSize: 0.5,
          offset: Vector3(0, -1, 0),
          rotation: Vector3(0, 0.5, 0),
          scale: Vector3(2, 2, 2),
        ),
        CharacterBody3DComponent(
          radius: 0.4,
          height: 2,
          stepHeight: 0.3,
          layer: 2,
          detectable: false,
        ),
        FixedJoint3DComponent(
          connectedBody: const EntityTarget.name('Door'),
          anchor: Vector3(1, 0, 0),
        ),
        PointJoint3DComponent(connectedBody: const EntityTarget.tag('rope')),
        HingeJoint3DComponent(
          axis: Vector3(0, 0, 1),
          useLimits: true,
          minAngle: -1,
          maxAngle: 2,
          motor: Motor3DState.velocity,
          motorTarget: 3,
          motorMaxTorque: 40,
        ),
        SliderJoint3DComponent(
          useLimits: true,
          minPosition: 0,
          maxPosition: 4,
          motor: Motor3DState.position,
        ),
        DistanceJoint3DComponent(
          connectedAnchor: Vector3(0, 2, 0),
          minDistance: 1,
          maxDistance: 3,
          springFrequency: 2,
        ),
        SixDofJoint3DComponent(
          translationX: SixDofAxis3DMode.free,
          rotationY: SixDofAxis3DMode.limited,
          rotationMin: Vector3(0, -1, 0),
          rotationMax: Vector3(0, 1, 0),
        ),
        WheeledVehicle3DComponent(
          frontWheel: Vector3(0.7, -0.2, -1.2),
          rearWheel: Vector3(0.75, -0.2, 1.1),
          frontWheelRadius: 0.32,
          rearWheelRadius: 0.4,
          drive: VehicleDrive3D.all,
          rearGrip: 0.8,
          gearRatios: [3, 2, 1.4],
          centerOfMassOffset: Vector3(0, 0.3, 0),
          maxPitchRollAngle: 1,
        ),
        VehicleWheel3DComponent(
          vehicle: const EntityTarget.name('Car'),
          wheel: 3,
        ),
      ];
      for (final component in samples) {
        final schema = Physics3DDefinitions.all.firstWhere(
          (s) => s.type == component.runtimeType.toString(),
        );
        final saved = schema.encode(component);
        final json = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
        final loaded = schema.decode(json);
        expect(loaded.runtimeType, component.runtimeType);
        expect(
          jsonEncode(schema.encode(loaded)),
          jsonEncode(saved),
          reason: schema.type,
        );
      }
    });

    test('a character saves its authored height, not a height override', () {
      final schema = Physics3DDefinitions.characterBody;
      final body = CharacterBody3DComponent(height: 1.8)..heightOverride = 1.2;
      final saved = jsonDecode(jsonEncode(schema.encode(body))) as Map<String, dynamic>;
      final fields = saved['fields'] as Map<String, dynamic>;
      expect(fields['height'], 1.8);
      expect(fields.values, isNot(contains(1.2)), reason: 'the override is run time only');
      expect(schema.fields.map((f) => f.name), isNot(contains('heightOverride')));
      expect(schema.hints.fields.keys, isNot(contains('heightOverride')));
      final loaded = schema.decode(saved);
      expect((loaded.height, loaded.heightOverride, loaded.effectiveHeight), (1.8, null, 1.8));
    });

    test('a joint to nobody saves nothing and loads as the world', () {
      final schema = Physics3DDefinitions.hingeJoint;
      final loaded = schema.decode(
        jsonDecode(jsonEncode(schema.encode(HingeJoint3DComponent())))
            as Map<String, dynamic>,
      );
      expect(loaded.connectedBody.isNone, isTrue);
    });
  });

  test('the 2-D and 3-D bodies show the same fields, grouped alike', () {
    final context = EngineContext(extensions: [BuiltInComponents.extension])..install(Physics3D());
    addTearDown(context.dispose);
    final two = context.definitions.definitionByType('RigidBody2DComponent')!;
    final three = context.definitions.definitionByType('RigidBody3DComponent')!;
    final shared = {for (final f in three.fields) f.name};
    expect({for (final f in two.fields) f.name}.containsAll(shared), isTrue, reason: 'every 3-D field has a 2-D twin');
    for (final name in shared) {
      expect(three.hints.fields[name]?.label, two.hints.fields[name]?.label, reason: name);
    }
    expect(three.hints.group, two.hints.group);
    expect(context.definitions.definitionByType('Collider3DComponent')!.hints.group, 'Physics');
  });

  test('the 2-D and 3-D characters show the same fields, grouped alike', () {
    final context = EngineContext(extensions: [BuiltInComponents.extension])..install(Physics3D());
    addTearDown(context.dispose);
    final two = context.definitions.definitionByType('CharacterBody2DComponent')!;
    final three = context.definitions.definitionByType('CharacterBody3DComponent')!;
    final shared = {for (final f in three.fields) f.name};
    expect({for (final f in two.fields) f.name}.containsAll(shared), isTrue, reason: 'every 3-D field has a 2-D twin');
    for (final name in shared) {
      expect(three.hints.fields[name]?.label, two.hints.fields[name]?.label, reason: name);
      expect(three.hints.fields[name]?.description, two.hints.fields[name]?.description, reason: name);
    }
    for (final group in three.hints.fieldGroups!.keys) {
      expect(two.hints.fieldGroups!.keys, contains(group));
    }
    expect(three.hints.group, two.hints.group);
  });

  group('collider shapes', () {
    final shapes = Collider3DShapes();

    test('a box takes its size and the entity scale, as half extents', () {
      final shape = shapes.build(
        Collider3DComponent(size: Vector3(2, 4, 6)),
        Vector3(1, 0.5, -2),
      );
      expect(shape, const Box3DShape(1, 1, 6));
    });

    test('round shapes take the largest scale across them', () {
      expect(
        shapes.build(
          Collider3DComponent(shape: Collider3DShape.sphere, radius: 1),
          Vector3(1, 3, 2),
        ),
        const Sphere3DShape(3),
      );
      expect(
        shapes.build(
          Collider3DComponent(shape: Collider3DShape.capsule, radius: 0.5, height: 3),
          Vector3(2, 1, 1),
        ),
        const Capsule3DShape(0.5, 1),
      );
      expect(
        shapes.build(
          Collider3DComponent(shape: Collider3DShape.cylinder, radius: 0.5, height: 2),
          Vector3(1, 1, 1),
        ),
        const Cylinder3DShape(1, 0.5),
      );
    });

    test('a capsule too short for a straight part is a ball', () {
      expect(
        shapes.build(
          Collider3DComponent(shape: Collider3DShape.capsule, radius: 1, height: 1.5),
          Vector3(1, 1, 1),
        ),
        const Sphere3DShape(1),
      );
    });

    test('an offset or a turn places the shape in its entity', () {
      final shape = shapes.build(
        Collider3DComponent(size: Vector3(2, 2, 2), offset: Vector3(0, -1, 0)),
        Vector3(2, 2, 2),
      );
      expect(shape, isA<Transformed3DShape>());
      final placed = shape! as Transformed3DShape;
      expect(placed.shape, const Box3DShape(2, 2, 2));
      expect(placed.y, -2, reason: 'the offset scales with the entity');
    });

    test(
      'a mesh is shared by bodies of the same model and scale, and a mirror turns it back',
      () {
        final geometry = _Geometry();
        final meshes = Collider3DShapes(geometry: geometry);
        final collider = Collider3DComponent(
          shape: Collider3DShape.mesh,
          model: 'a.glb',
        );
        final first = meshes.build(collider, Vector3(1, 1, 1));
        final second = meshes.build(
          Collider3DComponent(shape: Collider3DShape.mesh, model: 'a.glb'),
          Vector3(1, 1, 1),
        );
        expect(identical(first, second), isTrue);
        final mirrored =
            meshes.build(collider, Vector3(-1, 1, 1))! as Mesh3DShape;
        expect(mirrored.indices, [0, 2, 1]);
        expect(mirrored.positions[3], -1);
      },
    );

    test('a mesh waits for its triangles', () {
      final geometry = _Geometry()..ready = false;
      final meshes = Collider3DShapes(geometry: geometry);
      final collider = Collider3DComponent(
        shape: Collider3DShape.convexHull,
        model: 'a.glb',
      );
      expect(meshes.build(collider, Vector3(1, 1, 1)), isNull);
      geometry.ready = true;
      expect(
        meshes.build(collider, Vector3(1, 1, 1)),
        isA<ConvexHull3DShape>(),
      );
    });

    test('a height field needs its samples', () {
      final field = Collider3DComponent(
        shape: Collider3DShape.heightField,
        heights: [for (var i = 0; i < 16; i++) i < 8 ? 0.0 : 1.0],
        heightFieldSize: 4,
        cellSize: 2,
      );
      final shape =
          shapes.build(field, Vector3(1, 3, 1))! as HeightField3DShape;
      expect(shape.sampleCount, 4);
      expect(shape.cellSize, 2);
      expect(shape.heights.sublist(6, 10), [0, 0, 3, 3]);
      field.heights = [1];
      expect(shapes.build(field, Vector3(1, 1, 1)), isNull);
    });

    test('merged geometry renumbers each part\'s indices', () {
      final merged = AssetCollider3DGeometry.merge([
        ModelGeometry(
          Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]),
          Uint32List.fromList([0, 1, 2]),
        ),
        ModelGeometry(
          Float32List.fromList([5, 0, 0, 6, 0, 0, 5, 1, 0]),
          Uint32List.fromList([0, 1, 2]),
        ),
      ])!;
      expect(merged.positions, hasLength(18));
      expect(merged.indices, [0, 1, 2, 3, 4, 5]);
    });
  });
}

final class _Geometry implements Collider3DGeometry {
  bool ready = true;

  @override
  ModelGeometry? geometryOf(String model, String meshName) => ready
      ? ModelGeometry(
          Float32List.fromList([0, 0, 0, 1, 0, 0, 0, 1, 0]),
          Uint32List.fromList([0, 1, 2]),
        )
      : null;
}
