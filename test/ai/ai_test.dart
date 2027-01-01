// AI characters: behaviour trees and what each of their nodes does, senses,
// squads that take turns, moving, trees from files, and what a saved game
// keeps.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _dt = 1 / 60;

/// A task that notes when it starts, runs and ends, and gives what [next]
/// says.
class _Probe extends BtTask {
  _Probe(this.name, this.log, [this.next = BtStatus.success]);

  final String name;
  final List<String> log;
  BtStatus next;

  @override
  void onStart(BtRun run) => log.add('$name+');

  @override
  BtStatus tick(BtRun run) => next;

  @override
  void onEnd(BtRun run, {required bool aborted}) =>
      log.add(aborted ? '$name!' : '$name-');
}

World _world({bool deep = true}) => World()
  ..sceneMode = deep ? SceneMode.threeD : SceneMode.twoD
  ..initialize()
  ..addSystem(BehaviorTreeSystem())
  ..addSystem(SensesSystem());

void _steps(World world, double seconds) {
  for (var i = 0; i < (seconds / _dt).round(); i++) {
    world.update(_dt);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late World world;
  late Entity guard;
  late BehaviorTreeComponent c;
  late List<String> log;

  setUp(() {
    world = _world();
    addTearDown(world.dispose);
    guard = world.createEntityWithComponents([
      TransformComponent(),
      c = BehaviorTreeComponent(ticksPerSecond: 60),
    ]);
    log = [];
  });

  /// Asks [root] once, [dt] seconds on.
  BtStatus tick(BtNode root, [double dt = 0.1]) {
    c.root = root;
    final run = c.run ??= BtRun(world, guard, c);
    run
      ..deltaTime = dt
      ..time += dt
      ..ticks += 1;
    return root.run(run);
  }

  group('composites', () {
    test('a sequence goes on where it was, and fails with a child', () {
      final a = _Probe('a', log), b = _Probe('b', log, BtStatus.running);
      final root = BtSequence()..children = [a, b, _Probe('c', log)];
      expect(tick(root), BtStatus.running);
      expect(tick(root), BtStatus.running);
      expect(log, ['a+', 'a-', 'b+']);
      b.next = BtStatus.failure;
      expect(tick(root), BtStatus.failure);
      expect(log, ['a+', 'a-', 'b+', 'b-']);
      expect(root.isActive, isFalse);
    });

    test('a selector runs the first that works', () {
      final root = BtSelector()
        ..children = [
          _Probe('a', log, BtStatus.failure),
          _Probe('b', log),
          _Probe('c', log),
        ];
      expect(tick(root), BtStatus.success);
      expect(log, ['a+', 'a-', 'b+', 'b-']);
    });

    test('an earlier child takes over only where it is to', () {
      final fight = _Probe('fight', log, BtStatus.running)
        ..decorators = [BtCompare('target', takesOver: true)];
      final rest = _Probe('rest', log, BtStatus.running)
        ..decorators = [BtCompare('tired')];
      final walk = _Probe('walk', log, BtStatus.running);
      final root = BtSelector()..children = [fight, rest, walk];
      tick(root);
      c.blackboard['tired'] = true;
      tick(root);
      expect(log, ['walk+'], reason: 'rest waits for walk to end');
      c.blackboard['target'] = guard;
      tick(root);
      expect(log, ['walk+', 'walk!', 'fight+']);
      c.blackboard.remove('target');
      tick(root);
      expect(log.skip(3), ['fight!', 'rest+'], reason: 'it no longer holds');
    });

    test('a parallel waits for all, or for the first', () {
      final a = _Probe('a', log), b = _Probe('b', log, BtStatus.running);
      final all = BtParallel()..children = [a, b];
      expect(tick(all), BtStatus.running);
      b.next = BtStatus.failure;
      expect(tick(all), BtStatus.failure);
      expect(log, ['a+', 'a-', 'b+', 'b-'], reason: 'a ran once');

      log.clear();
      b.next = BtStatus.running;
      final first = BtParallel(untilFirst: true)..children = [b, a];
      expect(tick(first), BtStatus.success);
      expect(log, ['b+', 'a+', 'a-', 'b!']);
    });

    test('a random keeps to the weights and tries another on failure', () {
      var often = 0;
      for (var i = 0; i < 1000; i++) {
        final a = _Probe('a', log), b = _Probe('b', log);
        tick(BtRandom(weights: [3])..children = [a, b]);
        if (a.lastStatus != null) often++;
      }
      expect(often, inInclusiveRange(690, 810));
      final root = BtRandom()
        ..children = [
          _Probe('a', log, BtStatus.failure),
          _Probe('b', log, BtStatus.failure),
        ];
      log.clear();
      expect(tick(root), BtStatus.failure);
      expect(log, hasLength(4), reason: 'both were tried');
    });

    test('a utility runs what is worth most, without wavering', () {
      _Probe worth(String name, String key) =>
          _Probe(name, log, BtStatus.running)
            ..decorators = [
              BtScore([Consideration(key)]),
            ];
      final eat = worth('eat', 'hunger'), sleep = worth('sleep', 'tiredness');
      final root = BtUtility(recheck: 0.1)..children = [eat, sleep];
      c.blackboard
        ..['hunger'] = 0.5
        ..['tiredness'] = 0.3;
      tick(root);
      c.blackboard['tiredness'] = 0.55;
      tick(root);
      expect(log, ['eat+'], reason: 'worth more, but by less than the margin');
      c.blackboard['tiredness'] = 0.8;
      tick(root);
      expect(log, ['eat+', 'eat!', 'sleep+']);
      c.blackboard
        ..['hunger'] = 0
        ..['tiredness'] = 0;
      sleep.next = BtStatus.failure;
      expect(tick(root), BtStatus.failure, reason: 'nothing is worth it');
    });

    test('considerations: all are needed, their number does not matter', () {
      final board = c.blackboard
        ..['a'] = 0.5
        ..['health'] = 20;
      const half = Consideration('a');
      expect(Consideration.together(const [half], board), closeTo(0.5, 1e-9));
      expect(
        Consideration.together(const [half, half, half], board),
        greaterThan(0.125),
      );
      expect(
        Consideration.together(const [half, Consideration('none')], board),
        0,
      );
      const flee = Consideration('health', from: 80, to: 10);
      expect(flee.worth(board), closeTo(60 / 70, 1e-9));
      expect(Consideration.fromJson(flee.toJson()).toJson(), flee.toJson());
    });
  });

  group('decorators', () {
    test('compare: every test, and another value to compare with', () {
      bool holds(BtTest test, Object? value) {
        final node = _Probe('x', log)
          ..decorators = [BtCompare('ammo', test: test, value: value)];
        return tick(node) == BtStatus.success;
      }

      expect(holds(BtTest.isNotSet, null), isTrue);
      expect(holds(BtTest.isSet, null), isFalse);
      c.blackboard
        ..['ammo'] = 5
        ..['least'] = 6;
      expect(holds(BtTest.isSet, null), isTrue);
      expect(holds(BtTest.equals, 5), isTrue);
      expect(holds(BtTest.equals, 5.0), isTrue);
      expect(holds(BtTest.notEquals, 5), isFalse);
      expect(holds(BtTest.less, r'$least'), isTrue);
      expect(holds(BtTest.more, r'$least'), isFalse);
      expect(holds(BtTest.more, 'text'), isFalse);
    });

    test('not, always succeed, a time limit, a cooldown', () {
      final not = _Probe('a', log)..decorators = [BtInvert()];
      expect(tick(not), BtStatus.failure);
      final fine = _Probe('a', log, BtStatus.failure)
        ..decorators = [BtAlwaysSucceed()];
      expect(tick(fine), BtStatus.success);

      log.clear();
      final slow = _Probe('slow', log, BtStatus.running)
        ..decorators = [BtTimeLimit(0.25)];
      expect(
        [for (var i = 0; i < 4; i++) tick(slow)],
        [
          BtStatus.running,
          BtStatus.running,
          BtStatus.running,
          BtStatus.failure,
        ],
      );
      expect(log, ['slow+', 'slow!']);

      final now = _Probe('now', log)..decorators = [BtCooldown(0.25)];
      expect(
        [for (var i = 0; i < 4; i++) tick(now)],
        [
          BtStatus.success,
          BtStatus.failure,
          BtStatus.failure,
          BtStatus.success,
        ],
      );
    });

    test('what cuts a node short is for the decorators before it to judge', () {
      final node = BtWait(1e9)
        ..decorators = [BtAlwaysSucceed(), BtTimeLimit(0.5)];
      expect(tick(node), BtStatus.running);
      expect(tick(node, 1), BtStatus.success);
      expect(node.isActive, isFalse);
      final other = BtWait(1e9)
        ..decorators = [BtTimeLimit(0.5), BtAlwaysSucceed()];
      expect(tick(other), BtStatus.running);
      expect(tick(other, 1), BtStatus.failure);
    });

    test('repeat runs it again, once a tick', () {
      final root = _Probe('a', log)..decorators = [BtRepeat(times: 3)];
      expect(tick(root), BtStatus.running);
      expect(tick(root), BtStatus.running);
      expect(tick(root), BtStatus.success);
      expect(log, ['a+', 'a-', 'a+', 'a-', 'a+', 'a-']);

      final until = _Probe('b', log, BtStatus.failure)
        ..decorators = [BtRepeat(untilFailure: true)];
      expect(tick(until), BtStatus.success);
    });

    test('a service goes on beside its node, every so often', () {
      var updates = 0;
      final root = _Probe('a', log, BtStatus.running)
        ..services = [BtDo((_) => updates++)..interval = 0.25];
      for (var i = 0; i < 10; i++) {
        tick(root);
      }
      expect(updates, inInclusiveRange(3, 4));
    });
  });

  group('squads', () {
    test('only so many hold a token; the longest waiting is next', () {
      final squads = world.context.ai.squads;
      final men = [
        for (var i = 0; i < 4; i++)
          world.createEntityWithComponents([SquadComponent(squad: 'red')]),
      ];
      final other = world.createEntityWithComponents([
        SquadComponent(squad: 'blue'),
      ]);
      bool ask(Entity e) => squads.mayTake(world, e, 'attack');
      expect(ask(men[0]), isTrue);
      squads.take(world, men[0], 'attack');
      expect(ask(men[2]), isFalse);
      world.update(_dt);
      expect(ask(men[1]), isFalse);
      expect(ask(other), isTrue, reason: 'another squad has its own');

      squads.giveBack(world, men[0], 'attack', rest: 1);
      expect(ask(men[1]), isFalse, reason: 'men[2] has waited longer');
      expect(ask(men[0]), isFalse, reason: 'it rests');
      expect(ask(men[2]), isTrue);
      squads.take(world, men[2], 'attack');
      world.destroyEntity(men[2]);
      world.update(_dt);
      expect(ask(men[1]), isTrue, reason: 'the dead hold nothing');
    });

    test('attackers in trees take turns', () {
      var most = 0;
      final now = <Entity>{};
      for (var i = 0; i < 6; i++) {
        world.createEntityWithComponents([
          TransformComponent(),
          SquadComponent(squad: 'red'),
          BehaviorTreeComponent.of(
            BtParallel(untilFirst: true)
              ..decorators = [BtToken('attack', most: 2, rest: 0.5)]
              ..children = [
                BtWait(0.3),
                BtAction((run) {
                  now.add(run.entity);
                  return BtStatus.running;
                }),
              ],
          ),
        ]);
      }
      final had = <Entity>{};
      for (var i = 0; i < 180; i++) {
        world.update(_dt);
        final held = world.context.ai.squads.holders(world, 'red', 'attack');
        most = math.max(most, held.length);
        had.addAll(held);
      }
      expect(most, 2);
      expect(had, hasLength(6), reason: 'each had a turn');
    });
  });

  group('moving', () {
    test('goes to a place, then faces another, in 3-D', () {
      final p = guard.getComponent<TransformComponent>()!;
      c
        ..blackboard['post'] = Vector3(4, 0, -3)
        ..blackboard['gate'] = Vector3(4, 0, 9)
        ..root = (BtSequence()
          ..children = [
            BtMoveTo('post', speed: 5, within: 0.1),
            BtFace('gate'),
            BtSet('done', true),
          ]);
      _steps(world, 0.5);
      expect(p.position.length, inInclusiveRange(1.8, 2.6));
      _steps(world, 1.5);
      expect(p.position.distanceTo(Vector3(4, 0, -3)), lessThan(0.15));
      expect(c.blackboard.isOn('done'), isTrue);
      final faces = Vector3.zero();
      AiFacing.directionOf(world, p, faces);
      expect(faces.z, closeTo(1, 0.05));
    });

    test('turns at every step, however seldom it thinks', () {
      final p = guard.getComponent<TransformComponent>()!;
      c
        ..ticksPerSecond = 2
        ..blackboard['gate'] = Vector3(10, 0, 0)
        ..root = BtFace('gate', speed: 2, keep: true);
      _steps(world, 1);
      final before = Vector3.zero(), after = Vector3.zero();
      c.blackboard['gate'] = Vector3(-10, 0, 0);
      _steps(world, 0.6);
      AiFacing.directionOf(world, p, before);
      world.update(_dt);
      AiFacing.directionOf(world, p, after);
      expect(
        math.acos(before.dot(after).clamp(-1, 1)),
        closeTo(2 * _dt, 0.005),
      );
      expect(world.context.ai.straight.isFacing(guard), isTrue);
      c.enabled = false;
      _steps(world, 0.1);
      expect(world.context.ai.straight.isFacing(guard), isFalse);
    });

    test('a tree reads and sets the values of the game', () {
      world.context.variables.set('alarm', true);
      c.root = BtSequence()
        ..children = [BtSet('game.found', r'$game.alarm'), BtSet('mine', 3)];
      _steps(world, 0.1);
      expect(world.context.variables.getRaw('found'), isTrue);
      expect(c.blackboard.names, ['mine']);
      expect(c.blackboard.isOn('game.alarm'), isTrue);
    });

    test('follows what moves, and stops when it is cut short', () {
      final hare = world.createEntityWithComponents([
        TransformComponent(position: Vector3(3, 0, 0)),
      ]);
      c
        ..blackboard['target'] = hare
        ..root = (BtMoveTo('target', speed: 4)
          ..decorators = [BtCompare('target')]);
      final p = guard.getComponent<TransformComponent>()!.position;
      for (var i = 0; i < 60; i++) {
        hare.getComponent<TransformComponent>()!.position.z += 2 * _dt;
        world.update(_dt);
      }
      expect(p.z, greaterThan(0.5));
      world.destroyEntity(hare);
      _steps(world, 0.1);
      final at = Vector3.copy(p);
      _steps(world, 0.5);
      expect(p.distanceTo(at), lessThan(1e-6));
    });

    test('goes by its velocity in 2-D, and says when it cannot get there', () {
      world.sceneMode = SceneMode.twoD;
      final velocity = VelocityComponent();
      guard.addComponent(velocity);
      c
        ..blackboard['post'] = Vector3(300, 0, 0)
        ..root = (BtSequence()
          ..children = [
            BtMoveTo('post', speed: 120, within: 4)..decorators = [BtInvert()],
            BtSet('stuck', true),
          ]);
      _steps(world, 0.5);
      expect(velocity.velocity.x, closeTo(120, 1e-6));
      // Nothing applies the velocity: as if a wall held it.
      _steps(world, 2);
      expect(c.blackboard.isOn('stuck'), isTrue);
    });

    test("a kit's mover is asked first", () {
      final mover = _Beam();
      world.context.ai.movers.add(mover);
      c
        ..blackboard['post'] = Vector3(4, 0, -3)
        ..root = BtMoveTo('post');
      _steps(world, 0.1);
      expect(guard.getComponent<TransformComponent>()!.position.x, 4);
    });
  });

  group('senses', () {
    late Entity hero;
    late SensesComponent s;
    var blocked = false;

    setUp(() {
      blocked = false;
      world.getSystem<SensesSystem>()!.sight = (_, _, _, _, _) => !blocked;
      // It looks along -Z.
      hero = world.createEntityWithComponents([
        TransformComponent(position: Vector3(0, 0, -10)),
        TagComponent('player'),
      ]);
      guard.addComponent(s = SensesComponent());
      c.root = BtWait(1e9);
    });

    test('notices what is in front, and its tree knows', () {
      final told = <AiNoticedEvent>[];
      world.events.on<AiNoticedEvent>(told.add);
      _steps(world, 0.2);
      expect(c.blackboard.has('target'), isFalse, reason: 'not at once');
      _steps(world, 1);
      expect(c.blackboard['target'], same(hero));
      expect(c.blackboard.isOn('targetSeen'), isTrue);
      expect(told.single.lost, isFalse);
    });

    test('not behind it, too far, nor behind a wall', () {
      final p = hero.getComponent<TransformComponent>()!.position;
      p.z = 10;
      _steps(world, 2);
      expect(s.target, isNull);
      p.z = -40;
      _steps(world, 2);
      expect(s.target, isNull);
      p.z = -10;
      blocked = true;
      _steps(world, 2);
      expect(s.target, isNull);
    });

    test('what is close it notices all round', () {
      hero.getComponent<TransformComponent>()!.position.z = 3;
      _steps(world, 2);
      expect(s.target, isNull, reason: 'behind it');
      s.closeRange = 5;
      _steps(world, 1);
      expect(s.target?.target, same(hero));
    });

    test('forgets the dead, and does not look for them', () {
      final health = HealthComponent(maxHealth: 10);
      hero.addComponent(health);
      _steps(world, 1.5);
      expect(c.blackboard['target'], same(hero));
      health.damage(10);
      _steps(world, 0.3);
      expect(c.blackboard.has('target'), isFalse);
      _steps(world, 2);
      expect(s.percepts, isEmpty);
      health.reset();
      _steps(world, 1.5);
      expect(c.blackboard['target'], same(hero));
    });

    test('a noise from what it knows of only tells where that is now', () {
      _steps(world, 1.5);
      blocked = true;
      _steps(world, 0.5);
      world.events.fire(AiNoiseEvent(Vector3(8, 0, 0), reach: 20, by: hero));
      _steps(world, 0.5);
      expect(s.noiseAt, isNull);
      expect(c.blackboard.has('noiseAt'), isFalse);
      expect(c.blackboard.place('targetAt')!.x, 8);
    });

    test('remembers it a while, and where', () {
      s.memory = 2;
      _steps(world, 1.5);
      blocked = true;
      final p = hero.getComponent<TransformComponent>()!.position;
      p.x = 50;
      _steps(world, 1);
      expect(c.blackboard['target'], same(hero));
      expect(c.blackboard.isOn('targetSeen'), isFalse);
      expect(c.blackboard.place('targetAt')!.x, 0, reason: 'where it was');
      _steps(world, 2);
      expect(c.blackboard.has('target'), isFalse);
    });

    test('hears a noise within reach, not its own', () {
      world.events.fire(AiNoiseEvent(Vector3(0, 0, 30), reach: 20));
      world.update(_dt);
      world.update(_dt);
      expect(s.noiseAt, isNull);
      world.events
        ..fire(AiNoiseEvent(Vector3(5, 0, 0), reach: 20, by: guard))
        ..fire(AiNoiseEvent(Vector3(0, 0, 15), reach: 20));
      world.update(_dt);
      expect(s.noiseAt!.z, 15);
      expect(c.blackboard.place('noiseAt')!.z, 15);
    });

    test('tells its squad', () {
      guard.addComponent(SquadComponent(squad: 'red'));
      final mate = world.createEntityWithComponents([
        // It looks the other way.
        TransformComponent(
          position: Vector3(5, 0, 0),
          euler: Vector3(0, math.pi, 0),
        ),
        SquadComponent(squad: 'red'),
        SensesComponent(),
      ]);
      _steps(world, 1.5);
      expect(mate.getComponent<SensesComponent>()!.target?.target, same(hero));
    });

    test('a crowd shares the rays of a step, and each gets to look', () {
      final senses = world.getSystem<SensesSystem>()!..raysPerStep = 10;
      final crowd = [
        for (var i = 0; i < 200; i++)
          world.createEntityWithComponents([
            TransformComponent(position: Vector3(i * 0.01, 0, 0)),
            SensesComponent(noticeTime: 0),
          ]),
      ];
      var most = 0;
      for (var i = 0; i < 60; i++) {
        world.update(_dt);
        most = math.max(most, senses.raysUsed);
      }
      expect(most, lessThanOrEqualTo(10));
      expect(
        crowd.where((e) => e.getComponent<SensesComponent>()!.target == null),
        isEmpty,
      );
    });
  });

  group('trees from files', () {
    const file = BehaviorTreeFile(
      root: 'n1',
      values: [
        BehaviorValue('ammo', value: 30),
        BehaviorValue('post', value: [1, 0, 2]),
      ],
      nodes: [
        BehaviorNodeData(id: 'n1', type: 'selector', children: ['n2', 'n3']),
        BehaviorNodeData(
          id: 'n2',
          type: 'shoot',
          params: {'burst': 5},
          decorators: [
            BehaviorPartData('compare', params: {'key': 'target'}),
          ],
        ),
        BehaviorNodeData(id: 'n3', type: 'wait', params: {'seconds': 100}),
      ],
    );
    late AiLibrary ai;
    late int shots;

    setUp(() {
      ai = world.context.ai;
      shots = 0;
      ai.nodes.task(
        'shoot',
        (run, params) {
          shots += params.whole('burst') * params.whole('barrels');
          return BtStatus.success;
        },
        params: const [
          BtParam('burst', FieldTypes.integer, defaultValue: 3),
          BtParam('barrels', FieldTypes.integer, defaultValue: 2),
        ],
      );
      ai.trees.loader = (path) async =>
          path == 'guard.bt.json' ? file : throw StateError('no $path');
      c.treePath = 'guard.bt.json';
    });

    test(
      'a tree is read, runs the game\'s nodes, starts with its values',
      () async {
        c.values = {'ammo': 7};
        world.update(_dt);
        await pumpEventQueue();
        _steps(world, 0.1);
        expect(c.root!.id, 'n1');
        expect(c.root!.isActive, isTrue);
        expect(c.blackboard['ammo'], 7, reason: "its own over the tree's");
        expect(c.blackboard.place('post')!.z, 2);
        c.blackboard['target'] = guard;
        c.restart();
        _steps(world, 0.05);
        expect(shots, greaterThan(0));
        expect(shots % 10, 0, reason: '5 as the file says, 2 by default');
      },
    );

    test('another tree put at its path starts over with it', () async {
      world.update(_dt);
      await pumpEventQueue();
      _steps(world, 0.1);
      final before = c.root;
      ai.trees.put('guard.bt.json', file.copyWith(root: 'n3'));
      _steps(world, 0.1);
      expect(before!.isActive, isFalse, reason: 'cut short');
      expect(c.root!.id, 'n3');
    });

    test('one that is not there does nothing; an unknown node fails', () async {
      c.treePath = 'none.bt.json';
      world.update(_dt);
      await pumpEventQueue();
      _steps(world, 0.1);
      expect(c.root, isNull);
      expect(ai.trees.hasFailed('none.bt.json'), isTrue);

      final odd = ai.trees.build(
        const BehaviorTreeFile(
          root: 'a',
          nodes: [BehaviorNodeData(id: 'a', type: 'fly')],
        ),
      );
      expect(tick(odd!), BtStatus.failure);
    });

    test('a tree runs another, on the same blackboard', () async {
      ai.trees.loader = (path) async => BehaviorTreeFile(
        root: 'a',
        nodes: [
          if (path == 'guard.bt.json')
            const BehaviorNodeData(
              id: 'a',
              type: 'subtree',
              params: {'path': 'part.bt.json'},
            )
          else
            const BehaviorNodeData(
              id: 'a',
              type: 'set',
              params: {'key': 'inside', 'value': 1},
            ),
        ],
      );
      for (var i = 0; i < 5; i++) {
        _steps(world, 0.05);
        await pumpEventQueue();
      }
      expect(c.blackboard['inside'], 1);
    });

    test('says what is wrong with one, kinds no one made too', () {
      expect(ai.trees.validate(file), isEmpty);
      final wrong = ai.trees.validate(
        const BehaviorTreeFile(
          root: 'a',
          nodes: [
            BehaviorNodeData(id: 'a', type: 'wait', children: ['b']),
            BehaviorNodeData(id: 'b', type: 'fly'),
            BehaviorNodeData(
              id: 'c',
              type: 'log',
              decorators: [BehaviorPartData('measure')],
            ),
          ],
        ),
      );
      expect(wrong, hasLength(3));
      expect(wrong.join(), allOf(contains('fly'), contains('a task')));
    });

    test('every kind can be made from nothing but its defaults', () {
      for (final type in ai.nodes.all) {
        final p = BtParams(const {}, type.params);
        final made = switch (type.kind) {
          BtKind.composite || BtKind.task => type.node?.call(p),
          BtKind.decorator => type.decorator?.call(p),
          BtKind.service => type.service?.call(p),
        };
        expect(made, isNotNull, reason: type.type);
        expect(type.label, isNotEmpty);
      }
    });
  });

  test('far from the camera it thinks less often', () {
    var near = 0, far = 0;
    world.getSystem<BehaviorTreeSystem>()!.focus = Vector3.zero;
    guard.getComponent<BehaviorTreeComponent>()!
      ..ticksPerSecond = 10
      ..root = BtAction((_) {
        near++;
        return BtStatus.success;
      });
    world.createEntityWithComponents([
      TransformComponent(position: Vector3(0, 0, -500)),
      BehaviorTreeComponent.of(
        BtAction((_) {
          far++;
          return BtStatus.success;
        }),
      ),
    ]);
    _steps(world, 5);
    expect(near, inInclusiveRange(49, 51));
    expect(far, inInclusiveRange(4, 6));
  });

  test('a saved game keeps what it knows', () {
    guard.addComponent(SaveIdComponent(id: 'guard'));
    final hero = world.createEntityWithComponents([
      TransformComponent(),
      SaveIdComponent(id: 'hero'),
    ]);
    c.root = BtWait(100);
    c.blackboard
      ..['ammo'] = 12
      ..['target'] = hero
      ..['targetAt'] = Vector3(1, 2, 3);
    _steps(world, 0.1);
    final system = world.getSystem<BehaviorTreeSystem>()!;
    final saved = system.saveState();
    c.blackboard
      ..clear()
      ..['other'] = 1;
    system.restoreState(saved);
    expect(c.blackboard['ammo'], 12);
    expect(c.blackboard['target'], same(hero));
    expect(c.blackboard.place('targetAt'), Vector3(1, 2, 3));
    expect(c.blackboard.has('other'), isFalse);
  });
}

/// Is there at once.
class _Beam extends AiMover {
  @override
  bool moves(World world, Entity entity) => true;

  @override
  void moveTo(
    World world,
    Entity entity,
    Vector3 to, {
    double? speed,
    double within = 0.5,
  }) => entity.getComponent<TransformComponent>()!.position.setFrom(to);

  @override
  void stop(World world, Entity entity) {}

  @override
  AiMoveState stateOf(World world, Entity entity) => AiMoveState.arrived;

  @override
  Vector3? randomPlace(
    World world,
    Vector3 centre,
    double radius,
    math.Random random,
  ) => centre;
}
