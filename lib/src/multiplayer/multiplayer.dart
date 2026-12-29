/// Multiplayer
///
/// Players on several devices in one game. One of them is the host: its
/// world is the real one. [NetSession] is who is there, the messages
/// between them and the time they share; [NetSystem] keeps the others'
/// worlds like the host's, and lets each player's own character move at
/// once. How they reach each other is a [NetTransport]: [NetLan] over
/// Wi-Fi, [NetRelay] over the internet, [NetMemory] in a test, any of them
/// made worse with [NetTrouble].
library;

export 'net_lan.dart';
export 'net_memory.dart';
export 'net_object_component.dart';
export 'net_relay.dart';
export 'net_session.dart';
export 'net_system.dart';
export 'net_transport.dart';
export 'net_trouble.dart';
export 'net_wire.dart';
