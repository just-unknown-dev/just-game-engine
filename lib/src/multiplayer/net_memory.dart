/// Players in one program: for tests, and split screens.
library;

import 'dart:typed_data';

import 'net_transport.dart';

/// A network inside the program, for tests: what one end sends, the other
/// has at its next `poll`. [NetTrouble] around an end makes it as bad as a
/// real one.
///
/// ```dart
/// final network = NetMemory();
/// final host = await NetSession.host(network.host, name: 'Ana');
/// final guest = await NetSession.join(network.join(), name: 'Bo');
/// ```
class NetMemory {
  late final _MemoryEnd _host = _MemoryEnd(this, 0);
  final Map<int, _MemoryEnd> _clients = {};
  int _last = 0;

  /// The host's end.
  NetTransport get host => _host;

  /// A new client's end.
  NetTransport join() {
    final id = ++_last;
    final end = _clients[id] = _MemoryEnd(this, id);
    _host._events.add(NetPeerJoined(id));
    end._events.add(const NetPeerJoined(0));
    return end;
  }

  void _part(int id, String reason) {
    final end = _clients.remove(id);
    if (end == null) return;
    end._events.add(NetPeerLeft(0, reason));
    _host._events.add(NetPeerLeft(id, reason));
  }
}

class _MemoryEnd extends NetTransport {
  _MemoryEnd(this._network, this._id);

  final NetMemory _network;
  final int _id;
  List<NetEvent> _events = [];

  @override
  bool get isHost => _id == 0;

  @override
  List<NetEvent> poll() {
    final events = _events;
    _events = [];
    return events;
  }

  @override
  void send(int peer, Uint8List bytes, {bool reliable = true}) {
    final to = isHost
        ? _network._clients[peer]
        : (_network._clients.containsKey(_id) ? _network._host : null);
    to?._events.add(NetReceived(_id, Uint8List.fromList(bytes)));
  }

  @override
  void drop(int peer) {
    if (isHost) _network._part(peer, 'sent away');
  }

  @override
  Future<void> close() async {
    if (!isHost) return _network._part(_id, 'left');
    for (final id in [..._network._clients.keys]) {
      _network._part(id, 'the host left');
    }
  }
}
