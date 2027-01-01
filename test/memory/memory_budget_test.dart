// The memory budget: each pool within its own limit, all within the shared
// one, the least dear giving way first; what is in use stays. An engine
// counts its sounds and files, and lets go of the unused when the system is
// short of memory.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// Things of 10 bytes, some in use.
final class _Pool extends MemoryPool {
  _Pool(super.name, {super.priority, super.maxBytes, this.idle = 0, this.used = 0});

  int idle, used;

  @override
  int get bytes => (idle + used) * 10;

  @override
  int free(int? bytes) {
    var gone = 0;
    while (idle > 0 && (bytes == null || gone < bytes)) {
      idle--;
      gone += 10;
    }
    return gone;
  }
}

void main() {
  test('over the shared limit, the lowest priority gives way first', () {
    final budget = MemoryBudget();
    final dear = _Pool('models', priority: 5, idle: 4);
    final cheap = _Pool('textures', idle: 3, used: 1);
    budget
      ..add(dear)
      ..add(cheap);
    expect(budget.bytes, 80);
    expect(budget.keep(), 0, reason: 'no limit: all stay');
    budget.maxBytes = 60;
    expect(budget.keep(), 20);
    expect((cheap.idle, dear.idle), (1, 4));
    budget.maxBytes = 30;
    expect(budget.keep(), 30);
    expect((cheap.idle, dear.idle), (0, 2), reason: 'what the first cannot give, the next does');
    budget.maxBytes = 0;
    expect(budget.keep(), 20);
    expect(cheap.used, 1, reason: 'in use: it stays, over the limit or not');
    expect(budget['textures'], cheap);
    expect(
      {for (final s in budget.stats) s.name: s.freed},
      {'models': 40, 'textures': 30},
    );
  });

  test('a pool keeps within its own limit', () {
    final budget = MemoryBudget();
    final pool = _Pool('sounds', idle: 5, maxBytes: 20);
    budget.add(pool);
    budget.update(0.5);
    expect(pool.idle, 5, reason: 'looked at once a second');
    budget.update(0.6);
    expect(pool.idle, 2);
  });

  test('relieve lets go of all that is unused', () {
    final budget = MemoryBudget();
    final a = _Pool('a', idle: 2, used: 1), b = _Pool('b', idle: 3);
    budget
      ..add(a)
      ..add(b);
    expect(budget.relieve(), 50);
    expect(budget.bytes, 10);
    budget.remove(a);
    expect(budget.bytes, 0);
  });

  testWidgets('an engine counts its files and sounds; the system short of memory frees the unused', (tester) async {
    final engine = Engine();
    await tester.runAsync(engine.initialize);
    expect([for (final p in engine.memory.pools) p.name], ['sounds', 'images and files']);
    final mine = _Pool('mine', idle: 2, used: 1);
    engine.memory.add(mine);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: GameWidget(engine: engine)));
    tester.binding.handleMemoryPressure();
    expect((mine.idle, mine.used), (0, 1));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(engine.dispose);
    expect([for (final p in engine.memory.pools) p.name], ['mine']);
  });
}
