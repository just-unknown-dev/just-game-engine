/// Who plays, what they tell each other, and the time they share.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'net_transport.dart';
import 'net_wire.dart';

/// A player in a [NetSession].
class NetPlayer {
  NetPlayer._(this.id, this.name);

  /// The same on every device: 0 for the host, the others from 1. Not used
  /// again in the session after they leave.
  final int id;

  /// What they call themselves: their device's word, at most 32 characters.
  final String name;

  /// Whether they are the host.
  bool get isHost => id == 0;

  /// How long a message to them and back takes, in seconds, on the host;
  /// on a client that of the host alone. 0 until it is known.
  double get ping => _ping;
  double _ping = 0;

  @override
  String toString() => '$name ($id)';
}

/// A message from another player.
class NetMessage {
  /// [name] from the player [from], with what is in it.
  const NetMessage(this.name, this.from, this.data);

  /// What it was sent as.
  final String name;

  /// Who sent it, by ID.
  final int from;

  /// What was written into it, to be read in the same order.
  final NetReader data;
}

/// Where a [NetSession] is.
enum NetState {
  /// The host has not said yes yet.
  joining,

  /// In the game.
  on,

  /// Over: [NetSession.problem] says why.
  over,
}

/// A game with other players: who is there, messages between them, and the
/// host's time.
///
/// One player hosts, the others join. Clients talk to the host, and the
/// host to all. When the host leaves, the session is over.
///
/// ```dart
/// final session = await NetSession.host(await NetLan.host(), name: 'Ana');
/// session.on('hello', (m) => print('${m.from}: ${m.data.text()}'));
/// session.send('hello', (w) => w.text('Hi!'));
/// engine.world.addSystem(NetSystem(session));
/// ```
///
/// A `NetSystem` in the world keeps it going. Without one (in a lobby, say)
/// call [update] each frame, or [run].
class NetSession extends ChangeNotifier {
  NetSession._(
    this._transport, {
    required this.game,
    required this.version,
    required String name,
    this.maxPlayers = 8,
  }) : _name = cleanName(name) {
    if (_transport.isHost) {
      _state = NetState.on;
      _players[0] = NetPlayer._(0, _name);
      _me = 0;
    }
  }

  /// Hosts a game over [transport], as [name]. [game] and [version] are
  /// told to who joins: they must have the same. Up to [maxPlayers] play,
  /// the host one of them.
  static Future<NetSession> host(
    NetTransport transport, {
    String game = '',
    int version = 1,
    required String name,
    int maxPlayers = 8,
  }) async {
    if (!transport.isHost) {
      throw ArgumentError('This transport joins a game: use NetSession.join.');
    }
    return NetSession._(
      transport,
      game: game,
      version: version,
      name: name,
      maxPlayers: maxPlayers,
    );
  }

