// A world's floating origin: a shift moves every transform (its previous
// pose too) back by the amount, a child stays where it is on its parent,
// listeners and the event bus hear it, true and world coordinates convert
// both ways; past its threshold the automatic system shifts by the player's
// position snapped to the grid, x and z only unless vertical.
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

final class _Heard implements OriginShiftListener {
  final List<Vector3> shifts = [];

  @override
  void onOriginShift(Vector3 by) => shifts.add(Vector3.copy(by));
}

void main() {
  late World world;

  setUp(() => world = World(extensions: [BuiltInComponents.extension]));

  test('a shift moves transforms, keeps children on their parents, tells listeners', () {
    final parent = world.createEntityWithComponents([TransformComponent(position: Vector3(2100, 5, -3000))], name: 'Parent');
    final child = world.createEntityWithComponents([
      TransformComponent(position: Vector3(2101, 5, -3000)),
      ParentComponent(parentId: parent.id),
    ], name: 'Child');
    world.transformHierarchy.propagate();
    final heard = _Heard();
    final origin = world.floatingOrigin..addListener(heard);
    OriginShiftedEvent? event;
    world.events.on<OriginShiftedEvent>((e) => event = e);

    origin.shift(Vector3(2048, 0, -3072));
    final p = parent.getComponent<TransformComponent>()!;
    expect([p.position.x, p.position.y, p.position.z], [52, 5, 72]);
    expect(p.prevPosition.x, 52, reason: 'drawn between two poses that moved together');
    world.transformHierarchy.propagate();
    expect(child.getComponent<TransformComponent>()!.position.x, 53, reason: 'still a metre from its parent');
    expect(heard.shifts.single.x, 2048);
    expect(event!.origin.z, -3072);
    expect(origin.offset.x, 2048);
    final truth = origin.toTrue(p.position);
    expect([truth.x, truth.z], [2100, -3000]);
    expect(origin.toLocal(truth).x, 52);
  });

  test('past the threshold, a shift by the player snapped to the grid', () {
    final player = world.createEntityWithComponents([
      TransformComponent(position: Vector3(1900, -40, 100)),
      StreamingSourceComponent(),
    ], name: 'Player');
    world.addSystem(FloatingOriginSystem());
    world.update(1 / 60);
    expect(world.floatingOrigin.shifts, 0, reason: '1.9 km: within 2 km');
    player.getComponent<TransformComponent>()!.position.x = 2300;
    world.update(1 / 60);
    final origin = world.floatingOrigin;
    expect(origin.shifts, 1);
    expect([origin.offset.x, origin.offset.y, origin.offset.z], [2304, 0, 0], reason: 'snapped to 256 m, height left alone');
    expect(player.getComponent<TransformComponent>()!.position.x, -4);
    world.update(1 / 60);
    expect(origin.shifts, 1, reason: 'near the origin again');
    origin.automatic = false;
    player.getComponent<TransformComponent>()!.position.x = 9000;
    world.update(1 / 60);
    expect(origin.shifts, 1, reason: 'off: only the game shifts it');
  });

  test('components keeping world positions of their own move with it', () {
    final checkpoint = CheckpointComponent(respawnPosition: Vector3(2500, 0, 10));
    final effects = EffectComponent();
    final move = MoveEffect(to: Vector3(2600, 0, 0), durationTicks: 60);
    effects.player.add(move, 0);
    world.createEntityWithComponents([TransformComponent(position: Vector3(2500, 0, 0)), checkpoint, effects]);
    world.floatingOrigin.shift(Vector3(2048, 0, 0));
    expect(checkpoint.respawnPosition.x, 452);
    expect(move.to.x, 552);
  });

  test('a 2-D game (no streaming source, no 3-D camera) never shifts on its own', () {
    world.addSystem(FloatingOriginSystem(camera: () => null));
    world.createEntityWithComponents([TransformComponent(position: Vector3(90000, 0, 0))]);
    world.update(1 / 60);
    expect(world.floatingOrigin.shifts, 0);
  });
}
