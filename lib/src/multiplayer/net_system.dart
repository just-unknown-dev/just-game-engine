/// One world on every device.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:just_dart/just_dart.dart' show Quaternion, Vector3;
import 'package:meta/meta.dart' show visibleForTesting;

import '../ecs/ecs.dart';
import 'net_object_component.dart';
import 'net_session.dart';
import 'net_wire.dart';

/// What a spawner is to make.
class NetSpawn {
  /// For `NetSystem`.
  const NetSpawn({
    required this.kind,
    required this.owner,
    required this.isMine,
    required this.isHost,
    required this.data,
  });

  /// The name the spawner was given by.
  final String kind;

  /// The player it belongs to; 0 for the host's and nobody's.
  final int owner;

  /// Whether it belongs to the player of this device.
  final bool isMine;

  /// Whether this device is the host, whose copy is the real one. Leave
  /// what only that one needs — a body that is pushed about, what hurts —
  /// out of the others.
  final bool isHost;

  /// What `NetSystem.spawn` was given with it, to be read in the same
  /// order.
  final NetReader data;
}

/// Makes the entity of a [NetSpawn], on every device.
typedef NetSpawner = Entity Function(World world, NetSpawn spawn);

/// Keeps every player's world like the host's.
///
/// What the host makes with [spawn] is made on every device by the
/// [spawner] of that name, moves as it moves there, and goes when it is
/// destroyed there. Of its components the transform is sent, and those
/// said with [sync], when they change.
///
/// A player's own character is moved with [controls]: at once on their own
/// device, and by the host, whose word counts. The others are shown
/// [showLate] seconds late, so there is always somewhere to move them to.
///
/// ```dart
/// final net = NetSystem(session)
///   ..spawner('player', (world, spawn) => world.createEntityWithComponents([
///         TransformComponent(),
///         CircleShapeComponent(radius: 20),
///       ]))
///   ..controls<Offset>(
///     read: () => stick,
///     write: (w, i) => w..number(i.dx)..number(i.dy),
///     decode: (r) => Offset(r.number(), r.number()),
///     move: (entity, input, dt) { /* move its transform */ },
///   );
/// engine.world.addSystem(net);
/// if (session.isHost) {
///   for (final p in session.players) net.spawn('player', owner: p.id);
///   session.onJoined = (p) => net.spawn('player', owner: p.id);
/// }
/// ```
class NetSystem extends System {
  /// Keeps the world like that of [session]'s host, [rate] times a second.
  NetSystem(
    this.session, {
    this.rate = 20,
    this.showLate = 0.1,
    this.smoothing = 0.1,
  });

  /// Who plays.
  final NetSession session;

  /// How often the host sends what changed, a second.
  final double rate;

  /// How late the others' things are shown, in seconds: two sends or more,
  /// so one that is lost or late is not seen.
  double showLate;

  /// How long it takes, in seconds, to ease the player's own character over
  /// to where the host has it, when it was somewhere else.
  double smoothing;

  @override
  int get priority => SystemPriorities.multiplayer;

  @override
  List<Type> get requiredComponents => const [NetObjectComponent];

  final Map<String, NetSpawner> _spawners = {};
  final List<_Sync> _syncs = [_TransformSync()];
  final Map<int, _Object> _objects = {};
  final Map<String, Entity> _shared = {};

  // The host's.
  int _nextId = 0, _seq = 0;
  double _sinceSent = 0;
  final Map<int, int> _gone = {};
  final Map<int, _Client> _clients = {};

  // The others'.
  int _applied = 0, _inputs = 0, _said = 0;
  double _shown = double.negativeInfinity;
  bool _sayNow = false;
  final List<_Pending> _pending = [];
  _Controls<Object?>? _controls;

  /// How [kind] is made, on every device: give each the same ones, before
  /// the first is spawned.
  void spawner(String kind, NetSpawner make) => _spawners[kind] = make;

  /// Has [T] of an entity sent when it changes. [write] puts what matters
  /// of it into bytes, [read] takes it out again into the others' own [T];
  /// the spawner gives them one. Say the same ones, in the same order, on
  /// every device.
  void sync<T extends Component>({
    required void Function(NetWriter writer, T component) write,
    required void Function(NetReader reader, T component) read,
  }) {
    if (_syncs.length >= 32) throw StateError('At most 31 kinds are synced.');
    _syncs.add(_ComponentSync<T>(write, read));
  }

