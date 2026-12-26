// Saved games: slots with a head to list, the game's variables and parts,
// older versions, autosaves, levels left and come back to, and stores that
// fail.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

World _world() {
  final world = World(extensions: [BuiltInComponents.extension])..initialize();
  addTearDown(world.dispose);
  return world;
}

/// Opens a level of one door, called after the level.
Future<void> _open(World world, String level) async {
  world.destroyAllEntities();
  await Future<void>.delayed(Duration.zero);
  world.createEntityWithComponents([
    TransformComponent(),
    SaveIdComponent(),
  ], name: 'Door of $level');
}

double _y(World world, String name) => world
    .findEntityByName(name)!
    .getComponent<TransformComponent>()!
    .position
    .y;

void _setY(World world, String name, double y) =>
    world
            .findEntityByName(name)!
            .getComponent<TransformComponent>()!
            .position
            .y =
        y;

final class _Bag implements SavePart {
  List<String> things = [];
  int resets = 0;

  @override
  String get saveName => 'bag';

  @override
  Object? saveState() => things.isEmpty ? null : things;

  @override
  void restoreState(Object? state) {
    if (state == null) resets++;
    things = [...?(state as List?)?.cast<String>()];
  }
}

/// Fails to write while [broken].
final class _Failing implements SaveStore {
  final MemorySaveStore under = MemorySaveStore();
  bool broken = false;

  @override
  Future<Map<String, String>> heads() => under.heads();
  @override
  Future<String?> read(String slot) => under.read(slot);
  @override
  Future<void> write(
    String slot, {
    required String head,
    required String game,
  }) => broken
      ? Future.error(const FileSystemException('The disk is full'))
      : under.write(slot, head: head, game: game);
  @override
  Future<void> delete(String slot) => under.delete(slot);
}

Future<T> _next<T extends GameEvent>(World world) {
  final done = Completer<T>();
  world.events.on<T>((e) {
    if (!done.isCompleted) done.complete(e);
  });
  return done.future;
}

