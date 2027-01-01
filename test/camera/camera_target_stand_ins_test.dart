// A camera following someone not made yet — the player, before play
// spawns them — frames what stands in for them, so an editor's preview
// shows the shot play will open on.

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _view = Size(800, 600);

void main() {
  late World world;
  late OutputCamera output;
  late CameraBrain brain;

  setUp(() {
    world = World();
    output = OutputCamera(viewportSize: _view);
    brain = CameraBrain(output)..defaultBlend = CameraBlend.cut;
  });
  tearDown(() => world.dispose());

  Entity at(Offset position, List<Component> components, {String? name}) =>
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(position.dx, position.dy, 0)),
        ...components,
      ], name: name);

  Entity camera(EntityTarget follow) => at(const Offset(-500, -500), [
    VirtualCameraComponent(follow: follow),
    CameraFramingComponent(
      deadZoneWidth: 0,
      deadZoneHeight: 0,
      dampingX: 0,
      dampingY: 0,
    ),
  ], name: 'Main');

  test('with nobody to follow, the camera frames the stand-in', () {
    final spawn = at(const Offset(300, 200), const [], name: 'Spawn');
    camera(const EntityTarget.tag('player'));
    final asked = <EntityTarget>[];
    brain.targets.standIns = (target) {
      asked.add(target);
      return [spawn];
    };

    brain.evaluate(world, 0, snap: true);

    expect(brain.liveState!.position, const Offset(300, 200));
    expect(asked, [const EntityTarget.tag('player')]);
  });

  test('once the target is there, it is followed and the stand-in is not '
      'asked', () {
    final spawn = at(const Offset(300, 200), const [], name: 'Spawn');
    camera(const EntityTarget.tag('player'));
    var asked = 0;
    brain.targets.standIns = (_) {
      asked++;
      return [spawn];
    };
    at(const Offset(900, 100), [TagComponent('player')], name: 'Player');

    brain.evaluate(world, 0, snap: true);

    expect(brain.liveState!.position, const Offset(900, 100));
    expect(asked, 0);
  });

  test('without stand-ins a camera with nobody to follow stays put', () {
    at(const Offset(300, 200), const [], name: 'Spawn');
    camera(const EntityTarget.tag('player'));

    brain.evaluate(world, 0, snap: true);

    expect(brain.liveState!.position, const Offset(-500, -500));
  });

  test('never asked for self or for nobody', () {
    final resolver = brain.targets..beginFrame(world);
    final spawn = at(const Offset(300, 200), const [], name: 'Spawn');
    var asked = 0;
    resolver.standIns = (_) {
      asked++;
      return [spawn];
    };

    expect(resolver.resolveTarget(EntityTarget.none), isNull);
    expect(resolver.resolveTarget(const EntityTarget.self()), isNull);
    expect(resolver.resolveTargetAll(EntityTarget.none), isEmpty);
    expect(asked, 0);
  });

  test('a tag with nobody stands in all of them; one by name the first', () {
    final resolver = brain.targets..beginFrame(world);
    final a = at(const Offset(0, 0), const [], name: 'A');
    final b = at(const Offset(10, 0), const [], name: 'B');
    resolver.standIns = (_) => [a, b];

    expect(resolver.resolveTargetAll(const EntityTarget.tag('player')), [a, b]);
    expect(resolver.resolveTarget(const EntityTarget.name('Player')), a);
    expect(resolver.resolveTargetAll(const EntityTarget.name('Player')), [a]);
  });
}
