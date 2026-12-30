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
    this.unsentBytes = 1024 * 1024,
    this.connections = 2000,
    this.missesPerMinute = 30,
    this.roomLife = const Duration(hours: 4),
    this.emptyRoomLife = const Duration(minutes: 15),
    this.patience = const Duration(seconds: 10),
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

  /// What may wait for somebody who does not take it.
  final int unsentBytes;

  /// Connections at once, before they have said anything too.
  final int connections;

  /// Wrong keys and rooms that are not there, from one address in a minute.
  final int missesPerMinute;

  /// After this a room is closed.
  final Duration roomLife;

  /// After this it is, when nobody ever came.
  final Duration emptyRoomLife;

  /// How long somebody may take to say who they are, or to take what is
  /// sent to them.
  final Duration patience;
}

/// A relay that is running.
class Relay {
  Relay._(this._socket, this.key, this.limits, this.trustProxy) {
    _server = HttpServer.listenOn(_Door(_socket, _enter))
      ..idleTimeout = limits.patience;
    _minute = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _misses.clear(),
    );
  }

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
    final socket = await ServerSocket.bind(address, port);
    final relay = Relay._(socket, key, limits, trustProxy);
    relay._server.listen(relay._meet, onError: (Object _) {});
    return relay;
  }

  final ServerSocket _socket;
  late final HttpServer _server;
  late final Timer _minute;

  /// What a game has to know; empty for none.
  final String key;

  /// What it allows.
  final RelayLimits limits;

  /// See [start].
  final bool trustProxy;

  final Map<String, _Room> _rooms = {};
  final Map<String, int> _from = {};
  final Map<String, int> _misses = {};

  /// Everyone connected, by the address and port they are at.
  final Map<String, _Gate> _gates = {};
  final Random _random = Random.secure();

  /// Connections now, before they are anywhere too.
  int get connections => _gates.length;

  /// Where it listens.
  int get port => _socket.port;

  /// Rooms, and everyone in them, now.
  int get rooms => _rooms.length;
  int get players =>
      _rooms.values.fold(0, (sum, r) => sum + 1 + r.others.length);

  /// Somebody knocks: null when there is no room for more.
  _Gate? _enter(Socket socket) {
    try {
      final at = '${socket.remoteAddress.address}:${socket.remotePort}';
      if (_gates.length >= limits.connections) {
        socket.destroy();
        return null;
      }
      late final _Gate gate;
      return _gates[at] = gate = _Gate(socket, limits, () {
        // Not one that came to the same place after it.
        if (identical(_gates[at], gate)) _gates.remove(at);
      });
    } on Object {
      // Gone before it was there.
      socket.destroy();
      return null;
    }
  }

  Future<void> _meet(HttpRequest request) async {
    final info = request.connectionInfo;
    final gate = _gates['${info?.remoteAddress.address}:${info?.remotePort}'];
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
      if (gate == null ||
          (_from[from] ?? 0) >= limits.perAddress ||
          (_misses[from] ?? 0) >= limits.missesPerMinute) {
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
        _Member(this, socket, gate, from).listen(() => _free(from));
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
    if (!_same(r.text(256), key)) {
      _missed(member.from);
      return _No.refused;
    }
    final most = r.uint();
    if (!isHost) {
      final room = _rooms[code] ?? _rooms[code.toUpperCase()];
      if (room == null) {
        _missed(member.from);
        return _No.noRoom;
      }
      if (room.others.length + 1 >= room.most) return _No.full;
      member
        ..room = room
        ..id = ++room.last;
      room.others[member.id] = member;
      room.host.gate.share = room.others.length;
      if (room.last == 1) {
        room.life?.cancel();
        room.life = Timer(limits.roomLife, () => _close(room));
      }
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
    room.life = Timer(limits.emptyRoomLife, () => _close(room));
    member.tell(_opened, code: code);
    return null;
  }

  void _missed(String from) => _misses[from] = (_misses[from] ?? 0) + 1;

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
      room.host.gate.share = max(1, room.others.length);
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
    _minute.cancel();
    await _server.close(force: true);
    await _socket.close();
    for (final g in [..._gates.values]) {
      g.destroy();
    }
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
  _Member(this._relay, this._socket, this.gate, this.from);

  final Relay _relay;
  final WebSocket _socket;
  final _Gate gate;

  /// The address it is from.
  final String from;
  _Room? room;
  int id = 0;
  bool _greeted = false, _closing = false;

  /// What was given to the socket, and may not have gone out yet.
  int _given = 0;

  /// Bytes it may still send now.
  late double _may = _relay.limits.bytesPerSecond * 4;
  final Stopwatch _since = Stopwatch()..start();

  void listen(void Function() gone) {
    _socket
      ..pingInterval = const Duration(seconds: 10)
      ..listen(
        (data) {
          try {
            data is List<int> ? _heard(Uint8List.fromList(data)) : close();
          } on Object {
            // Nonsense, or anything else: it is for one to go, not for all.
            close();
          }
        },
        onError: (Object _) {},
        onDone: () {
          _closing = true;
          _relay._leave(this);
          gone();
        },
      );
  }

  void _heard(Uint8List bytes) {
    if (_closing) return;
    gate.whole();
    final limits = _relay.limits;
    if (bytes.length > limits.messageBytes) return close();
    final room = this.room, isHost = room != null && room.host == this;
    final each = isHost ? max(1, room.others.length) : 1;
    final rate = limits.bytesPerSecond * each;
    _may = min(_may + rate * _since.elapsedMicroseconds / 1e6, rate * 4.0);
    _since.reset();
    // Each costs something to hand on, however small.
    _may -= bytes.length + 64;
    if (_may < 0) return close();

    final r = _Reader(bytes);
    if (!_greeted) {
      _greeted = true;
      gate.known();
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
      gate.share = max(1, room.others.length);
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
    // `readyState` is open for a while after a close from here.
    if (_closing || _socket.readyState != WebSocket.open) return;
    // What went out besides (a pong) is no credit for later.
    if (_given < gate.passed) _given = gate.passed;
    _given += bytes.length;
    if (_given - gate.passed > _relay.limits.unsentBytes) {
      gate.destroy();
      return close();
    }
    _socket.add(Uint8List.fromList(bytes));
  }

  void close() {
    if (_closing) return;
    _closing = true;
    gate.leaving();
    unawaited(_socket.close().catchError((Object _) => null));
  }
}

/// Where the relay listens, with a [_Gate] around everyone who comes.
class _Door extends StreamView<Socket> implements ServerSocket {
  _Door(this._socket, _Gate? Function(Socket) enter)
    : super(_socket.map(enter).where((g) => g != null).cast<Socket>());

  final ServerSocket _socket;

  @override
  InternetAddress get address => _socket.address;

  @override
  int get port => _socket.port;

  @override
  Future<ServerSocket> close() => _socket.close();
}

/// A connection, with an eye on what comes and goes before anything else
/// sees it: the WebSocket keeps a message's pieces, however many, till it
/// has the last, and an answer to every ping, till it is taken.
class _Gate extends StreamView<Uint8List> implements Socket {
  factory _Gate(Socket socket, RelayLimits limits, void Function() gone) {
    late final _Gate gate;
    late final StreamSubscription<Uint8List> coming;
    final inside = StreamController<Uint8List>(sync: true);
    inside
      ..onListen = () {
        coming = socket.listen(
          (bytes) {
            if (gate._takes(bytes.length) && !inside.isClosed) {
              inside.add(bytes);
            }
          },
          onError: (Object e, StackTrace s) {
            if (!inside.isClosed) inside.addError(e, s);
          },
          onDone: () {
            if (!inside.isClosed) unawaited(inside.close());
          },
        );
        gate._coming = coming;
      }
      ..onPause = (() => coming.pause())
      ..onResume = (() => coming.resume())
      ..onCancel = (() => coming.cancel());
    gate = _Gate._(socket, limits, inside, gone);
    void end([Object? _]) => gate._end();
    socket.done.then(end, onError: end);
    return gate;
  }

  _Gate._(this._socket, this._limits, this._inside, this._gone)
    : super(_inside.stream) {
    _patience = Timer(_limits.patience, destroy);
  }

  final Socket _socket;
  final RelayLimits _limits;
  final StreamController<Uint8List> _inside;
  final void Function() _gone;
  StreamSubscription<Uint8List>? _coming;
  Timer? _patience, _stuck;

  /// Whom it sends for: a host, all who are in its room.
  int share = 1;

  /// Bytes that went out.
  int passed = 0;

  /// Bytes since the last whole message.
  int _pieces = 0;
  late double _may = _most;
  final Stopwatch _since = Stopwatch()..start();

  // Twice what the messages may be, for all there is around them.
  double get _rate => _limits.bytesPerSecond * 2.0 * share;
  double get _most => _rate * 4 + _limits.messageBytes + 16 * 1024;

  bool _takes(int bytes) {
    _may = min(_may + _rate * _since.elapsedMicroseconds / 1e6, _most);
    _since.reset();
    _may -= bytes;
    _pieces += bytes;
    if (_may >= 0 && _pieces <= _limits.messageBytes + 64 * 1024) return true;
    destroy();
    return false;
  }

  /// A message came whole.
  void whole() => _pieces = 0;

  /// It said who it is.
  void known() => _patience?.cancel();

  /// It was told to go: it need not agree.
  void leaving() {
    _patience?.cancel();
    _patience = Timer(const Duration(seconds: 3), destroy);
  }

  void _end() {
    _patience?.cancel();
    _stuck?.cancel();
    _gone();
  }

  // The socket's `done` never comes after this.
  @override
  void destroy() {
    _end();
    _socket.destroy();
    // Whoever is not listened to is not heard to go.
    scheduleMicrotask(() {
      if (!_inside.isClosed) unawaited(_inside.close());
    });
  }

  @override
  Future<dynamic> addStream(Stream<List<int>> stream) {
    late final StreamSubscription<List<int>> from;
    final to = StreamController<List<int>>(sync: true);
    var waits = false;
    to
      ..onListen = () {
        from = stream.listen(
          (bytes) {
            passed += bytes.length;
            to.add(bytes);
          },
          onError: to.addError,
          onDone: to.close,
        );
      }
      // Whoever does not take what is sent is not listened to either.
      ..onPause = () {
        from.pause();
        if (!waits) {
          waits = true;
          _coming?.pause();
          _stuck?.cancel();
          _stuck = Timer(_limits.patience, destroy);
        }
      }
      ..onResume = () {
        from.resume();
        if (waits) {
          waits = false;
          _coming?.resume();
          _stuck?.cancel();
        }
      }
      ..onCancel = () => from.cancel();
    return _socket.addStream(to.stream);
  }

  @override
  void add(List<int> data) {
    passed += data.length;
    _socket.add(data);
  }

  @override
  Encoding get encoding => _socket.encoding;
  @override
  set encoding(Encoding value) => _socket.encoding = value;
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _socket.addError(error, stackTrace);
  @override
  void write(Object? object) => _socket.write(object);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      _socket.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => _socket.writeCharCode(charCode);
  @override
  void writeln([Object? object = '']) => _socket.writeln(object);
  @override
  Future<dynamic> flush() => _socket.flush();
  @override
  Future<dynamic> close() => _socket.close();
  @override
  Future<dynamic> get done => _socket.done;
  @override
  InternetAddress get address => _socket.address;
  @override
  InternetAddress get remoteAddress => _socket.remoteAddress;
  @override
  int get port => _socket.port;
  @override
  int get remotePort => _socket.remotePort;
  @override
  bool setOption(SocketOption option, bool enabled) =>
      _socket.setOption(option, enabled);
  @override
  Uint8List getRawOption(RawSocketOption option) =>
      _socket.getRawOption(option);
  @override
  void setRawOption(RawSocketOption option) => _socket.setRawOption(option);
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
