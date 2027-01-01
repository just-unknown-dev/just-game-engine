// Missions: what is to be done one after another or together, what makes one
// fail, going back to a checkpoint, and a saved game that knows how far they
// are.
import 'package:flutter/material.dart' hide Transform, MouseCursor;
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/widgets.dart';

MissionObjectiveData _do(
  String id,
  String type, {
  Map<String, dynamic> params = const {},
  List<MissionObjectiveData> of = const [],
  bool optional = false,
  bool checkpoint = false,
  double seconds = 0,
  MissionMarkerData? marker,
  List<MissionEffectData> then = const [],
}) => MissionObjectiveData(
  id: id,
  type: type,
  text: 'Do $id',
  params: params,
  objectives: of,
  optional: optional,
  checkpoint: checkpoint,
  seconds: seconds,
  marker: marker,
  onDone: then,
);

MissionObjectiveData _signal(String id, {bool optional = false}) =>
    _do(id, 'signal', params: {'name': id}, optional: optional);

void main() {
  late World world;
  late MissionSystem missions;
  late Entity player;

  setUp(() {
    world = World(extensions: [BuiltInComponents.extension])..initialize();
    world.context.saves
      ..world = world
      ..store = MemorySaveStore()
      ..openLevel = (world, level) async {};
    missions = MissionSystem();
    world
      ..addSystem(HealthSystem())
      ..addSystem(missions);
    player = world.createEntityWithComponents([
      TransformComponent(),
      TagComponent('player'),
      HealthComponent(maxHealth: 10),
      SaveIdComponent(id: 'player'),
    ], name: 'Player');
  });
  tearDown(() => world.dispose());

  void run([double seconds = 1 / 60]) {
    for (var t = 0.0; t < seconds - 1e-9; t += 1 / 60) {
      world.update(1 / 60);
    }
  }

  void emit(String name) {
    world.context.signals.emit(name);
    run();
  }

  Mission begin(MissionFile file, [String path = 'm.mission.json']) {
    world.context.missions.put(path, file);
    final mission = missions.startFile(path, file)!;
    run();
    return mission;
  }

  void goTo(double x, double y) =>
      player.getComponent<TransformComponent>()!.setPositionXY(x, y);

  Entity guard(String name, {double x = 0}) =>
      world.createEntityWithComponents([
        TransformComponent(position: Vector3(x, 0, 0)),
        TagComponent('guard'),
        HealthComponent(maxHealth: 5),
        SaveIdComponent(id: name),
      ], name: name);

  List<String> now(Mission m) => [for (final s in m.current) s.data.id];

  test('one after another, each told as it goes', () {
    final told = <String>[];
    world.events
      ..on<MissionStartedEvent>((e) => told.add('start'))
      ..on<MissionStepEvent>(
        (e) => told.add('${e.step.data.id} ${e.step.status.name}'),
      )
      ..on<MissionDoneEvent>((e) => told.add('done'));
    final m = begin(MissionFile(objectives: [_signal('a'), _signal('b')]));
    expect(now(m), ['a']);
    emit('b');
    expect(now(m), ['a'], reason: 'b is not asked for yet');
    emit('a');
    expect(now(m), ['b']);
    emit('b');
    expect(m.status, MissionStatus.done);
    expect(missions.isDone('m.mission.json'), isTrue);
    expect(told, ['start', 'a active', 'a done', 'b active', 'b done', 'done']);
  });

  test('one signal does not do two in a row', () {
    final m = begin(
      MissionFile(
        objectives: [
          _do('a', 'signal', params: {'name': 'x'}),
          _do('b', 'signal', params: {'name': 'x'}),
        ],
      ),
    );
    emit('x');
    expect(now(m), ['b']);
    emit('x');
    expect(m.status, MissionStatus.done);
  });

  test('together in any order, an optional one passed over', () {
    final m = begin(
      MissionFile(
        objectives: [
          _do(
            'all',
            'all',
            of: [_signal('a'), _signal('b'), _signal('c', optional: true)],
          ),
          _signal('d'),
        ],
      ),
    );
    expect(now(m), ['all', 'a', 'b', 'c']);
    emit('b');
    emit('a');
    expect(m.step('c')!.status, StepStatus.passed);
    expect(now(m), ['d']);
  });

  test('one of several is enough', () {
    final m = begin(
      MissionFile(
        objectives: [
          _do('any', 'any', of: [_signal('a'), _signal('b')]),
        ],
      ),
    );
    emit('b');
    expect(m.status, MissionStatus.done);
    expect(m.step('a')!.status, StepStatus.passed);
  });

  test('reaching a place, and staying there', () {
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(100, 0, 0)),
    ], name: 'Gate');
    final m = begin(
      MissionFile(
        objectives: [
          _do(
            'go',
            'reach',
            params: {'target': 'Gate', 'radius': 10, 'seconds': 1},
          ),
        ],
      ),
    );
    run(0.5);
    goTo(95, 0);
    run(0.5);
    expect(m.step('go')!.goal!.secondsLeft, closeTo(0.5, 0.05));
    goTo(0, 0);
    run();
    goTo(95, 0);
    run(0.9);
    expect(m.status, MissionStatus.active);
    run(0.2);
    expect(m.status, MissionStatus.done);
  });

  test('getting too far away makes it fail', () {
    world.createEntityWithComponents([TransformComponent()], name: 'Van');
    final m = begin(
      MissionFile(
        objectives: [_signal('follow')],
        failWhen: [
          _do(
            'lost',
            'leave',
            params: {'target': 'Van', 'radius': 50, 'seconds': 0.5},
          ),
        ],
      ),
    );
    goTo(60, 0);
    run(0.3);
    goTo(40, 0);
    run(0.3);
    goTo(60, 0);
    run(0.4);
    expect(m.status, MissionStatus.active);
    run(0.2);
    expect(m.status, MissionStatus.failed);
    expect(m.failure, MissionFailure.condition);
    expect(m.failedText, 'Do lost');
  });

  test('beating all of them, though the dead are taken away', () {
    final guards = [guard('g1'), guard('g2'), guard('g3')];
    final m = begin(
      MissionFile(
        objectives: [
          _do('guards', 'defeat', params: {'tag': 'guard'}),
        ],
      ),
    );
    final step = m.step('guards')!;
    expect((step.progress, step.needed), (0, 3));
    guards[0].getComponent<HealthComponent>()!.damage(99);
    run(0.1);
    expect((step.progress, step.needed), (1, 3));
    expect(guards[0].isAlive, isFalse);
    // Unloaded with its part of the level: still to be beaten.
    world.saveIds.unloading(() => world.destroyEntity(guards[1]));
    guards[2].getComponent<HealthComponent>()!.damage(99);
    run(0.1);
    expect((step.progress, step.needed), (2, 3));
    expect(m.status, MissionStatus.active);
    // It comes back, and goes over the edge of the world.
    world.destroyEntity(guard('g2'));
    run(0.1);
    expect(m.status, MissionStatus.done);
  });

  test('so many of them, and signals so many times', () {
    for (var i = 0; i < 5; i++) {
      guard('g$i');
    }
    final m = begin(
      MissionFile(
        objectives: [
          _do('two', 'defeat', params: {'tag': 'guard', 'count': 2}),
          _do('honk', 'signal', params: {'name': 'honk', 'count': 3}),
        ],
      ),
    );
    for (final e in world.allTagged('guard').take(2).toList()) {
      e.getComponent<HealthComponent>()!.damage(99);
    }
    run();
    expect(now(m), ['honk']);
    emit('honk');
    emit('honk');
    expect((m.step('honk')!.progress, m.step('honk')!.needed), (2, 3));
    emit('honk');
    expect(m.status, MissionStatus.done);
  });

  test("the game's values, waiting, and a task the game ends", () {
    final m = begin(
      MissionFile(
        objectives: [
          _do('rich', 'value', params: {'name': 'gold', 'is': 'more', 'to': 4}),
          _do('hold', 'wait', params: {'seconds': 1}),
          _do('photo', 'task'),
        ],
      ),
    );
    world.context.variables.set('gold', 3);
    run();
    expect((m.step('rich')!.progress, m.step('rich')!.needed), (3, 5));
    world.context.variables.add('gold', 2);
    run();
    expect(now(m), ['hold']);
    run(1);
    expect(now(m), ['photo']);
    run(5);
    expect(missions.complete('m.mission.json', 'nothing'), isFalse);
    expect(missions.complete('m.mission.json', 'photo'), isTrue);
    run();
    expect(m.status, MissionStatus.done);
  });

  test('time runs out', () {
    final m = begin(MissionFile(objectives: [_do('go', 'task', seconds: 2)]));
    run(1);
    expect(m.step('go')!.secondsLeft, closeTo(1, 0.05));
    run(1.1);
    expect(m.status, MissionStatus.failed);
    expect(m.failure, MissionFailure.time);
    expect(m.failedText, 'Do go');
    // One the mission can do without only passes by.
    final other = begin(
      MissionFile(
        objectives: [
          _do('race', 'task', seconds: 1, optional: true),
          _signal('b'),
        ],
      ),
      'other.mission.json',
    );
    run(1.1);
    expect(now(other), ['b']);
  });

  test('what comes of it: values, signals, things shown, another', () {
    final door = world.createEntityWithComponents([
      TransformComponent(),
    ], name: 'Door');
    final heard = <String>[];
    world.context.signals.stream.listen(heard.add);
    world.context.missions.put(
      'next.mission.json',
      MissionFile(after: ['m.mission.json'], objectives: [_signal('z')]),
    );
    var own = 0;
    world.context.missions.effects.add(
      'own',
      (world, p) => own += p.whole('by'),
    );
    expect(
      missions.startFile(
        'next.mission.json',
        world.context.missions.file('next.mission.json')!,
      ),
      isNull,
      reason: 'the one before it is not done',
    );
    begin(
      MissionFile(
        onStart: const [
          MissionEffectData('hide', params: {'target': 'Door'}),
        ],
        objectives: [
          MissionObjectiveData(
            id: 'a',
            type: 'signal',
            params: const {'name': 'a'},
            onDone: const [
              MissionEffectData('show', params: {'target': 'Door'}),
              MissionEffectData('own', params: {'by': 3}),
            ],
          ),
          _signal('b'),
        ],
        onDone: const [
          MissionEffectData('add', params: {'name': 'gold', 'by': 500}),
          MissionEffectData('set', params: {'name': 'met'}),
          MissionEffectData('signal', params: {'name': 'fireworks'}),
          MissionEffectData('start', params: {'mission': 'next.mission.json'}),
        ],
      ),
    );
    expect(door.isActive, isFalse);
    emit('a');
    expect(door.isActive, isTrue);
    expect(own, 3);
    emit('b');
    expect(world.context.variables.get<num>('gold'), 500);
    expect(world.context.variables.isOn('met'), isTrue);
    expect(heard, contains('fireworks'));
  });

  test('begins where the player walks in, once', () async {
    world.context.missions.loader = (path) async =>
        MissionFile(title: path, objectives: [_signal('a')]);
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(50, 0, 0)),
      MissionTriggerComponent(mission: 'here.mission.json', radius: 5),
    ]);
    run(0.1);
    expect(missions.all, isEmpty);
    goTo(48, 0);
    run(0.1);
    await pumpEventQueue();
    run(0.1);
    expect(missions.tracked!.file.title, 'here.mission.json');
    emit('a');
    expect(missions.isDone('here.mission.json'), isTrue);
    run(0.1);
    expect(missions.isDone('here.mission.json'), isTrue);
  });

  test('markers show the way, and follow', () {
    final gate = world.createEntityWithComponents([
      TransformComponent(position: Vector3(100, 0, 0)),
    ], name: 'Gate');
    guard('g1', x: 5);
    guard('g2', x: 6);
    final m = begin(
      MissionFile(
        objectives: [
          _do('go', 'reach', params: {'target': 'Gate', 'radius': 5}),
          _do(
            'both',
            'all',
            of: [
              _do(
                'guards',
                'defeat',
                params: {'tag': 'guard'},
                marker: const MissionMarkerData(
                  icon: 'skull',
                  color: '#FF0000',
                ),
              ),
              _do(
                'secret',
                'reach',
                params: {
                  'at': [3, 4, 0],
                },
                marker: const MissionMarkerData(hidden: true),
              ),
            ],
          ),
        ],
      ),
    );
    List<(WorldMarker, Vector3)> placed() => world.markers.placed.toList();
    expect(placed().single.$1.label, 'Do go');
    expect(placed().single.$2.x, 100);
    gate.getComponent<TransformComponent>()!.setPositionXY(120, 0);
    run();
    expect(placed().single.$2.x, 120);
    goTo(120, 0);
    run();
    run();
    expect(now(m), ['both', 'guards', 'secret']);
    expect(placed(), hasLength(2));
    expect(placed().first.$1.icon, 'skull');
    expect(placed().first.$1.color, const Color(0xFFFF0000));
    missions.abandon('m.mission.json');
    run();
    expect(placed(), isEmpty);
  });

  MissionFile job() => MissionFile(
    objectives: [
      _signal('a'),
      _do('hold', 'wait', params: {'seconds': 2}, checkpoint: true),
      _do('guards', 'defeat', params: {'tag': 'guard'}),
    ],
    failWhen: [
      _do('died', 'defeat', params: {'target': 'Player'}),
    ],
  );

  test('a retry goes back to the last checkpoint, the level with it', () async {
    guard('g1');
    guard('g2');
    final m = begin(job());
    world.context.variables.set('gold', 10);
    goTo(7, 0);
    emit('a');
    expect(now(m), ['hold']);
    run(1);
    // Beaten one, spent the gold, then died.
    world.allTagged('guard').first.getComponent<HealthComponent>()!.damage(99);
    world.context.variables.set('gold', 0);
    goTo(500, 0);
    run(0.1);
    player.getComponent<HealthComponent>()!.damage(99);
    run();
    expect(m.status, MissionStatus.failed);
    expect(m.failedText, 'Do died');

    final again = await missions.retry('m.mission.json');
    run();
    expect(again!.status, MissionStatus.active);
    expect(now(again), ['hold']);
    expect(world.context.variables.get<num>('gold'), 10);
    expect(world.allTagged('guard'), hasLength(2));
    player = world.findEntityByName('Player')!;
    expect(player.getComponent<TransformComponent>()!.position.x, 7);
    expect(player.getComponent<HealthComponent>()!.isDead, isFalse);
    // And again from there.
    run(2.1);
    expect(now(again), ['guards']);
    player.getComponent<HealthComponent>()!.damage(99);
    run();
    final third = await missions.retry('m.mission.json');
    expect(now(third!), ['hold']);
  });

  test('a saved game knows how far each mission was', () async {
    final saves = world.context.saves;
    guard('g1');
    guard('g2');
    guard('g3');
    begin(MissionFile(objectives: [_signal('q')]), 'first.mission.json');
    emit('q');
    begin(
      MissionFile(
        objectives: [
          _signal('a'),
          _do(
            'both',
            'all',
            seconds: 60,
            of: [
              _do('hold', 'wait', params: {'seconds': 5}),
              _do('guards', 'defeat', params: {'tag': 'guard'}),
              _do('honk', 'signal', params: {'name': 'honk', 'count': 3}),
            ],
          ),
        ],
      ),
    );
    emit('a');
    emit('honk');
    world.findEntityByName('g2')!.getComponent<HealthComponent>()!.damage(99);
    run(2);
    await saves.save('one', picture: false);

    missions
      ..abandon('m.mission.json')
      ..abandon('first.mission.json');
    run();
    expect(missions.all, isEmpty);

    await saves.load('one');
    run();
    expect(missions.isDone('first.mission.json'), isTrue);
    final m = missions['m.mission.json']!;
    expect(missions.tracked, m);
    expect(now(m), ['both', 'hold', 'guards', 'honk']);
    expect(m.step('a')!.status, StepStatus.done);
    expect(m.step('both')!.secondsLeft, closeTo(58, 0.2));
    expect((m.step('guards')!.progress, m.step('guards')!.needed), (1, 3));
    expect(m.step('honk')!.progress, 1);
    run(3.1);
    expect(m.step('hold')!.status, StepStatus.done);
  });

  test('a new game has none, and a type nobody made is said', () {
    final file = MissionFile(objectives: [_do('a', 'fly')]);
    expect(world.context.missions.validate(file), [
      contains('"fly", which no one made'),
    ]);
    begin(file);
    world.context.saves.newGame();
    run();
    expect(missions.all, isEmpty);
  });

  testWidgets('the tracker shows what to do and the time left', (tester) async {
    begin(
      MissionFile(
        title: 'The harbour job',
        objectives: [
          _do(
            'honk',
            'signal',
            params: {'name': 'honk', 'count': 3},
            seconds: 75,
          ),
        ],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(width: 280, child: MissionTracker(world: world)),
        ),
      ),
    );
    expect(find.text('The harbour job'), findsOneWidget);
    expect(find.text('Do honk'), findsOneWidget);
    expect(find.text('0/3'), findsOneWidget);
    expect(find.text('1:15'), findsOneWidget);
    emit('honk');
    run(5);
    await tester.pump();
    expect(find.text('1/3'), findsOneWidget);
    expect(find.text('1:10'), findsOneWidget);
    missions.fail('m.mission.json', 'Too loud');
    run();
    await tester.pump();
    expect(find.text('Failed: Too loud'), findsOneWidget);
    missions.abandon('m.mission.json');
    run();
    await tester.pump();
    expect(find.byType(DecoratedBox), findsNothing);
  });
}
