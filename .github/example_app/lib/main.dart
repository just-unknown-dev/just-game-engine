// A small 2D and 3D game: something from each native part of the engine, so
// a build of it compiles and links them all.

import 'package:flutter/material.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final engine = Engine(
    config: EngineConfig(
      defaultSystems: DefaultSystems.all,
      services: [
        Graphics3D(
          onUnsupported: (reason) => debugPrint('No 3D here: $reason'),
        ),
        if (Physics3D.isSupported) Physics3D(),
      ],
    ),
  );
  await engine.initialize();
  await engine.input.attachGamepads();

  engine.camera.mainCamera
    ..lens = const CameraLens.perspective(near: 0.1, far: 500)
    ..position = const Offset(0, -3)
    ..z = -8
    ..pitch = -0.36;

  final world = engine.world;
  world.createEntityWithComponents([
    TransformComponent(euler: Vector3(-0.9, 0.4, 0)),
    Light3DComponent(kind: Light3DKind.directional, intensity: 3),
  ], name: 'Sun');
  world.createEntityWithComponents([
    TransformComponent(position: Vector3(0, 0.5, 0)),
    Cube3DComponent(color: Colors.green),
    if (engine.physics3D != null)
      Collider3DComponent(shape: Collider3DShape.matchShape),
  ], name: 'Ground');
  world.createEntityWithComponents([
    TransformComponent(position: Vector3(0, -3, 0)),
    Sphere3DComponent(color: Colors.orange),
    if (engine.physics3D != null) ...[
      Collider3DComponent(shape: Collider3DShape.matchShape),
      RigidBody3DComponent(),
    ],
  ], name: 'Ball');

  world.createEntityWithComponents([
    TransformComponent(position: Vector3.fromXY(0, 100)),
    Rectangle2DComponent(width: 40, height: 40),
    RigidBody2DComponent(),
    Collider2DComponent(shape: Collider2DShape.matchShape),
  ], name: 'Crate');

  engine.start();
  runApp(
    MaterialApp(
      home: Scaffold(body: GameWidget(engine: engine)),
    ),
  );
}
