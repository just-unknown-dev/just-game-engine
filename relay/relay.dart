/// The relay of Just Game Engine's multiplayer (`NetRelay`): rooms, each
/// with a host and those who joined it, and what they send handed on. It
/// reads none of it, keeps none of it, and needs nothing but Dart.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// What a [Relay] allows.
class RelayLimits {
  /// The usual ones are for a small server.
  const RelayLimits({
    this.rooms = 500,
    this.players = 16,
    this.perAddress = 20,
    this.bytesPerSecond = 64 * 1024,
    this.messageBytes = 256 * 1024,
    this.roomLife = const Duration(hours: 4),
  });

  /// Rooms at once.
  final int rooms;

  /// Players in a room, the host one of them.
  final int players;

  /// Connections from one address at once.
  final int perAddress;

  /// What a player may send, on average; a host this for each of its
  /// players.
  final int bytesPerSecond;

  /// The longest message.
  final int messageBytes;

  /// After this a room is closed.
  final Duration roomLife;
}

/// A relay that is running.
class Relay {
  Relay._(this._server, this.key, this.limits, this.trustProxy);

  /// Starts one at [port] of [address] (0: any that is free). With a [key],
  /// only games that have it are let in. Behind a proxy that says whom a
  /// connection is from ([trustProxy], for TLS), its word is taken.
  static Future<Relay> start({
    Object address = '0.0.0.0',
    int port = 8787,
    String key = '',
    RelayLimits limits = const RelayLimits(),
    bool trustProxy = false,
  }) async {
    final server = await HttpServer.bind(address, port);
    final relay = Relay._(server, key, limits, trustProxy);
    server.listen(relay._meet, onError: (Object _) {});
    return relay;
  }

  final HttpServer _server;

  /// What a game has to know; empty for none.
  final String key;

  /// What it allows.
  final RelayLimits limits;

  /// See [start].
  final bool trustProxy;

  final Map<String, _Room> _rooms = {};
  final Map<String, int> _from = {};
  final Random _random = Random.secure();

  /// Where it listens.
  int get port => _server.port;

  /// Rooms, and everyone in them, now.
  int get rooms => _rooms.length;
  int get players =>
      _rooms.values.fold(0, (sum, r) => sum + 1 + r.others.length);

  Future<void> _meet(HttpRequest request) async {
    var from = request.connectionInfo?.remoteAddress.address ?? '';
    if (trustProxy) {
      // The proxy adds the one it saw at the end: those before are anyone's
      // word.
      final said = request.headers['x-forwarded-for']?.last.split(',').last;
      if (said != null) from = said.trim();
    }
    final response = request.response;
    try {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        // For whatever watches whether it is well.
        response
          ..statusCode = request.uri.path == '/' ? 200 : 404
          ..write('ok');
        return await response.close();
      }
      if ((_from[from] ?? 0) >= limits.perAddress) {
        response.statusCode = HttpStatus.tooManyRequests;
        return await response.close();
      }
      _from[from] = (_from[from] ?? 0) + 1;
      try {
        final socket = await WebSocketTransformer.upgrade(
          request,
          // Small and many: packing them costs more than it saves.
          compression: CompressionOptions.compressionOff,
        );
        _Member(this, socket).listen(() => _free(from));
      } on Object {
        _free(from);
      }
    } on Object {
      // Gone before it was there.
    }
  }

  void _free(String from) {
    final left = (_from[from] ?? 1) - 1;
    left <= 0 ? _from.remove(from) : _from[from] = left;
  }

  /// The first message: who it is and where it wants to be. Null when it
  /// is in, else why not.
  _No? _greet(_Member member, _Reader r) {
    if (r.byte() != 1) return _No.otherVersion;
    final isHost = r.byte() == 1;
    var code = r.text(64).trim();
    if (!_same(r.text(256), key)) return _No.refused;
    final most = r.uint();
    if (!isHost) {
      final room = _rooms[code] ?? _rooms[code.toUpperCase()];
      if (room == null) return _No.noRoom;
      if (room.others.length + 1 >= room.most) return _No.full;
      member
        ..room = room
        ..id = ++room.last;
      room.others[member.id] = member;
      member.tell(_opened, code: room.code);
      room.host.tell(_joined, peer: member.id);
      return null;
    }
    if (_rooms.length >= limits.rooms) return _No.refused;
    if (code.isEmpty) {
      do {
        code = [
          for (var i = 0; i < 5; i++)
            _letters[_random.nextInt(_letters.length)],
        ].join();
      } while (_rooms.containsKey(code));
    } else if (_rooms.containsKey(code)) {
      return _No.refused;
    }
    final room = _Room(code, member, min(max(most, 2), limits.players));
    member.room = _rooms[code] = room;
    room.life = Timer(limits.roomLife, () => _close(room));
    member.tell(_opened, code: code);
    return null;
  }

  /// Without letters that look alike, or make words.
  static const _letters = 'BCDFGHJKLMNPQRSTVWXZ';

  /// Not sooner done for a key that begins right.
  static bool _same(String a, String b) {
    final x = utf8.encode(a), y = utf8.encode(b);
    var differ = x.length ^ y.length;
    for (var i = 0; i < x.length && i < y.length; i++) {
      differ |= x[i] ^ y[i];
    }
    return differ == 0;
  }

  void _leave(_Member member) {
    final room = member.room;
    if (room == null) return;
    member.room = null;
    if (room.host == member) return _close(room);
    if (room.others.remove(member.id) != null) {
      room.host.tell(_left, peer: member.id);
    }
  }

  void _close(_Room room) {
    if (!identical(_rooms[room.code], room)) return;
    _rooms.remove(room.code);
    room.life?.cancel();
    for (final m in [room.host, ...room.others.values]) {
      m
        ..room = null
        ..close();
    }
    room.others.clear();
  }

  /// Stops, and closes every room.
  Future<void> stop() async {
    [..._rooms.values].forEach(_close);
    await _server.close(force: true);
  }
}

