import 'memory_budget.dart';

/// What everything in a game's memory holds, thing by thing, at one
/// moment: for a profiler, here or over a wire.
final class MemoryReport {
  /// What [pools] hold.
  const MemoryReport(this.pools);

  /// What [budget]'s pools hold now, the largest [count] things of each.
  factory MemoryReport.of(MemoryBudget budget, {int count = 200}) =>
      MemoryReport([
        for (final stats in budget.stats)
          MemoryPoolReport(
            stats,
            budget[stats.name]?.largest(count) ?? const [],
          ),
      ]);

  /// Reads what [toJson] made.
  factory MemoryReport.fromJson(Map<String, Object?> json) => MemoryReport([
    for (final pool in (json['pools']! as List).cast<Map>())
      MemoryPoolReport(
        MemoryPoolStats(
          pool['name'] as String,
          bytes: pool['bytes'] as int,
          maxBytes: pool['max'] as int?,
          freed: pool['freed'] as int? ?? 0,
        ),
        [
          for (final use in (pool['largest'] as List).cast<List>())
            MemoryUse(use[0] as String, use[1] as int, used: use[2] as bool),
        ],
      ),
  ]);

  /// The pools, the largest first.
  final List<MemoryPoolReport> pools;

  /// What all of them hold.
  int get bytes => pools.fold(0, (n, p) => n + p.stats.bytes);

  /// As it is sent or saved.
  Map<String, Object?> toJson() => {
    'pools': [
      for (final pool in pools)
        {
          'name': pool.stats.name,
          'bytes': pool.stats.bytes,
          'max': ?pool.stats.maxBytes,
          'freed': pool.stats.freed,
          'largest': [
            for (final use in pool.largest) [use.name, use.bytes, use.used],
          ],
        },
    ],
  };
}

/// One pool of a [MemoryReport].
final class MemoryPoolReport {
  /// [stats], and the [largest] things in it.
  const MemoryPoolReport(this.stats, this.largest);

  /// Its totals.
  final MemoryPoolStats stats;

  /// The largest things it holds, the largest first; empty when it can't
  /// tell them apart.
  final List<MemoryUse> largest;
}
