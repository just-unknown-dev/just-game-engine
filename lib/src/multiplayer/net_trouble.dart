/// A bad connection, to try a game on.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'net_transport.dart';

/// Makes a [NetTransport] as slow and unreliable as a real network, to try
/// a game on one computer the way its players will have it:
///
/// ```dart
/// final transport = NetTrouble(await NetLan.join(address),
///     delay: 0.08, jitter: 0.03, loss: 0.05);
/// ```
///
/// Around one end, it is what that end sends and what comes to it. What is
/// sent reliably is late, never lost: a lost one is sent again, so it and
/// everything after it comes [resend] seconds later.
class NetTrouble extends NetTransport {
  /// [inner] with every message [delay] seconds late, give or take
  /// [jitter], and a share of [loss] (0 to 1) lost.
  NetTrouble(
    this.inner, {
    this.delay = 0.05,
    this.jitter = 0.01,
    this.loss = 0,
    this.resend = 0.2,
    int seed = 0,
  }) : _random = math.Random(seed);

  /// The transport underneath.
  final NetTransport inner;

  /// How late a message is, each way, in seconds.
  double delay;

  /// How much later or sooner than [delay] it may be.
  double jitter;

  /// The share of messages lost, 0 to 1.
  double loss;

  /// How much later a reliable message comes that was lost at first.
  double resend;

  final math.Random _random;
  double _now = 0;
  int _count = 0;
  final List<_Late> _out = [], _in = [];
  final Map<int, double> _lastOut = {}, _lastIn = {};

  @override
  bool get isHost => inner.isHost;

  @override
  bool get canLose => loss > 0 || jitter > 0 || inner.canLose;

  /// When something sent now is there; null for never.
  double? _when(int peer, Map<int, double> last, {required bool reliable}) {
    var at = _now + delay + (_random.nextDouble() * 2 - 1) * jitter;
    final lost = _random.nextDouble() < loss;
    if (!reliable) return lost ? null : at;
    if (lost) at += resend;
    // In the order they were sent.
    return last[peer] = math.max(at, last[peer] ?? 0);
  }

  @override
  void update(double seconds) {
    _now += seconds;
    inner.update(seconds);
    for (final late in _due(_out)) {
      late.run();
    }
  }

  List<_Late> _due(List<_Late> of) {
    final due =
        [
          for (final l in of)
            if (l.at <= _now) l,
        ]..sort((a, b) {
          final by = a.at.compareTo(b.at);
          return by != 0 ? by : a.order.compareTo(b.order);
        });
    of.removeWhere((l) => l.at <= _now);
    return due;
  }

  @override
  List<NetEvent> poll() {
    for (final event in inner.poll()) {
      // Which kind it was is not known here: in order, as the reliable are,
      // unless the transport underneath loses some itself.
      final at = _when(event.peer, _lastIn, reliable: true)!;
      _in.add(_Late(at, _count++, event: event));
    }
    return [for (final late in _due(_in)) late.event!];
  }

  @override
  void send(int peer, Uint8List bytes, {bool reliable = true}) {
    final at = _when(peer, _lastOut, reliable: reliable);
    if (at == null) return;
    final copy = Uint8List.fromList(bytes);
    _out.add(
      _Late(
        at,
        _count++,
        send: () => inner.send(peer, copy, reliable: reliable),
      ),
    );
  }

  @override
  void drop(int peer) => _out.add(
    // After what was sent before.
    _Late(
      _when(peer, _lastOut, reliable: true)!,
      _count++,
      send: () => inner.drop(peer),
    ),
  );

  @override
  Future<void> close() => inner.close();
}

class _Late {
  _Late(this.at, this.order, {this.event, this.send});

  final double at;
  final int order;
  final NetEvent? event;
  final void Function()? send;

  void run() => send?.call();
}
