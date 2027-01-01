// One world on every device: what the host makes, moves and destroys, and a
// character of one's own that moves at once and is put right unseen.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const step = 1 / 60;

class Health extends Component {
  int left = 100;
}

/// One device: a world, and what its player presses.
class Device {
  Device(this.session) {
    net = NetSystem(session)
      ..spawner('player', _player)
      ..spawner('rock', _player)
      ..sync<Health>(
        write: (w, h) => w.uint(h.left),
        read: (r, h) => h.left = r.uint(),
      )
      ..controls<double>(
        read: () => stick,
        write: (w, i) => w.number(i),
        decode: (r) => r.number(),
        move: (entity, input, dt) {
          final p = entity.getComponent<TransformComponent>()!.position;
          p.x = math.min(p.x + input.clamp(-1, 1) * 200 * dt, wall);
        },
      );
    world.addSystem(net);
  }

  static Entity _player(World world, NetSpawn spawn) =>
      world.createEntityWithComponents([
        TransformComponent(),
        Health(),
      ], name: '${spawn.kind}${spawn.data.isDone ? '' : spawn.data.uint()}');

  final NetSession session;
  final World world = World();
  late final NetSystem net;
  double stick = 0;

  /// Where nobody gets past: only the host's counts.
  double wall = double.infinity;

  double x(int id) =>
      net.entityOf(id)!.getComponent<TransformComponent>()!.position.x;
  int id(Entity e) => e.getComponent<NetObjectComponent>()!.id;
}

void go(List<Device> devices, double seconds, [void Function()? each]) {
  for (var i = 0; i < (seconds * 60).round(); i++) {
    for (final d in devices) {
      d.world.update(step);
    }
    each?.call();
  }
}

Future<(Device, Device)> two({
  double delay = 0,
  double jitter = 0,
  double loss = 0,
  bool hostsLine = false,
}) async {
  // What an end sends can be lost; what comes to it is only late.
  NetTransport bad(NetTransport end) =>
      NetTrouble(end, delay: delay, jitter: jitter, loss: loss);
  final network = NetMemory(), end = network.host;
  final host = Device(
    await NetSession.host(hostsLine ? bad(end) : end, name: 'Ana'),
  );
  final far = hostsLine ? network.join() : bad(network.join());
  final bo = Device(await NetSession.join(far, name: 'Bo', wait: false));
  go([host, bo], 1);
  expect(bo.session.state, NetState.on);
  return (host, bo);
}

