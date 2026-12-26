// The game's own values: watched, counted, one for a dialogue and the game,
// and put back whole.
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  test('add counts from nothing; isOn reads what is there', () {
    final v = GameVariables();
    expect(v.add('gold', 5), 5);
    expect(v.add('Gold', 2), 7, reason: 'the case does not count');
    expect(v.isOn('gold'), isTrue);
    expect(v.isOn('nothing'), isFalse);
    v
      ..set('done', false)
      ..set('name', '')
      ..set('none', 0);
    expect([
      v.isOn('done'),
      v.isOn('name'),
      v.isOn('none'),
    ], everyElement(isFalse));
  });

  test('a watcher hears each change of its own value, and a removal', () {
    final v = GameVariables();
    final heard = <Object?>[];
    final stop = v.watch(r'$gold', heard.add);
    v
      ..set('gold', 1)
      ..set('gold', 1)
      ..set('silver', 9)
      ..set('gold', 2)
      ..unset('gold');
    expect(heard, [1, 2, null]);
    stop();
    v.set('gold', 3);
    expect(heard, hasLength(3));
  });

  test('a watcher that ends itself, or sets another, does no harm', () {
    final v = GameVariables();
    var a = 0, b = 0;
    late void Function() stop;
    stop = v.watch('x', (_) {
      a++;
      stop();
      v.set('y', a);
    });
    v
      ..watch('x', (_) => b++)
      ..set('x', 1)
      ..set('x', 2);
    expect([a, b, v.getRaw('y')], [1, 2, 1]);
  });

  test(
    'loading a game tells of what became another value, and only of that',
    () {
      final v = GameVariables()
        ..set('gold', 1)
        ..set('same', true)
        ..set('gone', 'x');
      final heard = <String>[];
      v.listen(heard.add);
      v.loadFromMap({'gold': 4, 'same': true, 'new': 1});
      expect(heard.toSet(), {'gold', 'gone', 'new'});
      expect(v.toMap(), {'gold': 4, 'same': true, 'new': 1});
      v.clear();
      expect(v.toMap(), isEmpty);
    },
  );

  test('a dialogue of the engine reads and sets the same ones', () {
    final world = World()..initialize();
    addTearDown(world.dispose);
    final v = world.context.variables..set('met', true);
    expect(identical(v, world.context.variables), isTrue);
    expect(v, isA<DialogueVariableStore>());
    expect(v.get<bool>(r'$met'), isTrue);
  });
}
