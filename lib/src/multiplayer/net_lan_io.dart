/// Hosting and finding games on the network, where there is `dart:io`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart' show internal;

import 'net_lan.dart';
import 'net_socket_io.dart';
import 'net_transport.dart';
import 'net_wire.dart';

const _findPort = 47601;
const _asked = 'jge?1', _answered = 'jge!1';

/// See [NetLan.host].
@internal
Future<NetLanHost> hostLan({
  required String game,
  required String name,
  required int port,
  required bool findable,
}) async {
  final HttpServer server;
  try {
    server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  } on SocketException catch (e) {
    throw NetException(NetProblem.refused, '$e');
  }
  final host = _Host(server);
  if (findable) await host._answer(game, name);
  return host;
}

class _Host extends NetLanHost {
  _Host(this._server) {
    _server.listen(_meet, onError: (Object _) {});
  }

  /// The most who are let in, before the session says who plays.
  static const _most = 64;

  final HttpServer _server;
  RawDatagramSocket? _finder;
  final Map<int, NetSocket> _clients = {};
  final List<NetEvent> _left = [], _joined = [];
  int _last = 0;

  @override
  bool get isHost => true;

  @override
  int get port => _server.port;

  Future<void> _meet(HttpRequest request) async {
    try {
      if (_clients.length >= _most ||
          !WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }
      final socket = NetSocket(await WebSocketTransformer.upgrade(request));
      final id = ++_last;
      _clients[id] = socket;
      _joined.add(NetPeerJoined(id));
    } on Object {
      // Gone before it was there.
    }
  }

  /// Answers who asks which games there are.
  Future<void> _answer(String game, String name) async {
    try {
      final finder = _finder = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _findPort,
        reuseAddress: true,
      );
      final answer =
          (NetWriter()
                ..text(_answered)
                ..text(game)
                ..text(name)
                ..uint(port))
              .take();
      finder.listen((event) {
        if (event != RawSocketEvent.read) return;
        final asked = finder.receive();
        if (asked == null) return;
        try {
          final r = NetReader(asked.data);
          if (r.text() == _asked && r.text() == game) {
            finder.send(answer, asked.address, asked.port);
          }
        } on NetFormatException {
          // Somebody else's.
        }
      }, onError: (Object _) {});
    } on SocketException {
      // Not to be found, but to be joined by its address.
    }
  }

  @override
  List<NetEvent> poll() {
    final events = [..._joined];
    _joined.clear();
    for (final MapEntry(key: id, value: socket) in [..._clients.entries]) {
      for (final bytes in socket.take()) {
        events.add(NetReceived(id, bytes));
      }
      if (socket.isClosed) {
        _clients.remove(id);
        events.add(NetPeerLeft(id, 'closed'));
      }
    }
    events.addAll(_left);
    _left.clear();
    return events;
  }

  @override
  void send(int peer, Uint8List bytes, {bool reliable = true}) =>
      _clients[peer]?.send(bytes);

  @override
  void drop(int peer) {
    final socket = _clients.remove(peer);
    if (socket == null) return;
    _left.add(NetPeerLeft(peer, 'sent away'));
    unawaited(socket.close());
  }

  @override
  Future<void> close() async {
    _finder?.close();
    _finder = null;
    final sockets = [..._clients.values];
    _clients.clear();
    await Future.wait([for (final s in sockets) s.close()]);
    await _server.close(force: true);
  }
}

/// See [NetLan.find].
@internal
Stream<List<NetLanRoom>> findLan(String game) {
  final seen = <NetLanRoom, DateTime>{};
  RawDatagramSocket? socket;
  Timer? timer;
  late final StreamController<List<NetLanRoom>> out;
  final question =
      (NetWriter()
            ..text(_asked)
            ..text(game))
          .take();

  Future<void> ask() async {
    final now = DateTime.now(), before = seen.length;
    seen.removeWhere((_, at) => now.difference(at).inSeconds > 4);
    if (seen.length != before) out.add([...seen.keys]);
    final to = {'255.255.255.255', '127.0.0.1'};
    for (final address in await lanAddresses()) {
      to.add('${address.substring(0, address.lastIndexOf('.'))}.255');
    }
    for (final address in to) {
      try {
        socket?.send(question, InternetAddress(address), _findPort);
      } on SocketException {
        // No way there: another may do.
      }
    }
  }

  void heard(Datagram from) {
    try {
      final r = NetReader(from.data);
      if (r.text() != _answered || r.text() != game) return;
      final name = r.text(256), port = r.uint(65535);
      // On this device: known by its own address as well.
      final room = NetLanRoom(name, from.address.address, port);
      final isNew = !seen.containsKey(room);
      if (isNew && seen.length >= 100) return;
      seen[room] = DateTime.now();
      if (isNew) out.add([...seen.keys]);
    } on NetFormatException {
      // Somebody else's.
    }
  }

  out = StreamController<List<NetLanRoom>>(
    onListen: () async {
      try {
        final bound = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
        if (!out.hasListener) return bound.close();
        socket = bound..broadcastEnabled = true;
        bound.listen((event) {
          if (event != RawSocketEvent.read) return;
          final from = bound.receive();
          if (from != null) heard(from);
        }, onError: (Object _) {});
        await ask();
        if (!out.hasListener) return;
        timer = Timer.periodic(const Duration(seconds: 1), (_) => ask());
      } on SocketException catch (e) {
        out.addError(NetException(NetProblem.unsupported, '$e'));
      }
    },
    onCancel: () {
      timer?.cancel();
      socket?.close();
      socket = null;
    },
  );
  return out.stream;
}

/// See [NetLan.addresses].
@internal
Future<List<String>> lanAddresses() async {
  try {
    return [
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      ))
        for (final a in i.addresses) a.address,
    ];
  } on Object {
    return const [];
  }
}
