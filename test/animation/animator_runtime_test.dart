// The animator's runtime, stepped without a world, as an editor's preview
// steps it: entries and triggers, exit times, sub-machines and their exits,
// conduits, aliases, interruption, offsets, drivers, events and windows,
// layers.
import 'dart:math' show Random;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

// Steps of an eighth of a second add up exactly.
const _dt = 0.125;

const _clips = AnimatorClipLengths(
  {'a': 1, 'b': 1, 'c': 1, 'd': 1, 'idle': 1, 'run': 0.5, 'walk': 1},
  notLooping: {'jump', 'hurt'},
);

AnimatorParameter _bool(String name) =>
    AnimatorParameter(name: name, type: AnimatorParameterType.bool);
AnimatorParameter _trigger(String name) =>
    AnimatorParameter(name: name, type: AnimatorParameterType.trigger);
AnimatorCondition _is(String p, [bool value = true]) =>
    AnimatorCondition(parameter: p, value: value);

extension on AnimatorRuntime {
  AnimatorOutput go(
    Map<String, Object> p, {
    AnimatorClips clips = _clips,
    double dt = _dt,
    Map<String, double> weights = const {},
  }) => step(p, dt, clips: clips, layerWeights: weights);

  String at(Map<String, Object> p, {AnimatorClips clips = _clips}) =>
      go(p, clips: clips).base.path;
}

AnimatorRuntime _run(AnimatorGraph g) => AnimatorRuntime(g, random: Random(7));

