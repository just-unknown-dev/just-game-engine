// The relay against those who mean it harm: it stays up, and small.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

import '../../relay/relay.dart';

/// A WebSocket by hand, to do with it what no library would.
class Rogue {
  Rogue(this.socket) {
    socket.done.then((_) => gone = true, onError: (Object _) => gone = true);
    taking = socket.listen(
      (b) => heard += b.length,
      onDone: () => gone = true,
      onError: (Object _) => gone = true,
    );
  }

  static Future<Rogue> meet(Relay relay) async {
    final socket = await Socket.connect('127.0.0.1', relay.port);
    final rogue = Rogue(socket);
    socket.write(
      'GET / HTTP/1.1\r\nHost: x\r\nUpgrade: websocket\r\n'
      'Connection: Upgrade\r\nSec-WebSocket-Version: 13\r\n'
      'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n\r\n',
    );
    await wait(() => rogue.heard > 0);
    return rogue;
  }

  final Socket socket;
  late final StreamSubscription<Uint8List> taking;
  bool gone = false;
  int heard = 0;

  /// A frame, masked with zeros.
  void frame(int kind, List<int> bytes, {bool last = true}) => socket.add([
    kind | (last ? 128 : 0),
    if (bytes.length < 126)
      bytes.length | 128
    else ...[
      126 | 128,
      bytes.length >> 8,
      bytes.length & 255,
    ],
    0, 0, 0, 0, //
    ...bytes,
  ]);
}

const text = 1, binary = 2, more = 0, ping = 9;

Future<void> wait(bool Function() done, {int seconds = 6}) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed.inSeconds >= seconds) fail('it never came');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

List<int> hello(String room, {bool host = false, String key = ''}) =>
    (NetWriter()
          ..byte(1)
          ..flag(host)
          ..text(room)
          ..text(key)
          ..uint(2))
        .take();