  /// How a player moves what belongs to them.
  ///
  /// Each step [read] says what the player of this device does (the stick,
  /// the buttons), and [move] moves an entity of theirs by it — here at
  /// once, and on the host, where it counts. When the host's says something
  /// else, the entity is put there and moved again by everything done
  /// since: so [move] has to do the same each time from the same start, and
  /// do it all itself, not leave a body to physics. What else it goes by (a
  /// velocity, whether they stand) has to be synced ([sync]). Every device
  /// needs the same fixed step.
  ///
  /// [move] moves by the input alone: check in it what a player may do, for
  /// the input of others is their device's word.
  void controls<I>({
    required I Function() read,
    required void Function(NetWriter writer, I input) write,
    required I Function(NetReader reader) decode,
    required void Function(Entity entity, I input, double deltaTime) move,
  }) {
    _controls = _Controls<I>(read, write, decode, move);
  }

  // ── The host's calls. ───────────────────────────────────────────────────

  /// On the host: makes a [kind] everywhere, for the player [owner] (0 for
  /// nobody). [data] writes what its spawner reads. It goes when its owner
  /// leaves, unless it [stays].
  ///
  /// Destroy it as any entity: it goes everywhere.
  Entity spawn(
    String kind, {
    int owner = 0,
    bool stays = false,
    void Function(NetWriter writer)? data,
    Vector3? position,
  }) {
    if (!session.isHost) {
      throw StateError('Only the host spawns: send it a message.');
    }
    final w = NetWriter();
    data?.call(w);
    final bytes = w.take(), id = ++_nextId;
    final entity = _make(id, kind, owner, bytes, stays: stays);
    if (position != null) {
      entity.getComponent<TransformComponent>()
        ?..position.setFrom(position)
        ..settlePrevious();
    }
    _objects[id] = _Object(id, kind, owner, bytes, entity)..born = _seq + 1;
    return entity;
  }

  /// On every device: [entity], which the level has on each, is the same
  /// one everywhere, by the name [as]. The host's counts.
  void share(Entity entity, {required String as}) {
    _shared[as] = entity;
    if (!session.isHost) {
      for (final o in _objects.values) {
        if (o.isShared && o.kind == as) _meet(o, entity);
      }
      return;
    }
    final id = ++_nextId;
    entity.addComponent(NetObjectComponent(id: id, kind: as, stays: true));
    _objects[id] = _Object(id, as, 0, Uint8List(0), entity)
      ..born = _seq + 1
      ..isShared = true;
  }

  void _meet(_Object o, Entity entity) {
    o.entity = entity;
    entity.addComponent(
      NetObjectComponent(id: o.id, kind: o.kind, stays: true),
    );
  }

  /// The entity with the ID [id], the same on every device; null for none.
  Entity? entityOf(int id) => _objects[id]?.entity;

  /// The entities of the player [owner].
  Iterable<Entity> ownedBy(int owner) => [
    for (final o in _objects.values)
      if (o.owner == owner && !o.isShared && _isThere(o)) o.entity!,
  ];

  Entity _make(
    int id,
    String kind,
    int owner,
    Uint8List data, {
    bool stays = false,
  }) {
    final make = _spawners[kind];
    if (make == null) throw StateError('There is no spawner "$kind".');
    final entity = make(
      world,
      NetSpawn(
        kind: kind,
        owner: owner,
        isMine: owner == session.me,
        isHost: session.isHost,
        data: NetReader(data),
      ),
    );
    return entity..addComponent(
      NetObjectComponent(id: id, kind: kind, owner: owner, stays: stays),
    );
  }

  // ── Each step. ──────────────────────────────────────────────────────────

  @override
  void onAddedToWorld() {
    session
      ..stopRunning()
      ..onInput = _hearInput
      ..onState = _hearState;
  }

  @override
  void onRemovedFromWorld() {
    session
      ..onInput = null
      ..onState = null;
  }