void main() {
  test('what the host makes is everywhere, and goes everywhere', () async {
    final (host, bo) = await two();
    final rock = host.net.spawn(
      'rock',
      data: (w) => w.uint(5),
      position: Vector3(30, 40, 0),
    );
    final id = host.id(rock);
    go([host, bo], 0.5);
    final there = bo.net.entityOf(id)!;
    expect(there.name, 'rock5');
    expect(there.getComponent<TransformComponent>()!.position.y, 40);
    expect(there.getComponent<NetObjectComponent>()!.kind, 'rock');

    rock.getComponent<Health>()!.left = 12;
    rock.getComponent<TransformComponent>()!
      ..setEuler(0.3, 0.5, 1)
      ..scale.setValues(2, 2, 2);
    go([host, bo], 0.5);
    expect(there.getComponent<Health>()!.left, 12);
    final t = there.getComponent<TransformComponent>()!;
    expect(t.eulerX, closeTo(0.3, 1e-3));
    expect(t.eulerY, closeTo(0.5, 1e-3));
    expect(t.angle, closeTo(1, 1e-3));
    expect(t.scale.x, 2);

    // Who comes late has it all too.
    host.world.destroyEntity(rock);
    go([host, bo], 0.5);
    expect(bo.net.entityOf(id), isNull);
    expect(there.isAlive, isFalse);
  });

  test('who comes late, and who leaves', () async {
    final network = NetMemory();
    final host = Device(await NetSession.host(network.host, name: 'Ana'));
    final rock = host.net.spawn('rock', position: Vector3(7, 0, 0));
    go([host], 3);
    final bo = Device(
      await NetSession.join(network.join(), name: 'Bo', wait: false),
    );
    host.session.onJoined = (p) => host.net.spawn('player', owner: p.id);
    go([host, bo], 0.5);
    expect(bo.x(host.id(rock)), 7);
    final his = host.net.ownedBy(1).single;
    expect(bo.net.ownedBy(1), hasLength(1));
    await bo.session.leave();
    go([host], 0.5);
    expect(his.isAlive, isFalse);
    expect(rock.isAlive, isTrue);
  });

  test('what the level has on every device is one thing', () async {
    final (host, bo) = await two();
    Entity door(Device d) => d.world.createEntityWithComponents([
      TransformComponent(position: Vector3(1, 2, 0)),
    ]);
    final his = door(bo), hers = door(host);
    host.net.share(hers, as: 'door');
    go([host, bo], 0.3);
    // The level of the other loads later.
    bo.net.share(his, as: 'door');
    hers.getComponent<TransformComponent>()!.position.y = 90;
    go([host, bo], 0.5);
    expect(his.getComponent<TransformComponent>()!.position.y, 90);
  });

  test('a moving thing moves evenly over a bad line', () async {
    final (host, bo) = await two(
      delay: 0.08,
      jitter: 0.02,
      loss: 0.1,
      hostsLine: true,
    );
    // Late enough that two in a row may be lost.
    bo.net.showLate = 0.2;
    final rock = host.net.spawn('rock');
    final id = host.id(rock);
    // It rests first: it must not be seen to creep off before it goes.
    go([host, bo], 3);
    final p = rock.getComponent<TransformComponent>()!.position;
    var last = bo.x(id), most = 0.0, back = 0.0;
    final steps = <double>[];
    go([host, bo], 6, () {
      p.x += 120 * step;
      final now = bo.x(id), by = now - last;
      last = now;
      most = math.max(most, by);
      back = math.min(back, by);
      steps.add(by);
    });
    expect(back, greaterThan(-0.01));
    expect(most, lessThan(8), reason: '2 a step, a jump would be 6 or more');
    final rough = steps.skip(60).where((s) => (s - 2).abs() > 1).length;
    expect(rough / steps.length, lessThan(0.06));
    expect(p.x - bo.x(id), inInclusiveRange(20, 60));
    go([host, bo], 1);
    expect(bo.x(id), closeTo(p.x, 1e-3));
  });

  test('one that is put somewhere at once is not seen to glide', () async {
    final (host, bo) = await two(delay: 0.05);
    final rock = host.net.spawn('rock');
    final id = host.id(rock);
    go([host, bo], 1);
    rock.getComponent<TransformComponent>()!.position.x = 1000;
    rock.getComponent<NetObjectComponent>()!.jumped();
    final seen = <double>{};
    go([host, bo], 1, () => seen.add(bo.x(id)));
    expect(seen, {0.0, 1000.0});
  });

  test("a player's own moves at once, and is where the host has it", () async {
    final (host, bo) = await two(delay: 0.1, jitter: 0.02, loss: 0.1);
    final his = host.net.spawn('player', owner: 1);
    final id = host.id(his);
    go([host, bo], 1);
    bo.stick = 1;
    go([bo], step);
    expect(bo.x(id), greaterThan(3), reason: 'in the step it was pressed');
    var last = bo.x(id), worst = 0.0;
    go([host, bo], 3, () {
      final now = bo.x(id);
      worst = math.max(worst, (now - last - 200 * step).abs());
      last = now;
    });
    // Nothing is wrong, so nothing is put right.
    expect(worst, lessThan(1.5));
    expect(host.x(id), greaterThan(500));
    bo.stick = 0;
    go([host, bo], 2);
    expect(bo.x(id), closeTo(host.x(id), 0.1));
  });

  test('where the host says otherwise, it is eased over there', () async {
    final (host, bo) = await two(delay: 0.05);
    final id = host.id(host.net.spawn('player', owner: 1));
    go([host, bo], 1);
    host.wall = 100;
    bo.stick = 1;
    var back = 0.0, last = bo.x(id);
    go([host, bo], 2, () {
      back = math.min(back, bo.x(id) - last);
      last = bo.x(id);
    });
    expect(host.x(id), 100);
    // Ahead by what it did since, no more, and never thrown back.
    expect(bo.x(id), inInclusiveRange(100, 145));
    expect(back, greaterThan(-6));
    bo.stick = 0;
    go([host, bo], 1);
    expect(bo.x(id), closeTo(100, 0.1));
  });

  test('a device that says it did more than there was time for', () async {
    final (host, bo) = await two();
    final id = host.id(host.net.spawn('player', owner: 1));
    go([host, bo], 1);
    bo.stick = 1;
    // Its clock runs four times as fast.
    for (var i = 0; i < 180; i++) {
      go([bo], 4 * step);
      go([host], step);
    }
    // Three seconds, and the half second of late ones.
    expect(host.x(id), lessThan(200 * 3.7));
  });

  group('a pause', () {
    /// [running] play on, in real time; the others' worlds stand still.
    Future<void> wait(List<Device> running, double seconds) async {
      for (var i = 0; i < seconds * 50; i++) {
        go(running, step);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    for (final hostPauses in [true, false]) {
      test('of the ${hostPauses ? 'host' : 'guest'} loses nobody, '
          'and changes nothing', () async {
        final (host, bo) = await two();
        final id = host.id(host.net.spawn('player', owner: 1));
        go([host, bo], 1);
        final (still, on) = hostPauses ? (host, bo) : (bo, host);
        for (final d in [host, bo]) {
          d.session.silence = 0.8;
        }
        final heard = <String>[];
        still.session.on('unpause?', (m) => heard.add(m.data.text()));
        final was = still.x(id);
        bo.stick = 1;
        if (!hostPauses) host.net.spawn('rock');
        await wait([on], 1);
        on.session.send('unpause?', (w) => w.text('please'));
        await wait([on], 1);
        expect(host.session.players.length, 2);
        expect(bo.session.state, NetState.on);
        expect(heard, ['please']);
        expect(still.x(id), was);
        expect(still.world.entities.length, 1);

        // It goes on, and all is as the host has it.
        bo.stick = 0;
        go([host, bo], 3);
        expect(bo.x(id), closeTo(host.x(id), 0.1));
        expect(bo.world.entities.length, host.world.entities.length);
        await bo.session.leave();
        await host.session.leave();
      });
    }
  });

  test('things at rest cost nothing', () async {
    final (host, bo) = await two();
    for (var i = 0; i < 200; i++) {
      host.net.spawn('rock', position: Vector3(i * 10, 0, 0));
    }
    go([host, bo], 1);
    expect(bo.world.entities.length, 200);
    final before = host.session.bytesSent;
    go([host, bo], 10);
    expect(
      (host.session.bytesSent - before) / 10,
      lessThan(700),
      reason: 'an answer to the input, twenty times a second',
    );
  });

  test('true places are sent, whatever the origin is', () async {
    final (host, bo) = await two();
    final id = host.id(host.net.spawn('rock', position: Vector3(500, 0, 0)));
    go([host, bo], 0.5);
    bo.world.floatingOrigin.shift(Vector3(256, 0, 0));
    go([host, bo], 0.5);
    expect(bo.x(id), 244);
  });
}
