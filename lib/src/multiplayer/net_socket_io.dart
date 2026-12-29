/// A WebSocket where there is `dart:io`.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:meta/meta.dart' show internal;

import 'net_socket_events.dart';
import 'net_transport.dart';

/// A `dart:io` WebSocket.
@internal
class NetSocket extends NetSocketBase {
  /// Over [_socket], open already.
  NetSocket(this._socket) {
    _socket
      ..pingInterval = const Duration(seconds: 5)
      ..listen(
        (data) {
          if (data is List<int>) came(Uint8List.fromList(data));
        },
        onError: (Object _) => isClosed = true,
        onDone: () => isClosed = true,
        cancelOnError: true,
      );
  }

  final WebSocket _socket;

  /// Connects to [address].
  static Future<NetSocket> connect(Uri address, Duration patience) async {
    final going = WebSocket.connect('$address');
    try {
      return NetSocket(await going.timeout(patience));
    } on Object catch (e) {
      // One that opens after all is not wanted any more.
      unawaited(going.then((s) => s.close(), onError: (Object _) {}));
      throw NetException(NetProblem.unreachable, '$e');
    }
  }

  @override
  void send(Uint8List bytes) {
    if (!isClosed) _socket.add(bytes);
  }

  @override
  Future<void> close() async {
    isClosed = true;
    // The other end may be long gone, and never say goodbye.
    await _socket.close().timeout(const Duration(seconds: 1), onTimeout: () {});
  }
}