void main() {
  late World world;
  late SaveGames saves;

  setUp(() {
    world = _world();
    saves = SaveGames(world: world, store: MemorySaveStore())
      ..openLevel = _open;
  });

  test('a game saved in one session is loaded in the next', () async {
    final bag = _Bag()..things = ['rope', 'lamp'];
    saves
      ..level = 'harbour'
      ..parts.add(bag);
    await _open(world, 'harbour');
    _setY(world, 'Door of harbour', -3);
    world.context.variables.set('gold', 25);
    saves.update(90);
    final head = await saves.save(
      'slot_1',
      title: 'The harbour',
      info: {'chapter': 2},
    );
    expect(head.playTime, const Duration(seconds: 90));

    final next = _world();
    final bag2 = _Bag();
    final again = SaveGames(world: next, store: saves.store)
      ..openLevel = _open
      ..parts.add(bag2);
    final slot = (await again.slots()).single;
    expect(
      [slot.slot, slot.title, slot.level, slot.info],
      [
        'slot_1',
        'The harbour',
        'harbour',
        {'chapter': 2},
      ],
    );
    expect(slot.playTime, const Duration(seconds: 90));
    final loaded = <GameLoadedEvent>[];
    next.events.on<GameLoadedEvent>(loaded.add);
    await again.load('slot_1');
    expect(loaded.single.slot.title, 'The harbour');
    expect(_y(next, 'Door of harbour'), -3);
    expect(next.context.variables.get<num>('gold'), 25);
    expect(bag2.things, ['rope', 'lamp']);
    expect(again.playTime, const Duration(seconds: 90));
    expect(again.level, 'harbour');
    expect(again.isLoading, isFalse);
  });

  test('a system of the world has its part without being asked', () async {
    final system = CheckpointSystem();
    world.addSystem(system);
    system.setRespawnPoint(Vector3(5, 6, 7));
    final game = saves.capture();
    system.setRespawnPoint(Vector3.zero());
    await saves.restore(game);
    expect(system.currentRespawnPoint, Vector3(5, 6, 7));
    saves.newGame();
    expect(system.currentRespawnPoint, Vector3.zero());
  });

  test('what is saved is the moment it was asked for', () async {
    await _open(world, 'a');
    _setY(world, 'Door of a', 1);
    final saving = saves.save('s');
    _setY(world, 'Door of a', 2);
    world.context.variables.set('late', true);
    await saving;
    await saves.load('s');
    expect(_y(world, 'Door of a'), 1);
    expect(world.context.variables.has('late'), isFalse);
  });

  test(
    'levels left and come back to stay as they were, over a save too',
    () async {
      await _open(world, 'cellar');
      saves.level = 'cellar';
      _setY(world, 'Door of cellar', -3);
      await saves.goTo('attic');
      expect(world.findEntityByName('Door of cellar'), isNull);
      expect(_y(world, 'Door of attic'), 0);
      _setY(world, 'Door of attic', -5);
      await saves.save('s');
      await saves.goTo('cellar');
      expect(_y(world, 'Door of cellar'), -3);
      await saves.load('s');
      expect([saves.level, _y(world, 'Door of attic')], ['attic', -5]);
      await saves.goTo('cellar');
      expect(_y(world, 'Door of cellar'), -3);
    },
  );

  test('an older version is made a newer one, step by step', () async {
    world.context.variables.set('coins', 7);
    await saves.save('old');
    final asked = <int>[];
    final newer = SaveGames(world: world, store: saves.store)
      ..gameVersion = 4
      ..migrations.addAll({
        1: (game) {
          asked.add(1);
          final v = game['variables'] as Map;
          v['gold'] = (v.remove('coins') as num) * 100;
        },
        3: (game) => asked.add(3),
      });
    await newer.load('old');
    expect(asked, [1, 3]);
    expect(world.context.variables.toMap(), {'gold': 700});

    await newer.save('new');
    await expectLater(
      saves.load('new'),
      throwsA(
        isA<SaveException>().having(
          (e) => '${e.cause}',
          'cause',
          contains('newer version of the game'),
        ),
      ),
    );
  });

  test('what cannot be loaded says so and leaves the game alone', () async {
    await _open(world, 'a');
    await expectLater(saves.load('none'), throwsA(isA<SaveException>()));
    await saves.store.write('bad', head: '{', game: 'not a game');
    await saves.store.write('cut', head: '{}', game: 'JGS1:abcd');
    await saves.store.write('list', head: '{}', game: '[1]');
    for (final slot in ['bad', 'cut', 'list']) {
      await expectLater(
        saves.load(slot),
        throwsA(isA<SaveException>()),
        reason: slot,
      );
    }
    expect(world.findEntityByName('Door of a'), isNotNull);
    expect(
      await saves.slots(),
      isEmpty,
      reason: 'heads that are none are left out',
    );
    expect(() => saves.save('../x'), throwsArgumentError);
    expect(() => saves.load(''), throwsArgumentError);
  });

  test('a save that fails says so, and the one before stays', () async {
    final store = _Failing();
    saves.store = store;
    world.context.variables.set('gold', 1);
    await saves.save('s');
    store.broken = true;
    world.context.variables.set('gold', 2);
    await expectLater(saves.save('s'), throwsA(isA<SaveException>()));
    store.broken = false;
    await saves.load('s');
    expect(world.context.variables.get<num>('gold'), 1);
  });

  test('delete empties a slot; the newest is listed first', () async {
    await saves.save('a');
    await Future<void>.delayed(const Duration(milliseconds: 3));
    await saves.save('b');
    expect([for (final s in await saves.slots()) s.slot], ['b', 'a']);
    await saves.delete('b');
    await saves.delete('never');
    expect([for (final s in await saves.slots()) s.slot], ['a']);
  });

  group('autosave', () {
    Future<List<String>> slots() async => [
      for (final s in await saves.slots()) s.slot,
    ];

    test('by the clock, in turns, the oldest replaced', () async {
      saves.autosave = const AutosaveSettings(
        every: Duration(minutes: 1),
        keep: 2,
      );
      saves.update(59);
      expect(await slots(), isEmpty);
      final order = <String>[];
      for (var i = 0; i < 3; i++) {
        saves.update(60);
        await pumpEventQueue();
        while (true) {
          final now = await saves.slots();
          if (now.isNotEmpty &&
              now.length >= (i == 0 ? 1 : 2) &&
              (order.isEmpty || now.first.slot != order.last)) {
            order.add(now.first.slot);
            expect(now.first.isAutosave, isTrue);
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        await Future<void>.delayed(const Duration(milliseconds: 3));
      }
      expect(order, ['auto_1', 'auto_2', 'auto_1']);
      expect(saves.lastError, isNull);
    });

    test('at a checkpoint, once the game allows it', () async {
      var fighting = true;
      saves
        ..autosave = const AutosaveSettings(every: null)
        ..canAutosave = () => !fighting;
      saves
        ..checkpointReached(world)
        ..update(1 / 60);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(await slots(), isEmpty);
      fighting = false;
      final saved = _next<GameSavedEvent>(world);
      saves.update(1 / 60);
      expect((await saved).slot.slot, 'auto_1');
    });

    test('one that fails is told of, and the game goes on', () async {
      saves
        ..store = (_Failing()..broken = true)
        ..autosave = const AutosaveSettings(every: Duration(seconds: 1))
        ..update(2);
      while (saves.lastError == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(saves.lastError, isA<SaveException>());
    });
  });

  test('a picture is kept with the head; one that fails is left out', () async {
    final png = Uint8List.fromList([1, 2, 3]);
    saves.takePicture = () async => png;
    await saves.save('a');
    expect((await saves.slots()).single.picture, png);
    await saves.save('a', picture: false);
    expect((await saves.slots()).single.picture, isNull);
    saves.takePicture = () => Future.error(StateError('no frame'));
    expect((await saves.save('a')).picture, isNull);
  });

  group('on the device', () {
    late Directory folder;
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      folder = Directory.systemTemp.createTempSync('saves_test_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            ..setMockMethodCallHandler(channel, (call) async => folder.path);
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        folder.deleteSync(recursive: true);
      });
    });

    test(
      'each game is a file of its own, and another session reads it',
      () async {
        saves.store = SaveStore.standard();
        world.context.variables.set('gold', 3);
        await saves.save('slot_1', title: 'One');
        await saves.save('slot_2');
        final files = [
          for (final f in folder.listSync(recursive: true))
            if (f is File)
              f.path.substring(folder.path.length).replaceAll(r'\', '/'),
        ];
        expect(files, contains('/just_game_engine/saves/just_storage.json'));
        expect(
          files.where((f) => f.startsWith('/just_game_engine/saves/slot_1/')),
          isNotEmpty,
        );

        final next = _world();
        final again = SaveGames(world: next, store: SaveStore.standard());
        expect((await again.slots()).map((s) => s.slot).toSet(), {
          'slot_1',
          'slot_2',
        });
        await again.load('slot_1');
        expect(next.context.variables.get<num>('gold'), 3);
        await again.delete('slot_1');
        await expectLater(again.load('slot_1'), throwsA(isA<SaveException>()));
      },
    );
  });

  group('in the engine', () {
    testWidgets('a checkpoint saves the game, with a picture of it', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final engine = Engine();
        await engine.initialize();
        addTearDown(engine.dispose);
        engine.saves
          ..store = MemorySaveStore()
          ..autosave = const AutosaveSettings(every: null);
        engine.world
          ..addSystem(CheckpointSystem())
          ..createEntityWithComponents([
            TransformComponent(),
            TagComponent('player'),
          ])
          ..createEntityWithComponents([
            TransformComponent(),
            CheckpointComponent(respawnPosition: Vector3(1, 2, 0)),
          ]);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: GameWidget(engine: engine),
          ),
        );
        expect(engine.saves.takePicture, isNotNull);
        engine.start();
        final saved = <GameSavedEvent>[];
        engine.world.events.on<GameSavedEvent>(saved.add);
        for (var i = 0; i < 100 && saved.isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final slot = (await engine.saves.slots()).single;
        expect(slot.slot, 'auto_1');
        expect(slot.playTime, greaterThan(Duration.zero));
        // A PNG, no wider than asked for.
        expect(slot.picture!.sublist(1, 4), 'PNG'.codeUnits);
        final width = ByteData.sublistView(slot.picture!, 16).getUint32(0);
        expect(width, lessThanOrEqualTo(320));
        await tester.pumpWidget(const SizedBox());
        expect(engine.saves.takePicture, isNull);
      });
    });
  });

  test('a save is one line of text, small', () async {
    for (var i = 0; i < 200; i++) {
      world.createEntityWithComponents([
        TransformComponent(),
        SaveIdComponent(id: 'crate $i'),
      ]);
    }
    await saves.save('s');
    final text = (await saves.store.read('s'))!;
    expect(text, startsWith('JGS1:'));
    expect(text.length, lessThan(jsonEncode(saves.capture()).length ~/ 8));
  });
}
