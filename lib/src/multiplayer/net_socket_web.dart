/// A WebSocket in a browser.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:meta/meta.dart' show internal;

import 'net_socket_events.dart';
import 'net_transport.dart';

@JS('WebSocket')
extension type _WebSocket._(JSObject _) implements JSObject {
  external _WebSocket(String url);
  external set binaryType(String type);
  external set onopen(JSFunction? heard);
  external set onmessage(JSFunction? heard);
  external set onclose(JSFunction? heard);
  external set onerror(JSFunction? heard);
  external int get readyState;
  external void send(JSArrayBuffer data);
  external void close();
}

extension type _Message._(JSObject _) implements JSObject {
  external JSAny? get data;
}

/// A browser's WebSocket.
@internal
class NetSocket extends NetSocketBase {
  NetSocket._(this._socket);

  final _WebSocket _socket;

  /// Connects to [address].
  static Future<NetSocket> connect(Uri address, Duration patience) async {
    final _WebSocket socket;
    try {
      socket = _WebSocket('$address')..binaryType = 'arraybuffer';
    } on Object catch (e) {
      // A page over https may not talk to ws://.
      throw NetException(NetProblem.unreachable, '$e');
    }
    final self = NetSocket._(socket), open = Completer<bool>();
    void say(bool isOpen) {
      if (!open.isCompleted) open.complete(isOpen);
    }

    // An error is the end too: not every browser says both.
    void gone(JSAny? _) {
      self.isClosed = true;
      say(false);
    }

    socket
      ..onopen = ((JSAny? _) => say(true)).toJS
      ..onclose = gone.toJS
      ..onerror = gone.toJS
      ..onmessage = ((_Message message) {
        final data = message.data;
        if (data.isA<JSArrayBuffer>()) {
          self.came((data as JSArrayBuffer).toDart.asUint8List());
        }
      }).toJS;
    if (await open.future.timeout(patience, onTimeout: () => false)) {
      return self;
    }
    socket.close();
    throw NetException(NetProblem.unreachable, '$address');
  }

  @override
  void send(Uint8List bytes) {
    if (isClosed || _socket.readyState != 1) return;
    _socket.send(Uint8List.fromList(bytes).buffer.toJS);
  }

  @override
  Future<void> close() async {
    isClosed = true;
    _socket.close();
  }
}