const _opened = 0, _refused = 1, _joined = 2, _left = 3, _data = 4, _drop = 5;

/// Why not, by its number: `NetRelay` reads the same.
// ignore: unused_field, 0 is a yes
enum _No { none, noRoom, full, otherVersion, refused }

class _Room {
  _Room(this.code, this.host, this.most);

  final String code;
  final _Member host;
  final int most;
  final Map<int, _Member> others = {};
  int last = 0;
  Timer? life;
}

class _Member {
  _Member(this._relay, this._socket);

  final Relay _relay;
  final WebSocket _socket;
  _Room? room;
  int id = 0;
  bool _greeted = false;
  Timer? _patience;

  /// Bytes it may still send now.
  late double _may = _relay.limits.bytesPerSecond * 4;
  final Stopwatch _since = Stopwatch()..start();

  void listen(void Function() gone) {
    // Whoever says nothing is not let stand in the door.
    _patience = Timer(const Duration(seconds: 10), close);
    _socket
      ..pingInterval = const Duration(seconds: 10)
      ..listen(
        (data) {
          try {
            data is List<int> ? _heard(Uint8List.fromList(data)) : close();
          } on FormatException {
            close();
          }
        },
        onError: (Object _) {},
        onDone: () {
          _patience?.cancel();
          _relay._leave(this);
          gone();
        },
      );
  }

  void _heard(Uint8List bytes) {
    final limits = _relay.limits;
    if (bytes.length > limits.messageBytes) return close();
    final room = this.room, isHost = room != null && room.host == this;
    final each = isHost ? max(1, room.others.length) : 1;
    final rate = limits.bytesPerSecond * each;
    _may = min(_may + rate * _since.elapsedMicroseconds / 1e6, rate * 4.0);
    _since.reset();
    _may -= bytes.length;
    if (_may < 0) return close();

    final r = _Reader(bytes);
    if (!_greeted) {
      _greeted = true;
      _patience?.cancel();
      final no = _relay._greet(this, r);
      if (no != null) {
        _send([_refused, no.index]);
        close();
      }
      return;
    }
    if (room == null) return;
    final kind = r.byte(), peer = r.uint();
    if (kind == _drop && isHost) {
      final other = room.others.remove(peer);
      other
        ?..room = null
        ..close();
    } else if (kind == _data) {
      final to = isHost ? room.others[peer] : room.host;
      to?._send([_data, ..._uint(isHost ? 0 : id), ...r.rest()]);
    }
  }

  void tell(int kind, {int peer = 0, String? code}) => _send([
    kind,
    if (code != null) ...[
      ..._uint(utf8.encode(code).length),
      ...utf8.encode(code),
    ] else
      ..._uint(peer),
  ]);

  void _send(List<int> bytes) {
    if (_socket.readyState == WebSocket.open) {
      _socket.add(Uint8List.fromList(bytes));
    }
  }

  void close() {
    _patience?.cancel();
    unawaited(_socket.close().catchError((Object _) => null));
  }
}

List<int> _uint(int value) {
  final bytes = <int>[];
  while (value >= 128) {
    bytes.add(value & 127 | 128);
    value >>= 7;
  }
  return bytes..add(value);
}

/// Reads what the engine's `NetWriter` wrote.
class _Reader {
  _Reader(this._bytes);

  final Uint8List _bytes;
  int _at = 0;

  int byte() => _at < _bytes.length
      ? _bytes[_at++]
      : throw const FormatException('cut short');

  int uint() {
    var value = 0;
    for (var shift = 0; shift < 49; shift += 7) {
      final b = byte();
      value |= (b & 127) << shift;
      if (b < 128) return value;
    }
    throw const FormatException('too long');
  }

  String text(int most) {
    final length = uint();
    if (length > most || _at + length > _bytes.length) {
      throw const FormatException('cut short');
    }
    final at = _at;
    _at += length;
    return utf8.decode(_bytes.sublist(at, _at), allowMalformed: true);
  }

  Uint8List rest() => Uint8List.sublistView(_bytes, _at);
}