  /// Joins the game at the other end of [transport], as [name]. Throws a
  /// [NetException] when the host says no, or nothing within [patience].
  /// With [wait] false it returns at once, [NetState.joining]: for a test
  /// that keeps the time itself.
  static Future<NetSession> join(
    NetTransport transport, {
    String game = '',
    int version = 1,
    required String name,
    Duration patience = const Duration(seconds: 10),
    bool wait = true,
  }) async {
    if (transport.isHost) {
      throw ArgumentError('This transport hosts a game: use NetSession.host.');
    }
    final session = NetSession._(
      transport,
      game: game,
      version: version,
      name: name,
    );
    if (!wait) return session;
    final watch = Stopwatch()..start();
    var last = 0;
    while (session.state == NetState.joining && watch.elapsed < patience) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      final now = watch.elapsedMicroseconds;
      session.update((now - last) / 1e6);
      last = now;
    }
    if (session.state == NetState.on) return session;
    final problem = session.problem ?? NetProblem.unreachable;
    await session.leave();
    session.dispose();
    throw NetException(problem, 'The game was not joined.');
  }

  /// The most bytes a message may have.
  static const int maxMessage = 65536;

  static const int _protocol = 1;

  /// Nobody heard of for this long is gone, in seconds.
  double silence = 10;

  final NetTransport _transport;

  /// The game, and its version: only the same play together.
  final String game;

  /// See [game].
  final int version;
  final String _name;

  /// The most who play, on the host.
  final int maxPlayers;

  final Map<int, NetPlayer> _players = {};

  /// On the host: each connection, a player once it said who it is.
  final Map<int, _Peer> _peers = {};
  final Map<String, void Function(NetMessage message)> _heard = {};
  final NetWriter _writer = NetWriter();

  /// This player's ID; -1 while [NetState.joining].
  int get me => _me;
  int _me = -1;

  NetState _state = NetState.joining;
  NetProblem? _problem;

  /// Where the session is.
  NetState get state => _state;

  /// Why it is over.
  NetProblem? get problem => _problem;

  /// Whether this device is the host.
  bool get isHost => _transport.isHost;

  /// Everyone who plays, the host first. Listen to the session for changes.
  List<NetPlayer> get players =>
      [..._players.values]..sort((a, b) => a.id.compareTo(b.id));

  /// The player [id]; null for one who isn't there.
  NetPlayer? player(int id) => _players[id];

  /// Called when somebody joined, on every device.
  void Function(NetPlayer player)? onJoined;

  /// Called when somebody left, on every device.
  void Function(NetPlayer player)? onLeft;

  // ── Time. ───────────────────────────────────────────────────────────────

  double _now = 0;
  double? _offset;

  /// Seconds since the host began, about the same on every device: on a
  /// client the newest it can know of, half a [NetPlayer.ping] old.
  double get time => isHost ? _now : _now + (_offset ?? 0);

  /// This device's own seconds in the session.
  @internal
  double get localTime => _now;

  /// Bytes sent and received, for a screen that shows how it goes.
  int get bytesSent => _sent;
  int get bytesReceived => _received;
  int _sent = 0, _received = 0;

  // ── Messages. ───────────────────────────────────────────────────────────

  /// Has [heard] called with each message sent as [name]. What it reads
  /// may be anything another device made up: check it. A
  /// [NetFormatException] from it is taken as a bad message, and on the
  /// host sends the sender away.
  ///
  /// Messages that came before anyone listened are kept (the last 64), and
  /// heard now.
  void on(String name, void Function(NetMessage message) heard) {
    _heard[name] = heard;
    final kept = [
      for (final m in _early)
        if (m.name == name) m,
    ];
    _early.removeWhere((m) => m.name == name);
    kept.forEach(heard);
  }

  final List<NetMessage> _early = [];

  /// No more [on] for [name].
  void off(String name) => _heard.remove(name);

  /// Sends the message [name] with what [write] puts in it. From the host
  /// to the player [to], or everyone else; from a client always to the
  /// host. It arrives, and in order: for what happens now and then, not
  /// for what changes each frame.
  void send(String name, [void Function(NetWriter writer)? write, int? to]) {
    if (_state != NetState.on) return;
    final w = _begin(_Kind.message)..text(name);
    write?.call(w);
    if (w.length > maxMessage) {
      throw ArgumentError('A message is at most $maxMessage bytes.');
    }
    final bytes = w.take();
    if (!isHost) return _post(0, bytes);
    for (final peer in _ready) {
      if (to == null || peer.id == to) _post(peer.id, bytes);
    }
  }

  /// On the host: sends the player [id] away.
  void kick(int id) {
    if (isHost && id != 0) _refuse(id, NetProblem.refused);
  }

  /// Whether what is said may be lost on the way.
  @internal
  bool get canLose => _transport.canLose;

  // ── What NetSystem uses. ────────────────────────────────────────────────

  /// Called with each state from the host, and the host's time when it was
  /// sent.
  @internal
  void Function(double time, NetReader data)? onState;

  /// On the host, called with each player's input.
  @internal
  void Function(int from, NetReader data)? onInput;

  /// On the host: the players to send the state to.
  @internal
  Iterable<int> get audience => [for (final p in _ready) p.id];

  /// Sends the world's state to [to].
  @internal
  void sendState(int to, void Function(NetWriter w) write) {
    final peer = _peers[to];
    if (peer == null) return;
    final w = _begin(_Kind.state)
      ..exact(_now)
      ..exact(peer.lastSaid)
      ..number(peer.lastSaid == 0 ? 0 : _now - peer.lastSaidAt);
    write(w);
    _post(to, w.take(), reliable: false);
  }

  /// Sends the player's input to the host.
  @internal
  void sendInput(void Function(NetWriter w) write) {
    final w = _begin(_Kind.input)..exact(_now);
    write(w);
    _saidAt = _now;
    _post(0, w.take(), reliable: false);
  }

  // ── Running. ────────────────────────────────────────────────────────────

  double _heardAt = 0, _saidAt = 0, _helloAt = double.negativeInfinity;
  Timer? _timer;

  Iterable<_Peer> get _ready => _peers.values.where((p) => p.ready);

  /// Keeps the session going by itself, 30 times a second, whenever nothing
  /// else has called [update] for a quarter of a second: in a lobby, where
  /// no world does, and while a game is paused. A `NetSystem` sees to it
  /// that it runs.
  ///
  /// Messages are heard all the same; what players do and what the host's
  /// world is waits until the world goes on, for a paused one is not to
  /// change.
  void run() {
    var last = _clock.elapsedMicroseconds;
    _timer ??= Timer.periodic(const Duration(milliseconds: 33), (_) {
      final now = _clock.elapsedMicroseconds;
      final updated = _updatedAt;
      if (updated != null && updated > last) last = updated;
      if (updated != null && now - updated < 250000) return;
      _isPaused = true;
      _go((now - last) / 1e6);
      _isPaused = false;
      last = now;
    });
  }

  final Stopwatch _clock = Stopwatch()..start();

  /// When [update] was last called, by [_clock].
  int? _updatedAt;

  /// Whether the world stands still, and the session goes on without it.
  bool _isPaused = false;

  /// See [run].
  void stopRunning() {
    _timer?.cancel();
    _timer = null;
  }

  /// [seconds] went by: deals with what came, and keeps in touch.
  void update(double seconds) {
    _updatedAt = _clock.elapsedMicroseconds;
    _go(seconds);
  }

  void _go(double seconds) {
    if (_state == NetState.over) return;
    _now += seconds;
    _transport.update(seconds);
    for (final event in _transport.poll()) {
      if (_state == NetState.over) return;
      _happened(event);
    }
    if (_state == NetState.over) return;
    if (isHost) {
      for (final p in [..._peers.values]) {
        if (_now - p.heardAt > silence) _gone(p.id, drop: true);
      }
    } else {
      if (_now - _heardAt > silence) return _end(NetProblem.lost);
      // Nothing to say is said too, so the host knows of the player.
      if (_state == NetState.on && _now - _saidAt > 0.5) {
        _saidAt = _now;
        _post(0, (_begin(_Kind.ping)..exact(_now)).take());
      }
    }
  }

  /// Bad messages from the host.
  int _nonsense = 0;

  void _happened(NetEvent event) {
    switch (event) {
      case NetPeerJoined(:final peer):
        if (isHost) {
          _peers[peer] = _Peer(peer, _now);
        } else {
          _hello();
        }
      case NetPeerLeft(:final peer):
        // The host is told of itself when its way to all others is gone.
        isHost && peer != 0 ? _gone(peer) : _end(NetProblem.lost);
      case NetReceived(:final peer, :final bytes):
        _received += bytes.length;
        try {
          if (isHost && bytes.length > maxMessage + 1024) {
            throw const NetFormatException('too long');
          }
          isHost ? _fromClient(peer, bytes) : _fromHost(bytes);
        } on NetFormatException catch (e) {
          debugPrint('multiplayer: a bad message from $peer: ${e.message}');
          if (isHost) {
            _refuse(peer, NetProblem.refused);
          } else if (++_nonsense >= 10) {
            // A host that keeps on is no game of ours.
            return _end(NetProblem.refused);
          }
        }
    }
  }

  void _hello() {
    if (_now - _helloAt < 1) return;
    _helloAt = _now;
    final w = _begin(_Kind.hello)
      ..uint(_protocol)
      ..text(game)
      ..uint(version)
      ..text(_name);
    _post(0, w.take());
  }

  void _fromClient(int id, Uint8List bytes) {
    final peer = _peers[id];
    if (peer == null) return;
    peer.heardAt = _now;
    final r = NetReader(bytes), kind = _kindOf(r);
    if (!peer.ready) {
      if (kind == _Kind.hello) _welcome(peer, r);
      return;
    }
    switch (kind) {
      case _Kind.message:
        _hear(id, r);
      case _Kind.ping:
        final said = r.exact();
        _post(
          id,
          (_begin(_Kind.pong)
                ..exact(said)
                ..exact(_now))
              .take(),
        );
        _timePeer(peer);
      case _Kind.pong:
        final ping = _now - r.exact();
        if (ping >= 0) _setPing(_players[id], ping);
      case _Kind.input:
        final said = r.exact();
        if (said > peer.lastSaid) {
          peer
            ..lastSaid = said
            ..lastSaidAt = _now;
        }
        _timePeer(peer);
        if (!_isPaused) onInput?.call(id, r);
      default:
        throw const NetFormatException('not for the host');
    }
  }

  /// Asks a client for an answer, to know its ping.
  void _timePeer(_Peer peer) {
    if (_now - peer.askedAt < 1) return;
    peer.askedAt = _now;
    _post(peer.id, (_begin(_Kind.ping)..exact(_now)).take());
  }

  void _welcome(_Peer peer, NetReader r) {
    if (r.uint() != _protocol || r.text() != game || r.uint() != version) {
      return _refuse(peer.id, NetProblem.otherVersion);
    }
    if (_players.length >= maxPlayers) {
      return _refuse(peer.id, NetProblem.full);
    }
    final player = NetPlayer._(peer.id, cleanName(r.text(256)));
    peer.ready = true;
    _players[player.id] = player;
    final w = _begin(_Kind.welcome)
      ..uint(player.id)
      ..exact(_now);
    _writePlayers(w);
    _post(peer.id, w.take());
    for (final other in _ready) {
      if (other == peer) continue;
      final w = _begin(_Kind.players);
      _writePlayers(w);
      _post(other.id, w.take());
    }
    onJoined?.call(player);
    notifyListeners();
  }

  void _writePlayers(NetWriter w) {
    w.uint(_players.length);
    for (final p in players) {
      w
        ..uint(p.id)
        ..text(p.name);
    }
  }

  void _readPlayers(NetReader r) {
    final now = <int, String>{};
    for (var i = r.uint(1024); i > 0; i--) {
      now[r.uint()] = cleanName(r.text(256));
    }
    for (final id in [..._players.keys]) {
      if (now.containsKey(id)) continue;
      final gone = _players.remove(id)!;
      onLeft?.call(gone);
    }
    for (final MapEntry(key: id, value: name) in now.entries) {
      if (_players.containsKey(id)) continue;
      final player = _players[id] = NetPlayer._(id, name);
      if (id != _me) onJoined?.call(player);
    }
    notifyListeners();
  }

  void _fromHost(Uint8List bytes) {
    _heardAt = _now;
    final r = NetReader(bytes), kind = _kindOf(r);
    if (kind == _Kind.refused) {
      final why = r.byte();
      return _end(
        why < NetProblem.values.length
            ? NetProblem.values[why]
            : NetProblem.refused,
      );
    }
    if (_state == NetState.joining) {
      if (kind != _Kind.welcome) return;
      _me = r.uint();
      _state = NetState.on;
      _keepTime(r.exact());
      return _readPlayers(r);
    }
    switch (kind) {
      case _Kind.players:
        _readPlayers(r);
      case _Kind.message:
        _hear(0, r);
      case _Kind.ping:
        _post(0, (_begin(_Kind.pong)..exact(r.exact())).take());
      case _Kind.pong:
        final said = r.exact();
        _keepTime(r.exact());
        if (_now >= said) _setPing(_players[0], _now - said);
      case _Kind.state:
        final at = r.exact();
        _keepTime(at);
        final said = r.exact(), held = r.number();
        final ping = _now - said - held;
        if (said > 0 && ping >= 0) _setPing(_players[0], ping);
        if (!_isPaused) onState?.call(at, r);
      default:
        break;
    }
  }

  void _setPing(NetPlayer? player, double ping) {
    if (player == null) return;
    player._ping = player._ping == 0
        ? ping
        : player._ping + (ping - player._ping) * 0.1;
  }

  /// The host's clock was at [host] when it sent what just came. The one
  /// that came fastest says most: later ones pull it back only slowly.
  void _keepTime(double host) {
    final now = host - _now, had = _offset;
    _offset = had == null || now > had ? now : had + (now - had) * 0.02;
  }

  void _hear(int from, NetReader r) {
    final message = NetMessage(r.text(256), from, r);
    final heard = _heard[message.name];
    if (heard != null) return heard(message);
    if (_early.length >= 64) _early.removeAt(0);
    _early.add(message);
  }

  NetWriter _begin(_Kind kind) => _writer
    ..clear()
    ..byte(kind.index);

  static _Kind _kindOf(NetReader r) {
    final kind = r.byte();
    return kind < _Kind.values.length
        ? _Kind.values[kind]
        : throw const NetFormatException('an unknown kind of message');
  }

  void _post(int to, Uint8List bytes, {bool reliable = true}) {
    _sent += bytes.length;
    _transport.send(to, bytes, reliable: reliable);
  }

  void _refuse(int id, NetProblem why) {
    _post(id, (_begin(_Kind.refused)..byte(why.index)).take());
    _gone(id, drop: true);
  }

  void _gone(int id, {bool drop = false}) {
    if (_peers.remove(id) == null) return;
    if (drop) _transport.drop(id);
    final player = _players.remove(id);
    if (player == null) return;
    for (final other in _ready) {
      final w = _begin(_Kind.players);
      _writePlayers(w);
      _post(other.id, w.take());
    }
    onLeft?.call(player);
    notifyListeners();
  }

  void _end(NetProblem why) {
    if (_state == NetState.over) return;
    _state = NetState.over;
    _problem = why;
    stopRunning();
    notifyListeners();
    unawaited(_transport.close());
  }

  /// Leaves the game; on the host, it is over for everyone.
  Future<void> leave() async {
    if (_state != NetState.over) {
      _state = NetState.over;
      _problem = NetProblem.left;
      stopRunning();
      notifyListeners();
    }
    await _transport.close();
  }

  /// [name] as it is shown: no control characters, at most 32 characters.
  static String cleanName(String name) {
    final clean = String.fromCharCodes(
      name.runes.where((c) => c >= 32 && c != 127).take(32),
    ).trim();
    return clean.isEmpty ? 'Player' : clean;
  }

  @override
  void dispose() {
    stopRunning();
    if (_state != NetState.over) unawaited(leave());
    super.dispose();
  }
}

enum _Kind {
  hello,
  welcome,
  refused,
  players,
  message,
  ping,
  pong,
  input,
  state,
}

/// A connection to the host.
class _Peer {
  _Peer(this.id, double now) : heardAt = now;

  final int id;
  bool ready = false;
  double heardAt, lastSaid = 0, lastSaidAt = 0;
  double askedAt = double.negativeInfinity;
}