  @override
  void update(double deltaTime) {
    if (session.isHost) {
      _sinceSent += deltaTime;
      if (_sinceSent >= 1 / rate - 1e-9) {
        _sinceSent = math.min(_sinceSent - 1 / rate, 1 / rate);
        // The world as the last step left it.
        _send();
      }
      session.update(deltaTime);
      _moveOthers(deltaTime);
    } else {
      for (final o in _objects.values) {
        if (_isThere(o)) {
          o.entity!.getComponent<TransformComponent>()?.capturePrevious();
        }
      }
      session.update(deltaTime);
    }
    if (session.state != NetState.on) return;
    _moveMine(deltaTime);
    if (!session.isHost) _show();
  }

  void _moveMine(double dt) {
    final controls = _controls;
    if (controls == null) return;
    final input = controls.read();
    if (session.isHost) {
      for (final o in _owned(0)) {
        _step(o, controls, input, dt);
      }
      return;
    }
    final w = NetWriter();
    controls.write(w, input);
    if (w.length > _mostInput) {
      throw StateError('An input is at most $_mostInput bytes.');
    }
    _pending.add(_Pending(++_inputs, w.take(), input, dt));
    // Two seconds nobody answered: the host won't take them all any more.
    if (_pending.length > _mostPending) _pending.removeAt(0);
    for (final o in _owned(session.me)) {
      final t = o.entity!.getComponent<TransformComponent>();
      final own = o.own;
      if (t == null || own == null) continue;
      own.pose.into(t, world.floatingOrigin);
      controls.move(o.entity!, input, dt);
      own.pose.from(t, world.floatingOrigin);
      own.ease(smoothing <= 0 ? 0 : math.exp(-dt * 3 / smoothing));
      own.show(t, world.floatingOrigin);
    }
    // Two steps at a time: half the messages for a sixtieth of a second.
    _sayNow = !_sayNow;
    if (_sayNow) return;
    final say = [
      for (final p in _pending)
        // On a line that loses some, those not known to have come again.
        if (session.canLose
            ? p.number > _inputs - _saidAgain
            : p.number > _said)
          p,
    ];
    if (say.isEmpty) return;
    _said = _inputs;
    session.sendInput((w) {
      w
        ..uint(_applied)
        ..uint(say.first.number)
        ..byte(say.length);
      for (final p in say) {
        w.block(p.bytes);
      }
    });
  }

  static const _saidAgain = 12, _mostInput = 256, _mostPending = 120;

  void _step(_Object o, _Controls<Object?> controls, Object? input, double dt) {
    o.entity!.getComponent<TransformComponent>()?.capturePrevious();
    controls.move(o.entity!, input, dt);
  }

  Iterable<_Object> _owned(int owner) => [
    for (final o in _objects.values)
      if (o.owner == owner && !o.isShared && _isThere(o)) o,
  ];

  bool _isThere(_Object o) {
    final entity = o.entity;
    return entity != null && identical(world.getEntity(entity.id), entity);
  }

  // ── The host: what the others do, and what they are told. ───────────────

  void _hearInput(int from, NetReader r) {
    final client = _clients.putIfAbsent(from, _Client.new);
    final has = r.uint(_seq);
    if (has > client.has) {
      client
        ..has = has
        ..unanswered = 0;
    }
    final first = r.uint(), controls = _controls;
    for (var i = 0, count = r.byte(); i < count; i++) {
      final bytes = r.block(_mostInput), number = first + i;
      if (number <= client.heard || controls == null) continue;
      client.heard = number;
      client.waiting.add((number, controls.decode(NetReader(bytes))));
      if (client.waiting.length > _mostWaiting) client.waiting.removeAt(0);
    }
  }

  static const _mostWaiting = 60;

  void _moveOthers(double dt) {
    final controls = _controls;
    for (final MapEntry(key: id, value: client) in _clients.entries) {
      // One step of theirs for each of the host's, and a few late ones: a
      // device that says it did more is not believed.
      client.credit = math.min(client.credit + 1.02, 30);
      var steps = client.waiting.length > 3 ? 2 : 1;
      while (steps-- > 0 && client.waiting.isNotEmpty && client.credit >= 1) {
        client.credit--;
        final (number, input) = client.waiting.removeAt(0);
        client.done = number;
        for (final o in _owned(id)) {
          _step(o, controls!, input, dt);
        }
      }
    }
  }

