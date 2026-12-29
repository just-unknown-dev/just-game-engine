// Who is there, what they tell each other, and the time they share.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const step = 1 / 60;

void go(List<NetSession> sessions, double seconds) {
  for (var i = 0; i < seconds * 60; i++) {
    for (final s in sessions) {
      s.update(step);
    }
  }
}

Future<NetSession> hosting(NetTransport transport, {int max = 8}) =>
    NetSession.host(transport, game: 'g', name: 'Ana', maxPlayers: max);

Future<NetSession> joining(
  NetTransport transport, {
  String name = 'Bo',
  int version = 1,
}) => NetSession.join(
  transport,
  game: 'g',
  version: version,
  name: name,
  wait: false,
);

void main() {
  test('players come, talk and go', () async {
    final network = NetMemory();
    final host = await hosting(network.host);
    final joined = <String>[], left = <String>[];
    host
      ..onJoined = ((p) => joined.add(p.name))
      ..onLeft = ((p) => left.add(p.name));
    final bo = await joining(network.join());
    expect(bo.state, NetState.joining);
    go([host, bo], 0.1);
    final cy = await joining(network.join(), name: '  Cy\n ');
    go([host, bo, cy], 0.1);
    expect(joined, ['Bo', 'Cy']);
    for (final s in [host, bo, cy]) {
      expect(
        [for (final p in s.players) '$p'],
        ['Ana (0)', 'Bo (1)', 'Cy (2)'],
      );
    }
    expect([host.me, bo.me, cy.me], [0, 1, 2]);

    final heard = <String>[];
    for (final s in [host, bo, cy]) {
      s.on('say', (m) => heard.add('${s.me}<${m.from}: ${m.data.text()}'));
    }
    bo.send('say', (w) => w.text('hi'));
    go([host, bo, cy], 0.1);
    expect(heard, ['0<1: hi']);
    heard.clear();
    host
      ..send('say', (w) => w.text('all'))
      ..send('say', (w) => w.text('you'), 2);
    go([host, bo, cy], 0.1);
    expect(heard, unorderedEquals(['1<0: all', '2<0: all', '2<0: you']));

    // One who is sent away is told so; one who leaves is seen to.
    host.kick(2);
    go([host, bo, cy], 0.1);
    expect(cy.problem, NetProblem.refused);
    expect([for (final p in bo.players) p.name], ['Ana', 'Bo']);
    await bo.leave();
    go([host], 0.1);
    expect(left, ['Cy', 'Bo']);
    expect(host.players.length, 1);
  });

  test('a message before anyone listened is heard after', () async {
    final network = NetMemory();
    final host = await hosting(network.host);
    host.onJoined = (p) => host.send('level', (w) => w.uint(7), p.id);
    final bo = await joining(network.join());
    go([host, bo], 0.1);
    var level = 0;
    bo.on('level', (m) => level = m.data.uint());
    expect(level, 7);
  });

  test('a full game and another version say no', () async {
    final network = NetMemory();
    final host = await hosting(network.host, max: 2);
    final old = await joining(network.join(), version: 2);
    final bo = await joining(network.join());
    go([host, old, bo], 0.1);
    final cy = await joining(network.join());
    go([host, old, bo, cy], 0.1);
    expect(old.problem, NetProblem.otherVersion);
    expect(bo.state, NetState.on);
    expect(cy.problem, NetProblem.full);
    expect(host.players.length, 2);
  });

  test('the host leaves, or is not heard of, and it is over', () async {
    final network = NetMemory();
    final host = await hosting(network.host);
    final bo = await joining(network.join());
    final cy = await joining(network.join());
    go([host, bo, cy], 0.1);
    go([host, bo], NetSession.silence + 1);
    expect(host.players.length, 2, reason: 'Cy said nothing for too long');
    go([bo], NetSession.silence - 1);
    expect(bo.state, NetState.on);
    go([bo], 2);
    expect(bo.problem, NetProblem.lost);

    final dee = await joining(network.join());
    go([host, dee], 0.1);
    expect(dee.state, NetState.on);
    await host.leave();
    go([dee], 0.1);
    expect(dee.problem, NetProblem.lost);
  });

  test('nonsense from a player sends it away and nothing else', () async {
    final network = NetMemory();
    final host = await hosting(network.host);
    final bo = await joining(network.join());
    final end = network.join();
    final cy = await joining(end);
    go([host, bo, cy], 0.1);
    end.send(0, Uint8List.fromList([250, 1, 2]));
    go([host, bo], 0.1);
    expect([for (final p in host.players) p.id], [0, 1]);
    expect(bo.players.length, 2);
  });

  test('the time and the ping are known over a slow line', () async {
    final network = NetMemory();
    final host = await hosting(network.host);
    go([host], 5);
    final bo = await joining(
      NetTrouble(network.join(), delay: 0.1, jitter: 0.02, loss: 0.1),
    );
    go([host, bo], 20);
    expect(bo.state, NetState.on);
    expect(host.time - bo.time, inInclusiveRange(0.05, 0.17));
    expect(bo.player(0)!.ping, closeTo(0.22, 0.08));
    expect(host.player(1)!.ping, closeTo(0.22, 0.08));
  });

  test('what is reliable all comes, in order, over a bad line', () async {
    final network = NetMemory();
    final host = await hosting(network.host);
    final bo = await joining(
      NetTrouble(network.join(), delay: 0.05, jitter: 0.04, loss: 0.3),
    );
    go([host, bo], 2);
    final heard = <int>[];
    host.on('n', (m) => heard.add(m.data.uint()));
    for (var i = 0; i < 200; i++) {
      bo.send('n', (w) => w.uint(i));
      go([host, bo], 0.01);
    }
    go([host, bo], 2);
    expect(heard, [for (var i = 0; i < 200; i++) i]);
  });
}
