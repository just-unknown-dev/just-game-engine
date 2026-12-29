/// What a WebSocket keeps until it is asked.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart' show internal;

import 'net_transport.dart';

/// A WebSocket that keeps what comes until [take].
@internal
abstract class NetSocketBase {
  List<Uint8List> _came = [];

  /// Whether it is closed.
  bool isClosed = false;

  /// Bytes came.
  void came(Uint8List bytes) => _came.add(bytes);

  /// What came since the last call.
  List<Uint8List> take() {
    final came = _came;
    _came = [];
    return came;
  }

  /// The next message, for a greeting; null when none came in time.
  Future<Uint8List?> next(Duration patience) async {
    final watch = Stopwatch()..start();
    while (_came.isEmpty && !isClosed && watch.elapsed < patience) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return _came.isEmpty ? null : _came.removeAt(0);
  }

  /// Sends [bytes].
  void send(Uint8List bytes);

  /// Closes it.
  Future<void> close();
}

/// A client at the end of one WebSocket that leads to the host.
@internal
class NetSocketClient extends NetTransport {
  /// Over [_socket], open already.
  NetSocketClient(this._socket);

  final NetSocketBase _socket;
  bool _began = false, _ended = false;

  @override
  bool get isHost => false;

  @override
  List<NetEvent> poll() {
    final events = <NetEvent>[
      if (!_began) const NetPeerJoined(0),
      for (final bytes in _socket.take()) NetReceived(0, bytes),
      if (_socket.isClosed && !_ended) const NetPeerLeft(0, 'closed'),
    ];
    _began = true;
    _ended = _socket.isClosed;
    return events;
  }

  @override
  void send(int peer, Uint8List bytes, {bool reliable = true}) =>
      _socket.send(bytes);

  @override
  void drop(int peer) {}

  @override
  Future<void> close() => _socket.close();
}