  void _send() {
    final seq = ++_seq;
    _clients.removeWhere((id, _) => session.player(id) == null);
    for (final o in [..._objects.values]) {
      if (_isThere(o) &&
          o.owner != 0 &&
          session.player(o.owner) == null &&
          !(o.entity!.getComponent<NetObjectComponent>()?.stays ?? false)) {
        world.destroyEntity(o.entity!);
      }
      if (!_isThere(o)) {
        _objects.remove(o.id);
        _gone[o.id] = seq;
        continue;
      }
      for (var i = 0; i < _syncs.length; i++) {
        final value = o.values[i] ??= _Value();
        _writer.clear();
        final has = _syncs[i].write(_writer, o.entity!, world.floatingOrigin);
        if (!has || value.isSame(_writer)) {
          value.run = 0;
          continue;
        }
        value
          ..bytes = _writer.take()
          ..changed = seq
          ..run += 1;
      }
    }
    var known = seq;
    for (final to in session.audience) {
      final client = _clients.putIfAbsent(to, _Client.new);
      known = math.min(known, client.has);
      _tell(to, client);
    }
    _gone.removeWhere((_, at) => at <= known);
  }

  final NetWriter _writer = NetWriter();

  /// Tells [to] everything that is not known to be there: said again until
  /// it says it has it, so nothing lost stays lost.
  void _tell(int to, _Client client) {
    client.sinceTold += 1 / rate;
    // It has not answered for a second: more would only wait in line too.
    if (client.unanswered > rate && client.sinceTold < 1) return;
    final gone = [
      for (final MapEntry(key: id, value: at) in _gone.entries)
        if (at > client.has) id,
    ];
    final news = [
      for (final o in _objects.values)
        if (o.born > client.has ||
            o.values.any((v) => v != null && v.changed > client.has))
          o,
    ];
    if (gone.isEmpty &&
        news.isEmpty &&
        client.toldDone == client.done &&
        client.sinceTold < 0.25) {
      return;
    }
    client
      ..unanswered += 1
      ..sinceTold = 0
      ..toldDone = client.done;
    session.sendState(to, (w) {
      w
        ..uint(_seq)
        ..number(1 / rate)
        ..uint(client.done)
        ..uint(gone.length);
      gone.forEach(w.uint);
      w.uint(news.length);
      for (final o in news) {
        final isNew = o.born > client.has;
        w
          ..uint(o.id)
          ..flag(isNew);
        if (isNew) {
          w
            ..text(o.kind)
            ..uint(o.owner)
            ..flag(o.isShared)
            ..flag(o.entity!.getComponent<NetObjectComponent>()?.stays ?? false)
            ..block(o.data);
        }
        var which = 0, bit = 1;
        for (final v in o.values) {
          if (v != null &&
              v.bytes != null &&
              (isNew || v.changed > client.has)) {
            which += bit;
          }
          bit *= 2;
        }
        w.uint(which);
        for (final v in o.values) {
          if (which.isOdd) {
            w
              ..uint(v!.run)
              ..block(v.bytes!);
          }
          which ~/= 2;
        }
      }
    });
  }

  // ── The others: what the host says. ─────────────────────────────────────

  void _hearState(double time, NetReader r) {
    final seq = r.uint();
    // An old one, late: the newer had all of it.
    if (seq <= _applied) return;
    final step = r.number(), done = r.uint();
    for (var i = r.uint(); i > 0; i--) {
      _objects[r.uint()]?.goneAt = time;
    }
    for (var i = r.uint(); i > 0; i--) {
      final id = r.uint();
      if (r.flag()) {
        final kind = r.text(), owner = r.uint();
        final isShared = r.flag(), stays = r.flag();
        final data = Uint8List.fromList(r.block());
        if (!_objects.containsKey(id)) {
          final o = _objects[id] = _Object(id, kind, owner, data, null)
            ..isShared = isShared;
          if (!isShared) {
            o.entity = _make(id, kind, owner, data, stays: stays);
            if (owner == session.me) o.own = _Own();
          } else if (_shared[kind] case final entity?) {
            _meet(o, entity);
          }
        }
      }
      final o = _objects[id];
      var which = r.uint();
      for (var at = 0; which > 0; at++, which ~/= 2) {
        if (which.isEven) continue;
        final run = r.uint();
        final bytes = Uint8List.fromList(r.block());
        if (at >= _syncs.length) {
          throw const NetFormatException('a component nobody synced');
        }
        if (o != null) _news(o, at, time, run * step, bytes);
      }
    }
    _applied = seq;
    _pending.removeWhere((p) => p.number <= done);
    _putRight();
  }

