// Real sockets on this computer: over the network and through the relay.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../../relay/relay.dart';

/// Keeps [sessions] going until [done].
Future<void> until(List<NetSession> sessions, bool Function() done) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 8)) fail('it never came');
    for (final s in sessions) {
      s.update(0.01);
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Matcher problem(NetProblem p) =>
    throwsA(isA<NetException>().having((e) => e.reason, 'reason', p));

/// Plays a little over two ends that reach each other.
Future<void> play(NetTransport a, NetTransport b) async {
  final host = await NetSession.host(a, game: 'g', name: 'Ana');
  host.run();
  final bo = await NetSession.join(b, game: 'g', name: 'Bo');
  expect([for (final p in bo.players) p.name], ['Ana', 'Bo']);
  final heard = <Object>[];
  host.on('to host', (m) => heard.add(m.data.block().length));
  bo.on('to all', (m) => heard.add(m.data.text()));
  bo.send('to host', (w) => w.block(Uint8List(20000)));
  host.send('to all', (w) => w.text('hello'));
  await until([bo], () => heard.length == 2);
  expect(heard, unorderedEquals([20000, 'hello']));
  await host.leave();
  await until([bo], () => bo.state == NetState.over);
  expect(bo.problem, NetProblem.lost);
}

void main() {
  test('over the network', () async {
    final host = await NetLan.host(port: 0, findable: false);
    await play(host, await NetLan.join('127.0.0.1', port: host.port));
  });

  test('a player of the network is sent away, or leaves', () async {
    final end = await NetLan.host(port: 0, findable: false);
    final host = await NetSession.host(end, name: 'Ana')
      ..run();
    Future<NetSession> join(String name) async => NetSession.join(
      await NetLan.join('127.0.0.1', port: end.port),
      name: name,
    );
    final bo = await join('Bo'), cy = await join('Cy');
    host.kick(bo.me);
    await until([bo, cy], () => bo.state == NetState.over);
    expect(bo.problem, NetProblem.refused);
    await cy.leave();
    await until([], () => host.players.length == 1);
    await host.leave();
  });

  test('a game nearby is found', () async {
    final host = await NetLan.host(game: 'find me', name: "Ana's", port: 0);
    final rooms = await NetLan.find(
      game: 'find me',
    ).first.timeout(const Duration(seconds: 5));
    expect(rooms.first.name, "Ana's");
    expect(rooms.first.port, host.port);
    await host.close();
  });

  test('nobody there', () async {
    await expectLater(
      NetLan.join('127.0.0.1', port: 1),
      problem(NetProblem.unreachable),
    );
  });

  group('the relay', () {
    late Relay relay;
    late Uri server;
    Future<void> start({String key = '', RelayLimits? limits}) async {
      relay = await Relay.start(
        address: '127.0.0.1',
        port: 0,
        key: key,
        limits: limits ?? const RelayLimits(),
      );
      server = Uri.parse('ws://127.0.0.1:${relay.port}');
    }

    tearDown(() => relay.stop());

    test('hands on a game', () async {
      await start();
      final host = await NetRelay.host(server);
      expect(host.room, matches(RegExp(r'^[A-Z]{5}$')));
      expect(relay.rooms, 1);
      await play(host, await NetRelay.join(server, host.room.toLowerCase()));
      await until([], () => relay.rooms == 0);
    });

    test('hands on a world, and a player who moves in it', () async {
      await start();
      final end = await NetRelay.host(server);
      final worlds = [World(), World()], sticks = [0.0, 1.0];
      NetSystem share(NetSession session, int i) {
        final net = NetSystem(session)
          ..spawner(
            'player',
            (world, _) =>
                world.createEntityWithComponents([TransformComponent()]),
          )
          ..controls<double>(
            read: () => sticks[i],
            write: (w, x) => w.number(x),
            decode: (r) => r.number(),
            move: (e, x, dt) =>
                e.getComponent<TransformComponent>()!.position.x += x * 90 * dt,
          );
        worlds[i].addSystem(net);
        return net;
      }

      final host = await NetSession.host(end, name: 'Ana')
        ..run();
      final bo = await NetSession.join(
        await NetRelay.join(server, end.room),
        name: 'Bo',
      );
      final a = share(host, 0), b = share(bo, 1);
      a.spawn('player', owner: bo.me);
      Future<void> go(int steps) async {
        for (var i = 0; i < steps; i++) {
          for (final w in worlds) {
            w.update(1 / 60);
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      double x(NetSystem net) =>
          net.ownedBy(1).single.getComponent<TransformComponent>()!.position.x;
      await go(120);
      expect(x(a), greaterThan(60));
      expect(x(b), greaterThan(x(a)), reason: 'it moves at once');
      sticks[1] = 0;
      await go(60);
      expect(x(b), closeTo(x(a), 0.1));
      await bo.leave();
      await host.leave();
    });

    test('says no', () async {
      await start(key: 'k', limits: const RelayLimits(rooms: 1));
      await expectLater(NetRelay.host(server), problem(NetProblem.refused));
      await expectLater(
        NetRelay.join(server, 'ABCDE', key: 'k'),
        problem(NetProblem.noRoom),
      );
      final host = await NetRelay.host(
        server,
        room: 'r1',
        key: 'k',
        maxPlayers: 2,
      );
      expect(host.room, 'r1');
      await expectLater(
        NetRelay.host(server, room: 'r2', key: 'k'),
        problem(NetProblem.refused),
      );
      final bo = await NetRelay.join(server, 'r1', key: 'k');
      await expectLater(
        NetRelay.join(server, 'r1', key: 'k'),
        problem(NetProblem.full),
      );
      await bo.close();
      await host.close();
    });

    test('puts out who floods it or talks nonsense', () async {
      await start(
        limits: const RelayLimits(bytesPerSecond: 1000, perAddress: 3),
      );
      final host = await NetRelay.host(server);
      final bo = await NetRelay.join(server, host.room);
      bo.send(0, Uint8List(9000));
      var gone = false;
      final watch = Stopwatch()..start();
      while (!gone && watch.elapsed.inSeconds < 5) {
        gone = bo.poll().any((e) => e is NetPeerLeft);
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(gone, isTrue);
      expect(relay.rooms, 1, reason: 'the room goes on');
      final raw = await WebSocket.connect('$server');
      raw.add([1, 1, 200]);
      await raw.drain<void>().timeout(const Duration(seconds: 5));
      expect(relay.rooms, 1);
      await host.close();
    });

    test('is over for the host when the relay goes', () async {
      await start();
      final end = await NetRelay.host(server);
      final host = await NetSession.host(end, name: 'Ana');
      await relay.stop();
      await until([host], () => host.state == NetState.over);
      expect(host.problem, NetProblem.lost);
    });
  });
}
