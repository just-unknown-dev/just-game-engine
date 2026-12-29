/// A browser can't be reached by others.
library;

import 'package:meta/meta.dart' show internal;

import 'net_lan.dart';
import 'net_transport.dart';

/// Not in a browser.
@internal
Future<NetLanHost> hostLan({
  required String game,
  required String name,
  required int port,
  required bool findable,
}) async => throw const NetException(
  NetProblem.unsupported,
  'A browser cannot host a game on the network.',
);

/// None are seen from a browser.
@internal
Stream<List<NetLanRoom>> findLan(String game) => const Stream.empty();

/// A browser does not say.
@internal
Future<List<String>> lanAddresses() async => const [];