  /// What [at] of [o] was at the host's [time]; it had been changing for
  /// [moving] seconds.
  void _news(_Object o, int at, double time, double moving, Uint8List bytes) {
    final value = o.values[at] ??= _Value();
    value.bytes = bytes;
    if (at > 0) {
      value.late.add((time, bytes));
      return;
    }
    final pose = _Pose()..read(NetReader(bytes));
    if (o.poses.lastOrNull case final last?) {
      // It rested, then moved: it left when it did, not when last heard of.
      if (last.time < time - moving) {
        o.poses.add(_Pose.of(last)..time = time - moving);
      }
    }
    o.poses.add(pose..time = time);
    if (o.poses.length > 64) o.poses.removeAt(0);
  }

  /// Puts what this player moves where the host has it, and does what they
  /// did since again.
  void _putRight() {
    final controls = _controls;
    if (controls == null) return;
    for (final o in _owned(session.me)) {
      final own = o.own, t = o.entity!.getComponent<TransformComponent>();
      final last = o.poses.lastOrNull;
      if (own == null || t == null || last == null) continue;
      final origin = world.floatingOrigin;
      final before = own.known ? (_Pose.of(own.pose)..add(own)) : null;
      own.pose.setFrom(last);
      own.pose.into(t, origin);
      for (var i = 1; i < _syncs.length; i++) {
        if (o.values[i]?.bytes case final bytes?) {
          _syncs[i].read(NetReader(bytes), o.entity!);
          o.values[i]!.late.clear();
        }
      }
      for (final p in _pending) {
        controls.move(o.entity!, p.input, p.seconds);
      }
      own.pose.from(t, origin);
      own.pose.jumps = last.jumps;
      if (before == null || before.jumps != last.jumps) {
        own.clear();
        own.show(t, origin);
        t.settlePrevious();
      } else {
        own.from(before);
        own.show(t, origin);
      }
      own.known = true;
      if (o.poses.length > 1) o.poses.removeRange(0, o.poses.length - 1);
    }
  }

  /// Shows the others' things where they were [showLate] ago.
  void _show() {
    _shown = math.max(_shown, session.time - showLate);
    final origin = world.floatingOrigin;
    for (final o in [..._objects.values]) {
      if (o.goneAt <= _shown || (o.own != null && o.goneAt.isFinite)) {
        _objects.remove(o.id);
        if (_isThere(o)) world.destroyEntity(o.entity!);
        continue;
      }
      if (!_isThere(o)) continue;
      if (o.own != null && _controls != null) continue;
      for (var i = 1; i < o.values.length; i++) {
        final late = o.values[i]?.late;
        if (late == null) continue;
        Uint8List? now;
        while (late.isNotEmpty && (late.first.$1 <= _shown || !o.isShown)) {
          now = late.removeAt(0).$2;
        }
        if (now != null) _syncs[i].read(NetReader(now), o.entity!);
      }
      final t = o.entity!.getComponent<TransformComponent>();
      if (t == null || o.poses.isEmpty) continue;
      while (o.poses.length > 1 && o.poses[1].time <= _shown) {
        // Where it went at once, it is at once.
        if (o.poses[1].jumps != o.poses[0].jumps) o.jumped = true;
        o.poses.removeAt(0);
      }
      final a = o.poses[0], b = o.poses.elementAtOrNull(1);
      if (b == null || b.jumps != a.jumps || a.time >= _shown) {
        a.into(t, origin);
      } else {
        _between
          ..setFrom(a)
          ..toward(b, (_shown - a.time) / (b.time - a.time))
          ..into(t, origin);
      }
      if (!o.isShown || o.jumped) t.settlePrevious();
      o
        ..isShown = true
        ..jumped = false;
    }
  }

