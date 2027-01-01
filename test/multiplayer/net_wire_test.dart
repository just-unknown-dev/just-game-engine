// What is written over the wire is read back the same, and nothing made up
// is read at all.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  test('everything written is read back', () {
    const whole = [0, 1, 127, 128, 300, 0xFFFFFFFF, 0x1FFFFFFFFFFFFF];
    final w = NetWriter()
      ..byte(200)
      ..flag(true)
      ..flag(false);
    whole.forEach(w.uint);
    for (final i in [0, -1, 1, -64, 64, -5000000000]) {
      w.int_(i);
    }
    w
      ..number(1.5)
      ..exact(pi)
      ..text('Žofie 🐸')
      ..block([1, 2, 3])
      ..raw([9]);
    final r = NetReader(w.take());
    expect(r.byte(), 200);
    expect(r.flag(), isTrue);
    expect(r.flag(), isFalse);
    expect([for (final _ in whole) r.uint()], whole);
    expect(
      [for (var i = 0; i < 6; i++) r.int_()],
      [0, -1, 1, -64, 64, -5000000000],
    );
    expect(r.number(), 1.5);
    expect(r.exact(), pi);
    expect(r.text(), 'Žofie 🐸');
    expect(r.block(), [1, 2, 3]);
    expect(r.raw(1), [9]);
    expect(r.isDone, isTrue);
  });

  test('what is made up is not read', () {
    final bad = throwsA(isA<NetFormatException>());
    NetReader of(void Function(NetWriter w) write) {
      final w = NetWriter();
      write(w);
      return NetReader(w.take());
    }

    expect(() => NetReader(Uint8List(0)).byte(), bad);
    expect(() => NetReader(Uint8List(3)).number(), bad);
    expect(() => of((w) => w.uint(500)).block(), bad);
    expect(() => of((w) => w.text('too long')).text(4), bad);
    expect(() => of((w) => w.raw(List.filled(12, 255))).uint(), bad);
    expect(() => of((w) => w.number(double.nan)).number(), bad);
    expect(() => of((w) => w.exact(double.infinity)).exact(), bad);
    // Whatever comes, it is this exception and no other.
    final random = Random(1);
    for (var i = 0; i < 2000; i++) {
      final r = NetReader(
        Uint8List.fromList([
          for (var n = random.nextInt(40); n > 0; n--) random.nextInt(256),
        ]),
      );
      try {
        while (!r.isDone) {
          r
            ..uint()
            ..text()
            ..number()
            ..block();
        }
      } on NetFormatException {
        // As it should.
      }
    }
  });
}
