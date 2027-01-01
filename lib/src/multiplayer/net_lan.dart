/// Players on the same Wi-Fi.
library;

import 'net_lan_io.dart' if (dart.library.js_interop) 'net_lan_web.dart';
import 'net_socket.dart';
import 'net_socket_events.dart';
import 'net_transport.dart';

/// A game somebody hosts nearby.
class NetLanRoom {
  /// [name] at [address].
  const NetLanRoom(this.name, this.address, this.port);

  /// What its host called it.
  final String name;

  /// Where it is: what [NetLan.join] takes.
  final String address;

  /// See [address].
  final int port;

  @override
  bool operator ==(Object other) =>
      other is NetLanRoom && other.address == address && other.port == port;

  @override
  int get hashCode => Object.hash(address, port);
}

/// A game between devices on the same network, with nothing in between:
/// one hosts, the others find it and join.
///
/// ```dart
/// final transport = await NetLan.host(game: 'com.me.tag', name: "Ana's");
/// // … on another device:
/// final rooms = await NetLan.find(game: 'com.me.tag').first;
/// final transport = await NetLan.join(rooms.first.address);
/// ```
///
/// What it takes on each platform is in the guide: a line in the iPhone's
/// and the Mac's Info.plist, a permission on Android, the firewall's
/// question on Windows. A browser can join, but not host or find.
abstract final class NetLan {
  /// The port a game is hosted at when nothing else is said.
  static const int defaultPort = 47600;

  /// Hosts at [port] (0 for any that is free). [name] is what who looks for
  /// [game]s sees; with [findable] false it isn't seen, only joined by its
  /// address.
  static Future<NetLanHost> host({
    String game = '',
    String name = '',
    int port = defaultPort,
    bool findable = true,
  }) => hostLan(game: game, name: name, port: port, findable: findable);

  /// Joins the game at [address].
  static Future<NetTransport> join(
    String address, {
    int port = defaultPort,
    Duration patience = const Duration(seconds: 6),
  }) async {
    final where = Uri(scheme: 'ws', host: address, port: port, path: '/');
    return NetSocketClient(await connectSocket(where, patience));
  }

  /// The [game]s hosted nearby, each time there is a new one or one is
  /// gone, for as long as it is listened to. Some networks (a hotel's, a
  /// phone's own hotspot) don't let devices find each other: let players
  /// type an address too.
  static Stream<List<NetLanRoom>> find({String game = ''}) => findLan(game);

  /// This device's addresses on its networks, to be told to others.
  static Future<List<String>> addresses() => lanAddresses();
}

/// The host's end of a game on the network.
abstract class NetLanHost extends NetTransport {
  /// The port it is at.
  int get port;
}