  final _Pose _between = _Pose();

  /// Where an entity of this player's is by the host's word and what they
  /// did since, without what is still eased over.
  @visibleForTesting
  Vector3? knownPosition(int id) => _objects[id]?.own?.pose.position;
}

/// A thing in every player's world.
class _Object {
  _Object(this.id, this.kind, this.owner, this.data, this.entity);

  final int id;
  final String kind;
  final int owner;
  final Uint8List data;
  Entity? entity;
  bool isShared = false;

  /// By what is synced: the transform first.
  final List<_Value?> values = List.filled(32, null);

  // The host's.
  int born = 0;

  // The others'.
  final List<_Pose> poses = [];
  double goneAt = double.infinity;
  bool isShown = false, jumped = false;

  /// For what this player moves.
  _Own? own;
}

/// One component of a thing.
class _Value {
  Uint8List? bytes;

  /// When it was last changed, and for how many sends in a row.
  int changed = 0, run = 0;

  /// What it was, not shown yet.
  final List<(double, Uint8List)> late = [];

  bool isSame(NetWriter w) {
    final had = bytes;
    return had != null && w.isSame(had);
  }
}

/// A player, for the host.
class _Client {
  /// The last state it has, and how many were sent since it said so.
  int has = 0, unanswered = 0;
  double sinceTold = 1;

  /// The last input heard, the last done, and the last it was told is done.
  int heard = 0, done = 0, toldDone = 0;
  final List<(int, Object?)> waiting = [];

  /// How many more steps it may take.
  double credit = 30;
}

/// What this player did, that the host has not said it did too.
class _Pending {
  _Pending(this.number, this.bytes, this.input, this.seconds);

  final int number;
  final Uint8List bytes;
  final Object? input;
  final double seconds;
}

class _Controls<I> {
  _Controls(this._read, this._write, this._decode, this._move);

  final I Function() _read;
  final void Function(NetWriter writer, I input) _write;
  final I Function(NetReader reader) _decode;
  final void Function(Entity entity, I input, double deltaTime) _move;

  I read() => _read();
  void write(NetWriter w, Object? input) => _write(w, input as I);
  I decode(NetReader r) => _decode(r);
  void move(Entity entity, Object? input, double dt) =>
      _move(entity, input as I, dt);
}

/// How one kind of component is sent.
abstract class _Sync {
  /// Writes that of [entity]; false when it has none.
  bool write(NetWriter w, Entity entity, FloatingOrigin origin);
  void read(NetReader r, Entity entity);
}

class _ComponentSync<T extends Component> extends _Sync {
  _ComponentSync(this._write, this._read);

  final void Function(NetWriter writer, T component) _write;
  final void Function(NetReader reader, T component) _read;

  @override
  bool write(NetWriter w, Entity entity, FloatingOrigin origin) {
    final component = entity.getComponent<T>();
    if (component != null) _write(w, component);
    return component != null;
  }

  @override
  void read(NetReader r, Entity entity) {
    final component = entity.getComponent<T>();
    if (component != null) _read(r, component);
  }
}

class _TransformSync extends _Sync {
  final _Pose _pose = _Pose();

  @override
  bool write(NetWriter w, Entity entity, FloatingOrigin origin) {
    final t = entity.getComponent<TransformComponent>();
    if (t == null) return false;
    _pose
      ..from(t, origin)
      ..jumps = entity.getComponent<NetObjectComponent>()?.jumps ?? 0
      ..write(w);
    return true;
  }

  /// Not used: poses are kept, and shown when it is their time.
  @override
  void read(NetReader r, Entity entity) {}
}

/// Where something is, in true coordinates.
class _Pose {
  _Pose();
  _Pose.of(_Pose other) {
    setFrom(other);
  }

  double time = 0;
  int jumps = 0;
  final Vector3 position = Vector3.zero(), scale = Vector3(1, 1, 1);

  /// Only turned about Z, by [angle]; else by [turn].
  bool planar = true;
  double angle = 0;
  final Quaternion turn = Quaternion.identity();

