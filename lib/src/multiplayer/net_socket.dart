/// A WebSocket, on any platform.
library;

import 'package:meta/meta.dart' show internal;

import 'net_socket_events.dart';
import 'net_socket_io.dart' if (dart.library.js_interop) 'net_socket_web.dart';

/// Connects to [address] within [patience].
@internal
Future<NetSocketBase> connectSocket(Uri address, Duration patience) =>
    NetSocket.connect(address, patience);