void main() {
  test('it starts in the entry, takes a transition the step after, and a '
      'trigger it took is switched off', () {
    final r = _run(
      AnimatorGraph(
        parameters: [
          const AnimatorParameter(name: 'speed'),
          _trigger('jump'),
        ],
        entry: 'idle',
        states: const [
          AnimatorState(name: 'idle'),
          AnimatorState(name: 'run'),
          AnimatorState(name: 'jump'),
        ],
        transitions: [
          const AnimatorTransition(
            from: 'idle',
            to: 'run',
            conditions: [
              AnimatorCondition(
                parameter: 'speed',
                op: AnimatorOp.greater,
                value: 1,
              ),
            ],
          ),
          AnimatorTransition(from: '*', to: 'jump', conditions: [_is('jump')]),
        ],
      ),
    );
    final p = <String, Object>{'speed': 2.0, 'jump': false};
    final first = r.go(p);
    expect((first.base.path, first.base.entered), ('idle', true));
    expect(r.at(p), 'run', reason: 'tried from the second step');
    p['jump'] = true;
    expect(r.at(p), 'jump');
    expect(p['jump'], false);
  });

  group('exit time', () {
    AnimatorGraph graph({bool everyLoop = false}) => AnimatorGraph(
      parameters: [_bool('go')],
      states: const [
        AnimatorState(name: 'a'),
        AnimatorState(name: 'b'),
      ],
      transitions: [
        AnimatorTransition(
          from: 'a',
          to: 'b',
          hasExitTime: true,
          exitTime: 0.5,
          exitEveryLoop: everyLoop,
          conditions: [_is('go')],
        ),
      ],
    );

    int stepsUntilB(AnimatorRuntime r, Map<String, Object> p) {
      for (var i = 1; i <= 40; i++) {
        if (r.at(p) == 'b') return i;
      }
      return -1;
    }

    test('is reached once and held, by default', () {
      final r = _run(graph());
      final p = <String, Object>{'go': false};
      for (var i = 0; i < 7; i++) {
        r.go(p); // entry, then 0.75 through
      }
      p['go'] = true;
      expect(stepsUntilB(r, p), 1);
    });

    test('with exitEveryLoop, waits for the next pass to reach it', () {
      final r = _run(graph(everyLoop: true));
      final p = <String, Object>{'go': false};
      for (var i = 0; i < 7; i++) {
        r.go(p);
      }
      p['go'] = true;
      // From 0.75: 1.5 is reached 6 steps on.
      expect(stepsUntilB(r, p), 6);
    });

    test('a clip that does not loop counts as reached once it has ended', () {
      final r = _run(
        const AnimatorGraph(
          states: [
            AnimatorState(name: 'jump'),
            AnimatorState(name: 'idle'),
          ],
          transitions: [
            AnimatorTransition(
              from: 'jump',
              to: 'idle',
              hasExitTime: true,
              exitTime: 5,
            ),
          ],
        ),
      );
      const clips = AnimatorClipLengths({'jump': 1}, notLooping: {'jump'});
      final p = <String, Object>{};
      for (var i = 0; i < 8; i++) {
        expect(r.at(p, clips: clips), 'jump');
      }
      expect(r.at(p, clips: clips), 'idle');
    });

    test('is never reached while the clip\'s length is not known; a '
        'condition alone still fires', () {
      final r = _run(
        AnimatorGraph(
          parameters: [_bool('go')],
          states: const [
            AnimatorState(name: 'mystery'),
            AnimatorState(name: 'b'),
            AnimatorState(name: 'c'),
          ],
          transitions: [
            const AnimatorTransition(
              from: 'mystery',
              to: 'b',
              hasExitTime: true,
            ),
            AnimatorTransition(
              from: 'mystery',
              to: 'c',
              conditions: [_is('go')],
            ),
          ],
        ),
      );
      final p = <String, Object>{'go': false};
      for (var i = 0; i < 50; i++) {
        expect(r.at(p), 'mystery');
      }
      p['go'] = true;
      expect(r.at(p), 'c');
    });

    test('played backwards, its passes still count up', () {
      final r = _run(
        const AnimatorGraph(states: [AnimatorState(name: 'a', speed: -1)]),
      );
      r.go({});
      for (var i = 0; i < 4; i++) {
        r.go({});
      }
      expect(r.output.base.progress, 0.5);
    });
  });

  group('sub-machines', () {
    final graph = AnimatorGraph(
      parameters: [_bool('fast'), _bool('stop'), _bool('airborne')],
      entry: 'Locomotion',
      machines: [
        AnimatorMachine(
          name: 'Locomotion',
          entry: 'idle',
          entryTransitions: [
            AnimatorEntryTransition(to: 'run', conditions: [_is('fast')]),
          ],
          states: const [
            AnimatorState(name: 'idle'),
            AnimatorState(name: 'run'),
          ],
          transitions: [
            AnimatorTransition(
              from: 'run',
              toExit: true,
              conditions: [_is('stop')],
            ),
          ],
        ),
      ],
      states: const [AnimatorState(name: 'air')],
      transitions: [
        AnimatorTransition(
          from: 'Locomotion',
          to: 'air',
          conditions: [_is('airborne')],
        ),
        AnimatorTransition(
          from: 'air',
          to: 'Locomotion',
          conditions: [_is('airborne', false)],
        ),
      ],
    );

    test('a machine starts by its entry transitions, else its entry', () {
      expect(graph.validate(), isEmpty);
      expect(_run(graph).at({'fast': false}), 'Locomotion/idle');
      expect(_run(graph).at({'fast': true}), 'Locomotion/run');
    });

    test('its exit goes on by the parent\'s transitions from it, else the '
        'parent\'s entry', () {
      final r = _run(graph);
      final p = <String, Object>{
        'fast': true,
        'stop': false,
        'airborne': false,
      };
      expect(r.at(p), 'Locomotion/run');
      p
        ..['stop'] = true
        ..['airborne'] = true;
      expect(r.at(p), 'air');

      final again = _run(graph);
      p
        ..['stop'] = false
        ..['airborne'] = false;
      expect(again.at(p), 'Locomotion/run');
      p
        ..['stop'] = true
        ..['fast'] = false;
      expect(again.at(p), 'Locomotion/idle', reason: "the parent's entry");
    });
  });

  test('a conduit is passed through when a way out holds, and the way '
      'out sets the crossfade', () {
    final r = _run(
      AnimatorGraph(
        parameters: [_bool('go'), _bool('fast'), _bool('slow')],
        entry: 'idle',
        states: const [
          AnimatorState(name: 'idle'),
          AnimatorState(name: 'run'),
          AnimatorState(name: 'walk'),
        ],
        conduits: const [AnimatorConduit(name: 'pick')],
        transitions: [
          AnimatorTransition(from: 'idle', to: 'pick', conditions: [_is('go')]),
          AnimatorTransition(
            from: 'pick',
            to: 'run',
            duration: 0.25,
            conditions: [_is('fast')],
          ),
          AnimatorTransition(
            from: 'pick',
            to: 'walk',
            conditions: [_is('slow')],
          ),
        ],
      ),
    );
    final p = <String, Object>{'go': true, 'fast': false, 'slow': false};
    expect(r.at(p), 'idle');
    expect(r.at(p), 'idle', reason: 'no way out of the conduit holds');
    p['fast'] = true;
    final out = r.go(p).base;
    expect((out.path, out.fadeSeconds), ('run', 0.25));
  });

  group('Any State and aliases', () {
    test('an alias stands for the states it names', () {
      final r = _run(
        AnimatorGraph(
          parameters: [_trigger('hit')],
          states: const [
            AnimatorState(name: 'idle'),
            AnimatorState(name: 'run'),
            AnimatorState(name: 'jump'),
            AnimatorState(name: 'hurt'),
          ],
          aliases: const [
            AnimatorAlias(name: 'ground', states: ['idle', 'run']),
          ],
          transitions: [
            AnimatorTransition(
              from: 'ground',
              to: 'hurt',
              conditions: [_is('hit')],
            ),
          ],
        ),
      );
      final p = <String, Object>{'hit': false};
      r
        ..go(p)
        ..jumpTo('jump');
      expect(r.at(p), 'jump');
      p['hit'] = true;
      expect(r.at(p), 'jump', reason: 'not one the alias names');
      expect(p['hit'], true, reason: 'not taken, so not spent');
      r.jumpTo('run');
      expect(r.at(p), 'run');
      expect(r.at(p), 'hurt');
    });

    test('they never enter the state they are in again, unless told', () {
      AnimatorRuntime calm({bool self = false}) => _run(
        AnimatorGraph(
          parameters: [_bool('calm')],
          states: const [AnimatorState(name: 'idle')],
          transitions: [
            AnimatorTransition(
              from: '*',
              to: 'idle',
              canTransitionToSelf: self,
              conditions: [_is('calm')],
            ),
          ],
        ),
      );
      final p = <String, Object>{'calm': true};
      final stays = calm()..go(p);
      expect(stays.go(p).base.entered, isFalse);
      final restarts = calm(self: true)..go(p);
      expect(restarts.go(p).base.entered, isTrue);
    });
  });

  group('interruption', () {
    AnimatorRuntime fading(
      AnimatorInterruption setting, {
      bool ordered = true,
      int dPriority = 0,
    }) => _run(
      AnimatorGraph(
        parameters: [_bool('go'), _bool('x'), _bool('y')],
        states: const [
          AnimatorState(name: 'a'),
          AnimatorState(name: 'b'),
          AnimatorState(name: 'c'),
          AnimatorState(name: 'd'),
        ],
        transitions: [
          AnimatorTransition(
            from: 'a',
            to: 'b',
            duration: 1,
            interruption: setting,
            orderedInterruption: ordered,
            conditions: [_is('go')],
          ),
          AnimatorTransition(from: 'b', to: 'c', conditions: [_is('x')]),
          AnimatorTransition(
            from: 'a',
            to: 'd',
            priority: dPriority,
            conditions: [_is('y')],
          ),
        ],
      ),
    );

    Map<String, Object> intoB(AnimatorRuntime r) {
      final p = <String, Object>{'go': false, 'x': false, 'y': false};
      r.go(p);
      p['go'] = true;
      final out = r.go(p).base;
      expect((out.path, out.fadeSeconds), ('b', 1.0));
      p['go'] = false;
      return p;
    }

    test('by default the new state\'s transitions cut a crossfade in', () {
      final r = fading(AnimatorInterruption.legacy);
      final p = intoB(r)..['x'] = true;
      final out = r.go(p).base;
      expect((out.path, out.interrupted), ('c', true));
    });

    test('none lets the crossfade play out first', () {
      final r = fading(AnimatorInterruption.none);
      final p = intoB(r)..['x'] = true;
      for (var i = 0; i < 7; i++) {
        expect(r.at(p), 'b');
      }
      final out = r.go(p).base;
      expect((out.path, out.interrupted), ('c', false));
    });

    test('current lets the old state\'s transitions cut in, and not the '
        'new one\'s', () {
      final r = fading(AnimatorInterruption.current, ordered: false);
      final p = intoB(r)..['x'] = true;
      expect(r.at(p), 'b');
      p['y'] = true;
      expect(r.at(p), 'd');
    });

    test('ordered, only the old state\'s transitions tried before it', () {
      final later = fading(AnimatorInterruption.current);
      final p = intoB(later)..['y'] = true;
      expect(later.at(p), 'b', reason: 'a → d is tried after a → b');
      final sooner = fading(AnimatorInterruption.current, dPriority: 1);
      final q = intoB(sooner)..['y'] = true;
      expect(sooner.at(q), 'd');
    });
  });

  test('a duration can be a share of the clip left; an offset or a cycle '
      'offset starts the state partway', () {
    final r = _run(
      AnimatorGraph(
        parameters: [
          _bool('go'),
          _bool('again'),
          const AnimatorParameter(name: 'foot'),
        ],
        entry: 'run',
        states: const [
          AnimatorState(name: 'run'),
          AnimatorState(name: 'walk'),
          AnimatorState(name: 'idle', cycleOffsetParam: 'foot'),
        ],
        transitions: [
          AnimatorTransition(
            from: 'run',
            to: 'walk',
            duration: 0.5,
            durationMode: AnimatorDurationMode.normalized,
            offset: 0.25,
            conditions: [_is('go')],
          ),
          AnimatorTransition(
            from: 'walk',
            to: 'idle',
            conditions: [_is('again')],
          ),
        ],
      ),
    );
    final p = <String, Object>{'go': true, 'again': false, 'foot': 0.75};
    r.go(p);
    final walk = r.go(p).base;
    expect(walk.path, 'walk');
    expect(walk.fadeSeconds, 0.25, reason: 'half of a 0.5 s run');
    expect((walk.startAt, walk.progress), (0.25, 0.25));
    p['again'] = true;
    final idle = r.go(p).base;
    expect((idle.path, idle.startAt), ('idle', 0.75));
  });

  test('drivers write parameters as a state is entered and left', () {
    final r = _run(
      AnimatorGraph(
        parameters: [
          const AnimatorParameter(
            name: 'count',
            type: AnimatorParameterType.int,
          ),
          _bool('left'),
          _bool('go'),
          _bool('back'),
        ],
        states: const [
          AnimatorState(
            name: 'a',
            drivers: [
              AnimatorDriver(
                parameter: 'count',
                op: AnimatorDriverOp.add,
                value: 1,
              ),
              AnimatorDriver(
                parameter: 'left',
                value: true,
                when: AnimatorDriverWhen.exit,
              ),
            ],
          ),
          AnimatorState(name: 'b'),
        ],
        transitions: [
          AnimatorTransition(from: 'a', to: 'b', conditions: [_is('go')]),
          AnimatorTransition(from: 'b', to: 'a', conditions: [_is('back')]),
        ],
      ),
    );
    final p = <String, Object>{
      'count': 0,
      'left': false,
      'go': false,
      'back': false,
    };
    r.go(p);
    expect((p['count'], p['left']), (1, false));
    p['go'] = true;
    r.go(p);
    expect(p['left'], true);
    p
      ..['go'] = false
      ..['back'] = true;
    r.go(p);
    expect(p['count'], 2);
  });

  test('events are sent on every pass, the start\'s on entering; windows '
      'are open in their stretch', () {
    final r = _run(
      const AnimatorGraph(
        states: [
          AnimatorState(
            name: 'idle',
            events: [
              AnimatorEvent(name: 'start'),
              AnimatorEvent(name: 'mid', at: 0.5, signal: true),
            ],
            windows: [AnimatorWindow(name: 'hit', from: 0.25, to: 0.75)],
          ),
        ],
      ),
    );
    List<String> sent(AnimatorOutput o) => [for (final e in o.events) e.name];
    final first = r.go({});
    expect(sent(first), ['start']);
    expect(first.isWindowOpen('hit'), isFalse);
    final log = <(int, String, bool)>[];
    for (var i = 1; i <= 8; i++) {
      final o = r.go({});
      log.add((i, sent(o).join(','), o.isWindowOpen('hit')));
    }
    expect(log, [
      (1, '', false),
      (2, '', true),
      (3, '', true),
      (4, 'mid', true),
      (5, '', true),
      (6, '', false),
      (7, '', false),
      (8, 'start', false),
    ]);
    expect(r.go({}).events, isEmpty);
  });

  group('layers', () {
    final graph = AnimatorGraph(
      parameters: [
        _trigger('attack'),
        const AnimatorParameter(name: 'aim'),
      ],
      states: const [
        AnimatorState(name: 'idle'),
        AnimatorState(name: 'ouch'),
      ],
      transitions: [
        AnimatorTransition(
          from: 'idle',
          to: 'ouch',
          conditions: [_is('attack')],
        ),
      ],
      layers: [
        AnimatorLayer(
          name: 'Upper',
          weightParam: 'aim',
          machine: AnimatorMachine(
            entry: 'none',
            states: const [
              AnimatorState(name: 'none', empty: true),
              AnimatorState(name: 'strike', tags: ['attacking']),
            ],
            transitions: [
              AnimatorTransition(
                from: 'none',
                to: 'strike',
                conditions: [_is('attack')],
              ),
            ],
          ),
        ),
        const AnimatorLayer(
          name: 'Face',
          weight: 0.25,
          machine: AnimatorMachine(states: [AnimatorState(name: 'blink')]),
        ),
      ],
    );

    test('each runs its own machine; a trigger both test is spent by '
        'both', () {
      expect(graph.validate(), isEmpty);
      final r = _run(graph);
      final p = <String, Object>{'attack': false, 'aim': 0.6};
      final start = r.go(p);
      expect([for (final l in start.layers) l.path], ['idle', 'none', 'blink']);
      expect(start.layers[1].isEmpty, isTrue, reason: 'an empty state');
      p['attack'] = true;
      final hit = r.go(p);
      expect([for (final l in hit.layers) l.path], ['ouch', 'strike', 'blink']);
      expect(p['attack'], false);
      expect(hit.hasTag('attacking'), isTrue);
    });

    test('weights: the base is whole; the others their weight, a '
        'parameter, or the game\'s own', () {
      final r = _run(graph);
      final p = <String, Object>{'attack': false, 'aim': 0.6};
      final o = r.go(p);
      expect([for (final l in o.layers) l.weight], [1.0, 0.6, 0.25]);
      p['aim'] = 3.0;
      final w = r.go(p, weights: {'Face': 1, 'Base Layer': 0});
      expect([for (final l in w.layers) l.weight], [1.0, 1.0, 1.0]);
    });
  });

  test('jumpTo puts a layer in a state at the next step; restart starts '
      'over from the entry', () {
    final r = _run(
      const AnimatorGraph(
        states: [
          AnimatorState(name: 'a'),
          AnimatorState(name: 'b'),
        ],
      ),
    );
    expect(r.at({}), 'a');
    expect(r.jumpTo('nowhere'), isFalse);
    expect(r.jumpTo('b'), isTrue);
    final jumped = r.go({}).base;
    expect((jumped.path, jumped.entered, jumped.fadeSeconds), ('b', true, 0.0));
    r.restart();
    expect(r.at({}), 'a');
  });

  test('a speed parameter scales the state\'s speed, and is noticed '
      'changing', () {
    final r = _run(
      const AnimatorGraph(
        parameters: [AnimatorParameter(name: 'pace')],
        states: [AnimatorState(name: 'run', speedParam: 'pace')],
      ),
    );
    final p = <String, Object>{'pace': 2.0};
    r.go(p);
    final o = r.go(p).base;
    expect((o.speed, o.progress), (2.0, 0.5), reason: '0.125 s × 2 of 0.5 s');
    expect(o.speedChanged, isFalse);
    p['pace'] = 1.0;
    expect(r.go(p).base.speedChanged, isTrue);
  });

  test('a blend\'s cycle keeps a stride at any speed, as the 3-D player '
      'counts it', () {
    // The same walk the 3-D upkeep test plays: 2 m a cycle, slowed to 0.6.
    const tree = AnimatorBlendTree(
      parameter: 'speed',
      motions: [
        AnimatorBlendMotion(clip: 'bend', threshold: 1.2, speed: 0.6),
        AnimatorBlendMotion(clip: 'bend', threshold: 2),
      ],
    );
    for (final speed in [1.2, 1.4, 1.6, 1.8, 2.0]) {
      final cycle = animationCycleOf(
        tree.leaves((_) => speed, all: true),
        (_) => 1,
      );
      expect(speed * cycle!, closeTo(2, 1e-9), reason: '$speed m/s');
    }
  });
}