  void setFrom(_Pose o) {
    time = o.time;
    jumps = o.jumps;
    position.setFrom(o.position);
    scale.setFrom(o.scale);
    planar = o.planar;
    angle = o.angle;
    turn.setFrom(o.turn);
  }

  void from(TransformComponent t, FloatingOrigin origin) {
    origin.toTrue(t.position, position);
    scale.setFrom(t.scale);
    planar = t.isPlanar;
    angle = t.angle;
    t.rotationInto(turn);
  }

  void into(TransformComponent t, FloatingOrigin origin) {
    origin.toLocal(position, t.position);
    t.scale.setFrom(scale);
    if (planar) {
      t.setEuler(0, 0, angle);
    } else {
      t.setRotation(turn);
    }
  }

  /// [share] of the way to [b].
  void toward(_Pose b, double share) {
    position.setValues(
      position.x + (b.position.x - position.x) * share,
      position.y + (b.position.y - position.y) * share,
      position.z + (b.position.z - position.z) * share,
    );
    scale.setValues(
      scale.x + (b.scale.x - scale.x) * share,
      scale.y + (b.scale.y - scale.y) * share,
      scale.z + (b.scale.z - scale.z) * share,
    );
    if (planar && b.planar) {
      angle += _shortest(b.angle - angle) * share;
    } else {
      planar = false;
      turn.setSlerp(turn, b.turn, share);
    }
  }

  /// This, shown as far off as [own] still is.
  void add(_Own own) {
    position.add(own.off);
    angle += own.offAngle;
  }

  static const _flat = 1, _hasZ = 2, _scaled = 4, _turned = 8;

  void write(NetWriter w) {
    final is1 = scale.x == 1 && scale.y == 1 && scale.z == 1;
    w
      ..byte(
        (planar ? _flat : 0) |
            (position.z != 0 ? _hasZ : 0) |
            (is1 ? 0 : _scaled) |
            (planar && angle == 0 ? 0 : _turned),
      )
      ..byte(jumps)
      ..number(position.x)
      ..number(position.y);
    if (position.z != 0) w.number(position.z);
    if (!is1) {
      w
        ..number(scale.x)
        ..number(scale.y)
        ..number(scale.z);
    }
    if (!planar) {
      for (final part in [turn.x, turn.y, turn.z, turn.w]) {
        final whole = ((part + 1) * 32767).round().clamp(0, 65534);
        w
          ..byte(whole & 255)
          ..byte(whole >> 8);
      }
    } else if (angle != 0) {
      w.number(angle);
    }
  }

  void read(NetReader r) {
    final has = r.byte();
    jumps = r.byte();
    position.setValues(
      r.number(),
      r.number(),
      has & _hasZ != 0 ? r.number() : 0,
    );
    if (has & _scaled != 0) scale.setValues(r.number(), r.number(), r.number());
    planar = has & _flat != 0;
    if (!planar) {
      double part() => (r.byte() + r.byte() * 256) / 32767 - 1;
      turn
        ..setValues(part(), part(), part(), part())
        ..normalize();
    } else {
      angle = has & _turned != 0 ? r.number() : 0;
      turn.setRotationZ(angle);
    }
  }
}

double _shortest(double angle) =>
    angle - (angle / (2 * math.pi)).roundToDouble() * 2 * math.pi;

/// What this player moves: where it is, and how far off it is still shown,
/// so that being put right is not seen.
class _Own {
  final _Pose pose = _Pose();
  final Vector3 off = Vector3.zero();
  double offAngle = 0;
  bool known = false;

  void clear() {
    off.setValues(0, 0, 0);
    offAngle = 0;
  }

  /// Still shown where it was: [before].
  void from(_Pose before) {
    off
      ..setFrom(before.position)
      ..sub(pose.position);
    offAngle = pose.planar && before.planar
        ? _shortest(before.angle - pose.angle)
        : 0;
  }

  void ease(double left) {
    off.scale(left);
    offAngle *= left;
    if (off.lengthSquared < 1e-10) off.setValues(0, 0, 0);
    if (offAngle.abs() < 1e-5) offAngle = 0;
  }

  void show(TransformComponent t, FloatingOrigin origin) {
    pose.into(t, origin);
    t.position.add(off);
    if (offAngle != 0) t.angle += offAngle;
  }
}
