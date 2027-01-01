// A level's saved state: what moved, changed, came and went is put back —
// into the level as its file has it, or into the one still running.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

World _world() {
  final world = World(extensions: [BuiltInComponents.extension])..initialize();
  addTearDown(world.dispose);
  return world;
}

/// A door, a crate, a key on the crate, a wall that is not saved.
void _level(World world) {
  Entity make(
    String name,
    double x, {
    bool saved = true,
    List<Component> more = const [],
  }) => world.createEntityWithComponents([
    TransformComponent(position: Vector3(x, 0, 0)),
    if (saved) SaveIdComponent(),
    ...more,
  ], name: name);
  make('Door', 1);
  final crate = make('Crate', 2, more: [HealthComponent(maxHealth: 10)]);
  final key = make('Key', 3);
  key.addComponent(ParentComponent(parentId: crate.id));
  crate.addComponent(ChildrenComponent()..addChild(key.id));
  make('Wall', 4, saved: false);
}

Vector3 _at(World world, String name) =>
    world.findEntityByName(name)!.getComponent<TransformComponent>()!.position;

Map<String, dynamic> _json(Map<String, dynamic> saved) =>
    jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;

void main() {
  group('save IDs', () {
    test('an entity is found by its ID, else by its name', () {
      final world = _world();
      final a = world.createEntityWithComponents([
        SaveIdComponent(id: 'chest'),
      ], name: 'A');
      final b = world.createEntityWithComponents([
        SaveIdComponent(),
      ], name: 'B');
      final none = world.createEntityWithComponents([SaveIdComponent()]);
      expect(world.saveIds.find('chest'), a);
      expect(world.saveIds.find('B'), b);
      expect(world.saveIds.find('A'), isNull);
      expect(world.saveIds.idOf(none), isNull);
      b.name = 'C';
      expect(world.saveIds.find('B'), isNull);
      expect(world.saveIds.find('C'), b);
    });

    test('of two with one ID the older counts', () {
      final world = _world();
      final a = world.createEntityWithComponents([SaveIdComponent(id: 'x')]);
      world.createEntityWithComponents([
        SaveIdComponent(id: 'x'),
        TransformComponent(),
      ]);
      expect(world.saveIds.find('x'), a);
      expect(world.saveIds.entities, {'x': a});
    });

    test(
      'the destroyed are remembered, until made again or the level goes',
      () {
        final world = _world();
        final a = world.createEntityWithComponents([SaveIdComponent(id: 'a')]);
        final b = world.createEntityWithComponents([SaveIdComponent(id: 'b')]);
        final c = world.createEntityWithComponents([SaveIdComponent(id: 'c')]);
        world.destroyEntity(a);
        world.saveIds.unloading(() => world.destroyEntity(b));
        c.removeComponent<SaveIdComponent>();
        expect(world.saveIds.destroyed, {'a'});
        world.createEntityWithComponents([SaveIdComponent(id: 'a')]);
        expect(world.saveIds.destroyed, isEmpty);
        world.destroyEntity(world.saveIds.find('a')!);
        world.destroyAllEntities();
        expect(world.saveIds.destroyed, isEmpty);
        expect(world.saveIds.find('a'), isNull);
      },
    );
  });

  group('a level', () {
    test('comes back as the player left it', () async {
      final played = _world();
      _level(played);
      _at(played, 'Door').y = -3;
      played
              .findEntityByName('Crate')!
              .getComponent<HealthComponent>()!
              .health =
          4;
      played.destroyEntity(played.findEntityByName('Key')!);
      _at(played, 'Wall').y = -9;
      final saved = _json(WorldSnapshot.take(played));

      final fresh = _world();
      _level(fresh);
      await WorldSnapshot.restore(fresh, saved);
      expect(_at(fresh, 'Door').y, -3);
      expect(
        fresh
            .findEntityByName('Crate')!
            .getComponent<HealthComponent>()!
            .health,
        4,
      );
      expect(fresh.findEntityByName('Key'), isNull);
      expect(_at(fresh, 'Wall').y, 0, reason: 'it has no save ID');
      // Saved again, the key is gone still.
      expect(_json(WorldSnapshot.take(fresh)), saved);
    });

    test('a component added, taken off, an entity switched off', () async {
      final played = _world();
      _level(played);
      played.findEntityByName('Door')!
        ..addComponent(TagComponent('open'))
        ..isActive = false;
      played.findEntityByName('Crate')!.removeComponent<HealthComponent>();
      final saved = _json(WorldSnapshot.take(played));

      final fresh = _world();
      _level(fresh);
      await WorldSnapshot.restore(fresh, saved);
      final door = fresh.findEntityByName('Door')!;
      expect(door.getComponent<TagComponent>()!.tags, contains('open'));
      expect(door.isActive, isFalse);
      expect(
        fresh.findEntityByName('Crate')!.hasComponent<HealthComponent>(),
        isFalse,
      );
    });

    test(
      'something made while it ran is made again, children and all',
      () async {
        final played = _world();
        _level(played);
        final turret = played.createEntityWithComponents([
          TransformComponent(position: Vector3(10, 0, 5)),
          SaveIdComponent.unique(),
          HealthComponent(maxHealth: 7),
        ], name: 'Turret');
        final barrel = played.createEntityWithComponents([
          TransformComponent(position: Vector3(11, 0, 5)),
          ParentComponent(parentId: turret.id),
        ], name: 'Barrel');
        turret.addComponent(ChildrenComponent()..addChild(barrel.id));
        final saved = _json(WorldSnapshot.take(played));

        for (final running in [false, true]) {
          final world = running ? played : _world();
          if (!running) _level(world);
          await WorldSnapshot.restore(world, saved);
          final made = world.findEntityByName('Turret')!;
          expect(made.getComponent<HealthComponent>()!.maxHealth, 7);
          final under = world.findEntityByName('Barrel')!;
          expect(under.getComponent<ParentComponent>()!.parentId, made.id);
          expect(made.getComponent<ChildrenComponent>()!.childIds, [under.id]);
          expect(_at(world, 'Barrel').x, 11);
          expect(
            world
                .query(const [HealthComponent])
                .where((e) => e.name == 'Turret'),
            hasLength(1),
          );
          // It still follows.
          made.getComponent<TransformComponent>()!.position.x = 20;
          world.update(1 / 60);
          expect(_at(world, 'Barrel').x, 21);
        }
      },
    );

    test(
      'links between saved entities: taken off, and put on another',
      () async {
        final played = _world();
        _level(played);
        final crate = played.findEntityByName('Crate')!;
        final key = played.findEntityByName('Key')!;
        final door = played.findEntityByName('Door')!;
        key.getComponent<ParentComponent>()!.parentId = door.id;
        crate.getComponent<ChildrenComponent>()!.removeChild(key.id);
        door.addComponent(ChildrenComponent()..addChild(key.id));
        final onDoor = _json(WorldSnapshot.take(played));
        key.getComponent<ParentComponent>()!.parentId = null;
        final loose = _json(WorldSnapshot.take(played));

        final fresh = _world();
        _level(fresh);
        await WorldSnapshot.restore(fresh, onDoor);
        Entity named(String name) => fresh.findEntityByName(name)!;
        expect(
          named('Key').getComponent<ParentComponent>()!.parentId,
          named('Door').id,
        );
        expect(_at(fresh, 'Key').x, 3);
        _at(fresh, 'Door').x = 2;
        fresh.update(1 / 60);
        expect(_at(fresh, 'Key').x, 4);
        await WorldSnapshot.restore(fresh, loose);
        expect(named('Key').getComponent<ParentComponent>()?.parentId, isNull);
        expect(_at(fresh, 'Key').x, 3);
      },
    );

    test('two that changed places: each under the other', () async {
      final world = _world();
      _level(world);
      final before = _json(WorldSnapshot.take(world));
      final crate = world.findEntityByName('Crate')!,
          key = world.findEntityByName('Key')!;
      key.getComponent<ParentComponent>()!.parentId = null;
      crate.addComponent(ParentComponent(parentId: key.id));
      final turned = _json(WorldSnapshot.take(world));
      await WorldSnapshot.restore(world, before);
      expect(key.getComponent<ParentComponent>()!.parentId, crate.id);
      expect(crate.getComponent<ParentComponent>()?.parentId, isNull);
      await WorldSnapshot.restore(world, turned);
      expect(crate.getComponent<ParentComponent>()!.parentId, key.id);
      expect(key.getComponent<ChildrenComponent>()!.childIds, [crate.id]);
    });

    test('a try again on the spot: only what differs is set', () async {
      final world = _world();
      _level(world);
      final before = WorldSnapshot.take(world);
      final door = world.findEntityByName('Door')!;
      _at(world, 'Door').y = -3;
      world.destroyEntity(world.findEntityByName('Key')!);
      await WorldSnapshot.restore(world, before);
      expect(world.findEntityByName('Door'), door, reason: 'the same entity');
      expect(_at(world, 'Door').y, 0);
      final key = world.findEntityByName('Key')!;
      expect(
        key.getComponent<ParentComponent>()!.parentId,
        world.findEntityByName('Crate')!.id,
      );
      expect(world.saveIds.destroyed, isEmpty);
    });

    test('what was taken does not change with the world', () async {
      final world = _world();
      _level(world);
      final saved = WorldSnapshot.take(world);
      final text = jsonEncode(saved);
      _at(world, 'Door').setValues(9, 9, 9);
      world.findEntityByName('Crate')!.getComponent<HealthComponent>()!.health =
          1;
      expect(jsonEncode(saved), text);
    });

    test('places are true ones: saved far out, loaded at the start', () async {
      final played = _world();
      _level(played);
      played.floatingOrigin.shift(Vector3(2048, 0, 0));
      expect(_at(played, 'Door').x, 1 - 2048);
      final saved = _json(WorldSnapshot.take(played));
      final fresh = _world();
      _level(fresh);
      await WorldSnapshot.restore(fresh, saved);
      expect(_at(fresh, 'Door').x, 1);
      expect(_at(fresh, 'Key').x, 3);
    });

    test('what a component keeps beyond its definition', () async {
      final played = _world()
        ..createEntityWithComponents([
          SaveIdComponent(id: 'bomb'),
          LifetimeComponent(5),
        ])
        ..createEntityWithComponents([
          SaveIdComponent(id: 'flag'),
          CheckpointComponent(respawnPosition: Vector3.zero()),
        ]);
      played.saveIds.find('bomb')!.getComponent<LifetimeComponent>()!.update(3);
      played.saveIds
              .find('flag')!
              .getComponent<CheckpointComponent>()!
              .isActivated =
          true;
      final saved = _json(WorldSnapshot.take(played));
      final fresh = _world();
      await WorldSnapshot.restore(fresh, saved);
      expect(
        fresh.saveIds
            .find('bomb')!
            .getComponent<LifetimeComponent>()!
            .timeRemaining,
        2,
      );
      expect(
        fresh.saveIds
            .find('flag')!
            .getComponent<CheckpointComponent>()!
            .isActivated,
        isTrue,
      );
    });

    test(
      'a state of a newer engine, or none at all, is refused and nothing changes',
      () async {
        final world = _world();
        _level(world);
        await expectLater(
          WorldSnapshot.restore(world, {
            'version': SceneFormat.current + 1,
            'entities': <Object?>[],
          }),
          throwsA(isA<UnsupportedFormatVersionException>()),
        );
        await expectLater(
          WorldSnapshot.restore(world, {
            'version': SceneFormat.current,
            'entities': 'x',
          }),
          throwsFormatException,
        );
        expect(world.findEntityByName('Door'), isNotNull);
      },
    );
  });
}
