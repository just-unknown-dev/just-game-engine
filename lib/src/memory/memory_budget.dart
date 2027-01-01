import '../ecs/ecs.dart';

/// One thing a [MemoryPool] holds.
final class MemoryUse {
  /// [bytes] held by [name].
  const MemoryUse(this.name, this.bytes, {this.used = true});

  /// A file's path, or what it is.
  final String name;

  /// How much it holds.
  final int bytes;

  /// Whether the game uses it now; what it does not may be let go of.
  final bool used;
}

/// A kind of thing a game keeps in memory — its models, its sounds — that
/// a [MemoryBudget] counts, and has let go of what is not in use.
abstract class MemoryPool {
  /// A pool called [name]; when memory is short, those of a lower
  /// [priority] give theirs up first.
  MemoryPool(this.name, {this.priority = 0, this.maxBytes});

  /// What it holds, for a person: `models`, `sounds`.
  final String name;

  /// How dear what it holds is: the lower, the sooner it goes.
  int priority;

  /// How much it may hold by itself, or null for no limit but the
  /// [MemoryBudget.maxBytes] all share. What is in use stays, over the
  /// limit or not.
  int? maxBytes;

  /// How much it holds now, about.
  int get bytes;

  /// Lets go of things not in use, those unused longest first, until about
  /// [bytes] are free or nothing more can go; [bytes] null means all of
  /// them. Whatever goes is read again when next used. Returns how much
  /// went.
  int free(int? bytes);

  /// What it holds, the largest first, at most [count] — for a profiler.
  List<MemoryUse> largest(int count) => const [];
}

/// A [MemoryPool]'s numbers at one moment.
final class MemoryPoolStats {
  /// The numbers of the pool called [name].
  const MemoryPoolStats(this.name, {required this.bytes, required this.maxBytes, required this.freed});

  /// The pool's name.
  final String name;

  /// How much it holds.
  final int bytes;

  /// How much it may hold by itself, or null.
  final int? maxBytes;

  /// How much it has let go of so far, for this budget.
  final int freed;
}

/// How much memory an engine's things may hold together, and what goes
/// when they hold more: `engine.memory`.
///
/// Each kind of thing is a [MemoryPool]: the engine adds its sounds and
/// images, `Graphics3D` its models, streamed textures, material maps and
/// particle textures; a game can [add] its own. About once a second a pool
/// over its own [MemoryPool.maxBytes], and all of them over [maxBytes], let
/// go of what nothing uses, the pool of the lowest [MemoryPool.priority]
/// first. When the system says memory is short (`GameWidget` hears it),
/// everything unused goes ([relieve]).
///
/// ```dart
/// engine.memory.maxBytes = 512 * MemoryBudget.megabyte;
/// for (final pool in engine.memory.stats) {
///   print('${pool.name}: ${pool.bytes ~/ MemoryBudget.megabyte} MB');
/// }
/// ```
final class MemoryBudget {
  /// 1024 × 1024 bytes.
  static const int megabyte = 1024 * 1024;

  /// How much all the pools may hold together; null (the default) for no
  /// limit.
  int? maxBytes;

  /// Seconds between looks at the pools.
  double interval = 1;

  final List<MemoryPool> _pools = [];
  final Map<MemoryPool, int> _freed = {};
  double _since = 0;

  /// The pools, those that give way first at the front.
  List<MemoryPool> get pools => List.unmodifiable(_pools);

  /// Counts [pool] from now on.
  void add(MemoryPool pool) {
    if (!_pools.contains(pool)) _pools.add(pool);
    _sort();
  }

  /// Counts [pool] no more; what it holds stays.
  void remove(MemoryPool pool) {
    _pools.remove(pool);
    _freed.remove(pool);
  }

  /// The pool called [name], or null.
  MemoryPool? operator [](String name) {
    for (final pool in _pools) {
      if (pool.name == name) return pool;
    }
    return null;
  }

  /// How much the pools hold together, about.
  int get bytes => _pools.fold(0, (n, p) => n + p.bytes);

  /// Each pool's numbers now, the largest first.
  List<MemoryPoolStats> get stats => [
    for (final p in _pools) MemoryPoolStats(p.name, bytes: p.bytes, maxBytes: p.maxBytes, freed: _freed[p] ?? 0),
  ]..sort((a, b) => b.bytes.compareTo(a.bytes));

  /// Time passed: looks at the pools once [interval] is over. The engine
  /// calls it each frame.
  void update(double seconds) {
    _since += seconds;
    if (_since < interval) return;
    _since = 0;
    keep();
  }

  /// Has the pools over their limits let go of what they can, now. Returns
  /// how much went.
  int keep() {
    if (_pools.isEmpty) return 0;
    var gone = 0;
    if (_pools.any((p) => p.maxBytes != null)) {
      for (final p in _pools) {
        final most = p.maxBytes;
        if (most == null) continue;
        final over = p.bytes - most;
        if (over > 0) gone += _free(p, over);
      }
    }
    final most = maxBytes;
    if (most == null) return gone;
    var over = bytes - most;
    if (over <= 0) return gone;
    _sort();
    for (final p in _pools) {
      if (over <= 0) break;
      final went = _free(p, over);
      over -= went;
      gone += went;
    }
    return gone;
  }

  /// Has every pool let go of all that nothing uses: the system is short
  /// of memory. Returns how much went.
  int relieve() {
    var gone = 0;
    for (final p in _pools) {
      gone += _free(p, null);
    }
    return gone;
  }

  int _free(MemoryPool pool, int? bytes) {
    final went = pool.free(bytes);
    if (went > 0) _freed[pool] = (_freed[pool] ?? 0) + went;
    return went;
  }

  // Stable: pools of one priority go in the order they were added.
  void _sort() {
    final order = {for (var i = 0; i < _pools.length; i++) _pools[i]: i};
    _pools.sort((a, b) {
      final c = a.priority.compareTo(b.priority);
      return c != 0 ? c : order[a]!.compareTo(order[b]!);
    });
  }
}

/// The memory budget of the engine whose context this is.
extension ContextMemoryBudget on EngineContext {
  /// What the engine's things may hold in memory.
  MemoryBudget get memory => slot(MemoryBudget, MemoryBudget.new);
}
