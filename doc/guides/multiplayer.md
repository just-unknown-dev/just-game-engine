# Multiplayer

_Gameplay_ · Players on several devices in one game, over Wi-Fi or the internet: a host, shared entities, a character that moves at once, messages, and trying it on a bad line.

One player's device is the **host**. Its world is the real one: it decides who is hit and who has won. The others see that world and send what their player presses. When the host leaves, the game is over.

| Class | What it does |
|---|---|
| `NetTransport` | How bytes get from one device to another: `NetLan`, `NetRelay`, `NetMemory` |
| `NetSession` | Who plays, messages, pings, the host's time |
| `NetSystem` | Keeps every player's world like the host's |

## Host and join

On the same Wi-Fi:

```dart
// One device:
final session = await NetSession.host(
  await NetLan.host(game: 'com.me.tag', name: "Ana's game"),
  game: 'com.me.tag',
  version: 1,
  name: 'Ana',
  maxPlayers: 4,
);

// Another:
final rooms = await NetLan.find(game: 'com.me.tag').first;
final session = await NetSession.join(
  await NetLan.join(rooms.first.address, port: rooms.first.port),
  game: 'com.me.tag',
  version: 1,
  name: 'Bo',
);
```

Only the same `game` and `version` play together: raise `version` when an update changes what is sent. A `NetException` says in `reason` why a game was not joined, for you to put in words.

`session.players` is who is there, and `session` tells its listeners when that changes. In a lobby, with no world running yet, call `session.run()`.

## Share a world

Add a `NetSystem` on every device, with the same spawners, `sync`s and `controls`:

```dart
final net = NetSystem(session)
  ..spawner('player', (world, spawn) => world.createEntityWithComponents([
        TransformComponent(),
        CircleShapeComponent(radius: 20),
        PlayerHealth(),
      ]))
  ..sync<PlayerHealth>(
    write: (w, health) => w.uint(health.left),
    read: (r, health) => health.left = r.uint(),
  );
engine.world.addSystem(net);
```

Then the host makes things, and they are made everywhere:

```dart
if (session.isHost) {
  void welcome(NetPlayer p) => net.spawn('player', owner: p.id);
  session.players.forEach(welcome);
  session.onJoined = welcome;
}
```

- The transform is sent by itself; `sync` says what else is. Both only when they change: a thing at rest costs nothing.
- Destroy an entity on the host and it is destroyed everywhere. What belongs to a player goes when they leave, unless it was spawned with `stays: true`.
- `data:` writes something for the spawner, such as a colour; it reads it from `spawn.data`.
- What the level's file has on every device (a door, a lift) is not spawned: `net.share(door, as: 'door')` on each says they are the same one.
- Only the host's physics counts. In a spawner, give an entity its body `if (spawn.isHost)`.
- After you move something in one go (a teleporter, a new round), call `jumped()` on its `NetObjectComponent`, or the others see it glide there.

## Move your own character

A message to the host and back takes a tenth of a second: too long to wait for after a press. With `controls` the player's own character moves at once, and the host does the same with the same input a moment later. Where the two differ, the host is right, and the character is eased over there.

```dart
net.controls<Offset>(
  read: () => Offset(stick.x, stick.y),
  write: (w, move) => w..number(move.dx)..number(move.dy),
  decode: (r) => Offset(r.number(), r.number()),
  move: (entity, move, dt) {
    final way = move.distance > 1 ? move / move.distance : move;
    final at = entity.getComponent<TransformComponent>()!.position;
    at.x += way.dx * speed * dt;
    at.y += way.dy * speed * dt;
  },
);
```

`move` runs on both, and again for what the host has not answered yet, so:

- it moves the character itself, walls included, and does not leave it to a physics body;
- from the same start it always does the same: no dice, no clock;
- what else it goes by, such as a speed or whether the character stands, is a component that is `sync`ed;
- it checks the input, as `way` does above. Another player's input is their device's word, and a changed app can send anything. How often it is called is counted by the host.

