/// How bytes get from one player to another.
library;

import 'dart:typed_data';

/// Something that happened on a [NetTransport].
sealed class NetEvent {
  const NetEvent(this.peer);

  /// Whom it is about. The host is 0; the others count from 1.
  final int peer;
}

/// Somebody can be sent to. On a client that is the host alone.
class NetPeerJoined extends NetEvent {
  /// [peer] is there.
  const NetPeerJoined(super.peer);
}

/// Somebody is gone; on a client, the host, and so the game.
class NetPeerLeft extends NetEvent {
  /// [peer] is gone, for this [reason] when it is known.
  const NetPeerLeft(super.peer, [this.reason]);

  /// Why, in a word or two, for a log.
  final String? reason;
}

/// Bytes came.
class NetReceived extends NetEvent {
  /// [bytes] from [peer].
  const NetReceived(super.peer, this.bytes);

  /// What came.
  final Uint8List bytes;
}

/// A way for a host and its clients to send each other bytes. The host
/// reaches every client; a client reaches the host.
///
/// Things that happen are kept until they are asked for with [poll], so a
/// game deals with them in its own step and nowhere else. A transport of
/// your own (a console's network, WebRTC) implements this.
abstract class NetTransport {
  /// Whether this end is the host.
  bool get isHost;

  /// Whether what is sent can be lost or come out of order when it is not
  /// `reliable`. False for one that is always reliable.
  bool get canLose => false;

  /// Everything that happened since the last call, in order.
  List<NetEvent> poll();

  /// Sends [bytes] to [peer]. [reliable] bytes arrive, and in the order
  /// they were sent; others may be lost, for what a newer one replaces.
  /// Sending to somebody who is gone does nothing.
  void send(int peer, Uint8List bytes, {bool reliable = true});

  /// Sends [peer] away. Does nothing on a client.
  void drop(int peer);

  /// [seconds] went by: for a transport that keeps its own time.
  void update(double seconds) {}

  /// Leaves; on the host, for everyone.
  Future<void> close();
}

/// Why a game could not be hosted or joined.
class NetException implements Exception {
  /// With the [reason], and a [message] for a log.
  const NetException(this.reason, [this.message = '']);

  /// What went wrong, to say in words of the game's own.
  final NetProblem reason;

  /// More about it, for a log.
  final String message;

  @override
  String toString() => 'NetException: ${reason.name}. $message';
}

/// What can go wrong with a game with others.
enum NetProblem {
  /// The host, or the relay, was not reached.
  unreachable,

  /// There is no room with that code, or not any more.
  noRoom,

  /// Everybody the room takes is there.
  full,

  /// The other plays another game, or another version of it.
  otherVersion,

  /// The host, or the relay, said no.
  refused,

  /// This platform can't: a browser can join a game but not host one on
  /// Wi-Fi.
  unsupported,

  /// The connection was lost, or the host left.
  lost,

  /// This player left.
  left,
}
