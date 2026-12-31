/// Runs the relay: `dart run bin/relay.dart --port 8787`.
library;

import 'dart:async';
import 'dart:io';

import '../relay.dart';

const _help = '''
Hands on what the players of a Just Game Engine game send each other.

  --port <n>          where it listens (8787, or PORT)
  --address <ip>      the network it listens on (0.0.0.0)
  --rooms <n>         rooms at once (500)
  --players <n>       players in a room (16)
  --per-address <n>   connections from one address at once (20)
  --message <bytes>   the longest message (262144)
  --trust-proxy       take a proxy's word for whom a connection is from; then
                      only the proxy may reach this (--address 127.0.0.1)
  --open              let in games without a key

RELAY_KEY is what a game has to know (NetRelay's `key`).
''';

Future<void> main(List<String> args) async {
  if (args.contains('--help')) return stdout.write(_help);
  String? value(String name) {
    final at = args.indexOf(name);
    return at < 0 || at + 1 >= args.length ? null : args[at + 1];
  }

  int number(String name, int usual) =>
      int.tryParse(value(name) ?? '') ?? usual;

  final env = Platform.environment;
  final key = env['RELAY_KEY'] ?? '';
  if (key.isEmpty && !args.contains('--open')) {
    stderr.writeln('relay: set RELAY_KEY, or say --open to let in any game');
    exitCode = 64;
    return;
  }
  // One connection's trouble is not the others'.
  await runZonedGuarded(
    () => _run(args, value, number, key),
    (e, stack) => stderr.writeln('relay: $e\n$stack'),
  );
}

Future<void> _run(
  List<String> args,
  String? Function(String) value,
  int Function(String, int) number,
  String key,
) async {
  final env = Platform.environment;
  final relay = await Relay.start(
    address: value('--address') ?? '0.0.0.0',
    port: number('--port', int.tryParse(env['PORT'] ?? '') ?? 8787),
    key: key,
    limits: RelayLimits(
      rooms: number('--rooms', 500),
      players: number('--players', 16),
      perAddress: number('--per-address', 20),
      messageBytes: number('--message', 256 * 1024),
    ),
    trustProxy: args.contains('--trust-proxy'),
  );
  stdout.writeln('relay: listening at ${relay.port}');
  Timer.periodic(const Duration(minutes: 5), (_) {
    stdout.writeln('relay: ${relay.rooms} rooms, ${relay.players} players');
  });
}