void main() {
  late Relay relay;
  late Uri server;
  Future<void> start({
    String key = '',
    RelayLimits limits = const RelayLimits(),
  }) async {
    relay = await Relay.start(
      address: '127.0.0.1',
      port: 0,
      key: key,
      limits: limits,
    );
    server = Uri.parse('ws://127.0.0.1:${relay.port}');
  }

  tearDown(() => relay.stop());

  /// Whether two still meet there.
  Future<void> works({String key = ''}) async {
    final host = await NetRelay.host(server, key: key);
    final bo = await NetRelay.join(server, host.room, key: key);
    bo.send(0, Uint8List.fromList([7]));
    await wait(() => host.poll().any((e) => e is NetReceived));
    await bo.close();
    await host.close();
  }

  test('what comes after a goodbye does not stop it', () async {
    await start(key: 'k');
    final rogue = await Rogue.meet(relay);
    rogue
      ..frame(text, utf8.encode('hello'))
      ..frame(binary, [9]);
    await wait(() => rogue.gone);
    await works(key: 'k');
  });

  test('a host that speaks to one who was put out does not', () async {
    await start();
    final host = await NetRelay.host(server);
    final rogue = await Rogue.meet(relay);
    rogue.frame(binary, hello(host.room));
    await wait(() => host.poll().any((e) => e is NetPeerJoined));
    rogue.frame(text, utf8.encode('hello'));
    for (var i = 0; i < 40; i++) {
      host.send(1, Uint8List(10));
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await wait(() => rogue.gone);
    await host.close();
    await works();
  });

  test('a message without an end is not kept', () async {
    await start();
    for (final whole in [true, false]) {
      final rogue = await Rogue.meet(relay);
      if (whole) {
        // One that says it is a gigabyte.
        rogue.socket.add([128 | binary, 255, 0, 0, 0, 0, 64, 0, 0, 0]);
        rogue.socket.add([0, 0, 0, 0]);
      } else {
        rogue.frame(binary, [1], last: false);
      }
      var sent = 0;
      final piece = Uint8List(32 * 1024);
      while (!rogue.gone && sent < 60 * 1024 * 1024) {
        whole ? rogue.socket.add(piece) : rogue.frame(more, piece, last: false);
        sent += piece.length;
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(rogue.gone, isTrue);
      // What lies in the network's own buffers is sent as well.
      expect(sent, lessThan(20 * 1024 * 1024));
    }
    await works();
  });

  test('pieces that come slowly add up too', () async {
    await start(limits: const RelayLimits(messageBytes: 1024));
    final rogue = await Rogue.meet(relay);
    rogue.frame(binary, hello('', host: true));
    await wait(() => relay.rooms == 1);
    rogue.frame(binary, [4, 1], last: false);
    var sent = 0;
    while (!rogue.gone && sent < 300 * 1024) {
      rogue.frame(more, Uint8List(1024), last: false);
      sent += 1024;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(rogue.gone, isTrue);
    await wait(() => relay.rooms == 0);
  });

  test('pings without end are no way around', () async {
    await start();
    final rogue = await Rogue.meet(relay);
    rogue.frame(binary, hello('', host: true));
    await wait(() => relay.rooms == 1);
    for (var i = 0; !rogue.gone && i < 60000; i++) {
      rogue.frame(ping, Uint8List(100));
      if (i % 100 == 0) await Future<void>.delayed(Duration.zero);
    }
    await wait(() => rogue.gone);
    await works();
  });

  test('one who does not take what is sent is let go', () async {
    await start(
      limits: const RelayLimits(
        bytesPerSecond: 8 * 1024 * 1024,
        patience: Duration(milliseconds: 500),
      ),
    );
    final host = await NetRelay.host(server);
    final rogue = await Rogue.meet(relay);
    rogue.frame(binary, hello(host.room));
    await wait(() => host.poll().any((e) => e is NetPeerJoined));
    rogue.taking.pause();
    var left = false;
    final watch = Stopwatch()..start();
    while (!left && watch.elapsed.inSeconds < 5) {
      host.send(1, Uint8List(60000));
      left = host.poll().any((e) => e is NetPeerLeft);
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    expect(left, isTrue);
    expect(relay.rooms, 1, reason: 'the host stays');
    rogue.socket.destroy();
    await host.close();
  });

  test('who only stands there is sent away', () async {
    await start(limits: const RelayLimits(patience: Duration(seconds: 1)));
    final silent = Rogue(await Socket.connect('127.0.0.1', relay.port));
    final half = Rogue(await Socket.connect('127.0.0.1', relay.port));
    half.socket.write('GET / HTTP/1.1\r\nX: ');
    final met = await Rogue.meet(relay);
    await wait(() => silent.gone && half.gone && met.gone, seconds: 4);
  });

  test('no more than it can hold', () async {
    await start(limits: const RelayLimits(connections: 3));
    final some = [for (var i = 0; i < 3; i++) await Rogue.meet(relay)];
    final late = Rogue(await Socket.connect('127.0.0.1', relay.port));
    await wait(() => late.gone);
    for (final r in some) {
      r.socket.destroy();
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await works();
  });

  test('who is gone is not counted', () async {
    await start(limits: const RelayLimits(patience: Duration(seconds: 1)));
    for (var i = 0; i < 20; i++) {
      final asks = Rogue(await Socket.connect('127.0.0.1', relay.port));
      asks.socket.write('GET / HTTP/1.1\r\nHost: x\r\n\r\n');
      await wait(() => asks.heard > 0);
      asks.socket.destroy();
      final cut = await Socket.connect('127.0.0.1', relay.port);
      cut.write('GET / HT');
      cut.destroy();
      Rogue(await Socket.connect('127.0.0.1', relay.port));
      (await Rogue.meet(relay)).frame(text, [1]);
    }
    await wait(() => relay.connections == 0);
  });

  test('rooms and keys are not to be guessed', () async {
    await start(limits: const RelayLimits(missesPerMinute: 3));
    for (var i = 0; i < 3; i++) {
      await expectLater(
        NetRelay.join(server, 'BBBB$i'),
        throwsA(
          isA<NetException>().having(
            (e) => e.reason,
            'reason',
            NetProblem.noRoom,
          ),
        ),
      );
    }
    await expectLater(
      NetRelay.host(server),
      throwsA(
        isA<NetException>().having(
          (e) => e.reason,
          'reason',
          NetProblem.unreachable,
        ),
      ),
    );
  });

  test('a room nobody comes to is closed, one with a guest is not', () async {
    await start(
      limits: const RelayLimits(emptyRoomLife: Duration(milliseconds: 600)),
    );
    final empty = await NetRelay.host(server);
    final host = await NetRelay.host(server);
    final bo = await NetRelay.join(server, host.room);
    await wait(() => relay.rooms == 1, seconds: 3);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(relay.rooms, 1);
    await bo.close();
    await host.close();
    await empty.close();
  });

  test('many small messages cost what they cost', () async {
    await start(limits: const RelayLimits(bytesPerSecond: 6400));
    final host = await NetRelay.host(server);
    final bo = await NetRelay.join(server, host.room);
    // A game's sixty a second, for longer than the credit lasts, are fine.
    for (var i = 0; i < 120; i++) {
      bo.send(0, Uint8List(20));
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    expect(bo.poll().any((e) => e is NetPeerLeft), isFalse);
    for (var i = 0; i < 2000; i++) {
      bo.send(0, Uint8List(1));
    }
    await wait(() => bo.poll().any((e) => e is NetPeerLeft));
    await host.close();
  });

  test('a player leaves a host that talks nonsense', () async {
    await start();
    final network = NetMemory();
    final host = network.host, end = network.join();
    final session = await NetSession.join(end, name: 'Bo', wait: false);
    for (var i = 0; i < 40 && session.state != NetState.over; i++) {
      host.send(1, Uint8List.fromList([1, 255, 255, 255]));
      await Future<void>.delayed(Duration.zero);
      session.update(0.01);
      host.poll();
    }
    expect(session.state, NetState.over);
    expect(session.problem, NetProblem.refused);
  });
}
