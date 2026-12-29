/// Players anywhere, through a relay.
library;

import 'dart:async';
import 'dart:typed_data';

import 'net_socket.dart';
import 'net_socket_events.dart';
import 'net_transport.dart';
import 'net_wire.dart';

/// A game over the internet, through a relay: a small program on a server
/// that both ends can reach, which hands on what they send. It ships with
/// the engine, in `relay/`; the guide says how to run it.
///
/// ```dart
/// final server = Uri.parse('wss://relay.example.com');
/// final transport = await NetRelay.host(server);
/// show('Others join with ${transport.room}');
/// // … on another device:
/// final transport = await NetRelay.join(server, 'KWMRT');
/// ```
class NetRelay extends NetTransport {
  NetRelay._(this._socket, this.room, {required this.isHost}) {
    if (!isHost) _events.add(const NetPeerJoined(0));
  }

  /// Opens a room at the relay [server]. It gets a code of five letters,
  /// unless [room] names it: for a room that both ends already know, from a
  /// matchmaker. At most [maxPlayers] are let in, the host one of them.
  /// [key] is the relay's, when it wants one.
  static Future<NetRelay> host(
    Uri server, {
    String room = '',
    String key = '',
    int maxPlayers = 8,
    Duration patience = const Duration(seconds: 10),
  }) => _open(server, true, room, key, maxPlayers, patience);

  /// Joins the [room] at the relay [server].
  static Future<NetRelay> join(
    Uri server,
    String room, {
    String key = '',
    Duration patience = const Duration(seconds: 10),
  }) => _open(server, false, room, key, 0, patience);

  static Future<NetRelay> _open(
    Uri server,
    bool isHost,
    String room,
    String key,
    int most,
    Duration patience,
  ) async {
    final socket = await connectSocket(server, patience);
    try {
      socket.send(
        (NetWriter()
              ..byte(_protocol)
              ..flag(isHost)
              ..text(room)
              ..text(key)
              ..uint(most))
            .take(),
      );
      final answer = await socket.next(patience);
      if (answer == null) throw const NetException(NetProblem.unreachable);
      final r = NetReader(answer);
      if (r.byte() == _opened) {
        return NetRelay._(socket, r.text(), isHost: isHost);
      }
      throw NetException(switch (r.byte()) {
        1 => NetProblem.noRoom,
        2 => NetProblem.full,
        3 => NetProblem.otherVersion,
        _ => NetProblem.refused,
      }, 'the relay said no');
    } on NetFormatException {
      unawaited(socket.close());
      throw const NetException(NetProblem.refused, 'not a relay');
    } on NetException {
      unawaited(socket.close());
      rethrow;
    }
  }

  static const _protocol = 1;
  static const _opened = 0, _joined = 2, _left = 3, _data = 4, _drop = 5;

  final NetSocketBase _socket;
  final List<NetEvent> _events = [];
  bool _ended = false;

  /// What others join it by.
  final String room;

  @override
  final bool isHost;

  @override
  List<NetEvent> poll() {
    final events = [..._events];
    _events.clear();
    for (final bytes in _socket.take()) {
      try {
        final r = NetReader(bytes), kind = r.byte(), peer = r.uint();
        switch (kind) {
          case _joined:
            events.add(NetPeerJoined(peer));
          case _left:
            events.add(NetPeerLeft(peer));
          case _data:
            events.add(NetReceived(peer, r.raw(r.left)));
        }
      } on NetFormatException {
        // A relay newer than this: what it says is not for us.
      }
    }
    if (_socket.isClosed && !_ended) {
      _ended = true;
      // For the host too: without the relay there is nobody.
      events.add(const NetPeerLeft(0, 'the relay is gone'));
    }
    return events;
  }

  @override
  void send(int peer, Uint8List bytes, {bool reliable = true}) => _socket.send(
    (NetWriter()
          ..byte(_data)
          ..uint(peer)
          ..raw(bytes))
        .take(),
  );

  @override
  void drop(int peer) {
    if (!isHost) return;
    _socket.send(
      (NetWriter()
            ..byte(_drop)
            ..uint(peer))
          .take(),
    );
    _events.add(NetPeerLeft(peer, 'sent away'));
  }

  @override
  Future<void> close() => _socket.close();
}