Shooting and picking up are the host's to decide: put the button in the input, or send a message.

## Pause

A paused world (`engine.time.timeScale = 0`, or Pause in the editor) stands still on that device alone. The session goes on without it: nobody is lost and messages still come, but nothing in the paused world changes until it goes on.

When the host pauses, nothing happens for anyone, so tell the others: send a message, and show it. A phone stops an app that is put away. After ten seconds unheard (`session.silence`) that player is gone, or the game is over when it was the host.

## Messages

For what happens now and then. They always arrive, and in order:

```dart
session.on('shout', (m) {
  final text = m.data.text(200);
  show('${session.player(m.from)?.name}: $text');
});
session.send('shout', (w) => w.text('Over here!'));
```

A client's message goes to the host alone; the host's to everyone, or to one player with a third argument. Read what was written, in the same order, and check it: `text` and `block` take the most bytes you accept.

## Over the internet

Phones can't reach each other over the internet by themselves. A **relay** they can both reach hands on what they send. It comes with the engine, in the package's `relay` folder, and needs only Dart:

```text
RELAY_KEY=some-long-key dart run bin/relay.dart --port 8787
```

A `Dockerfile` is beside it. Put it behind something that speaks TLS and connect with `wss://` (iPhones, Android and web pages want that), and start it with `--trust-proxy --address 127.0.0.1` there. Only games that know the `RELAY_KEY` get in (`NetRelay`'s `key`), unless you start it with `--open`; since the key is in your app, it keeps strangers' games out, not a determined person.

```dart
final server = Uri.parse('wss://relay.example.com');
final transport = await NetRelay.host(server, key: key, maxPlayers: 4);
show('Others join with ${transport.room}'); // five letters

final transport = await NetRelay.join(server, 'KWMRT', key: key);
```

The traffic is what a relay costs. Two players who move all the time make about 2 kB a second in all, and 8 kB with twenty moving things around them; with what the network adds to each message, some 15 to 40 MB an hour, in and out of the relay each.

To find players for each other, `JustCloudMatch`, in the next [`just_game_services`](https://pub.dev/packages/just_game_services) (0.3.0, not out yet), asks Just Cloud Services for somebody who plays about as well, or a friend, and answers with a `NetSession` they are both in.

## On each platform

| Platform | What it takes |
|---|---|
| Android | `INTERNET` in `AndroidManifest.xml`. For Wi-Fi play, plain connections: `android:usesCleartextTraffic="true"`, or a network security config |
| iPhone, iPad | `NSLocalNetworkUsageDescription` in `Info.plist` for Wi-Fi play. Finding games by themselves needs Apple's multicast entitlement; without it let players type the address |
| macOS | The sandbox's `network.client` and `network.server` entitlements |
| Windows | It asks once whether the game may use the network |
| Web | Can join, not host over Wi-Fi or find games. It can host through a relay |

`NetLan.addresses()` is what a host tells the others when their network doesn't let devices find each other.

## Try it on a bad line

On one computer everything is there at once, and every game looks fine. `NetTrouble` makes it a phone on a train:

```dart
final transport = NetTrouble(
  await NetLan.join('127.0.0.1'),
  delay: 0.08, // seconds, each way
  jitter: 0.03,
);
```

In a test, `NetMemory` is a whole network without sockets, and you step both worlds yourself:

```dart
final network = NetMemory();
final host = await NetSession.host(network.host, name: 'Ana');
final guest = await NetSession.join(network.join(), name: 'Bo', wait: false);
```

`NetSystem.showLate` is how late the others' things are shown, 0.1 seconds unless you say otherwise. Raise it when they stutter on a bad line; lower it for a game on Wi-Fi.

## What it does not do

- The game does not move to another host when the host leaves.
- The host's player could cheat: nobody checks the host. For prizes or ranked play, run the host on a server of yours.
- It is made for up to about eight players and a few hundred moving things.
