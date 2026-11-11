// The IK maths shared by 2-D and 3-D: two bones reaching by the law of
// cosines (toward a pole; stretched straight out of reach), FABRIK in 2-D
// and 3-D, a CCD pass, and the quaternion helpers.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// Where [c] ends up after the limb a–b–c turns by [aTurn] at a and
/// [bTurn] at b, both starting unturned (globals the identity).
IKVec _tip(IKVec a, IKVec b, IKVec c, Float64List aTurn, Float64List bTurn) {
  final b2 = IKVecs.add(a, IKQuat.rotate(aTurn, 0, IKVecs.sub(b, a)));
  final both = Float64List(4);
  IKQuat.multiply(aTurn, 0, bTurn, 0, both, 0);
  return IKVecs.add(b2, IKQuat.rotate(both, 0, IKVecs.sub(c, b)));
}

double _distance(IKVec a, IKVec b) => IKVecs.length(IKVecs.sub(a, b));

void main() {
  final identity = Float64List.fromList([0, 0, 0, 1]);

  group('two bones', () {
    const a = (0.0, 0.0, 0.0), b = (0.0, 1.0, 0.0), c = (0.0, 2.0, 0.0);

    test('reach a target in range, bending toward the pole', () {
      final aTurn = Float64List(4), bTurn = Float64List(4);
      const target = (1.0, 1.0, 0.0);
      final left = solveTwoBone(
        a: a,
        b: b,
        c: c,
        target: target,
        aGlobal: identity,
        bGlobal: identity,
        aTurn: aTurn,
        bTurn: bTurn,
        pole: (0, 1, 1),
      );
      expect(left, closeTo(0, 1e-6));
      expect(_distance(_tip(a, b, c, aTurn, bTurn), target), lessThan(1e-4));
      // The middle joint went toward the pole (+Z).
      final knee = IKVecs.add(a, IKQuat.rotate(aTurn, 0, IKVecs.sub(b, a)));
      expect(knee.$3, greaterThan(0.1));
    });

    test('out of reach: straight toward it', () {
      final aTurn = Float64List(4), bTurn = Float64List(4);
      const target = (5.0, 0.0, 0.0);
      final left = solveTwoBone(
        a: a,
        b: b,
        c: c,
        target: target,
        aGlobal: identity,
        bGlobal: identity,
        aTurn: aTurn,
        bTurn: bTurn,
      );
      expect(left, closeTo(3, 1e-3));
      final tip = _tip(a, b, c, aTurn, bTurn);
      expect(tip.$1, closeTo(2, 1e-3));
      expect(tip.$2.abs(), lessThan(1e-3));
    });
  });

  group('FABRIK', () {
    test('a 2-D chain reaches a point in range, keeping its lengths', () {
      final points = Float64List.fromList([0, 0, 0, 1, 0, 2, 0, 3]);
      final lengths = Float64List.fromList([1, 1, 1]);
      final left = solveFabrik(points, 2, 4, lengths, [2, 1]);
      expect(left, lessThan(1e-3));
      expect(points[6], closeTo(2, 1e-3));
      expect(points[7], closeTo(1, 1e-3));
      for (var i = 0; i < 3; i++) {
        final dx = points[(i + 1) * 2] - points[i * 2];
        final dy = points[(i + 1) * 2 + 1] - points[i * 2 + 1];
        expect(math.sqrt(dx * dx + dy * dy), closeTo(1, 1e-6));
      }
      expect((points[0], points[1]), (0.0, 0.0), reason: 'the root stays');
    });

    test('a 3-D chain out of reach stretches toward it', () {
      final points = Float64List.fromList([0, 0, 0, 0, 1, 0, 0, 2, 0]);
      final lengths = Float64List.fromList([1, 1]);
      final left = solveFabrik(points, 3, 3, lengths, [0, 0, 4]);
      expect(left, closeTo(2, 1e-6));
      expect(points[8], closeTo(2, 1e-6));
    });
  });

  test('a CCD pass brings the tip closer', () {
    final points = Float64List.fromList([0, 0, 0, 0, 1, 0, 0, 2, 0, 0, 3, 0]);
    final turns = Float64List(16);
    const target = (2.0, 1.0, 0.0);
    final before = _distance((0, 3, 0), target);
    var left = before;
    for (var i = 0; i < 10; i++) {
      left = ccdPass3D(points, 4, target, turns);
    }
    expect(left, lessThan(0.05));
    expect(left, lessThan(before));
  });

  test('quaternions: between, scale, rotate', () {
    final q = Float64List(4);
    expect(IKQuat.between((1, 0, 0), (0, 1, 0), q, 0), isTrue);
    final r = IKQuat.rotate(q, 0, (1, 0, 0));
    expect(r.$2, closeTo(1, 1e-9));
    IKQuat.scale(q, 0, 0.5);
    expect(IKQuat.angle(q, 0), closeTo(math.pi / 4, 1e-9));
    expect(IKQuat.between((1, 0, 0), (-1, 0, 0), q, 0), isTrue);
    expect(IKQuat.rotate(q, 0, (1, 0, 0)).$1, closeTo(-1, 1e-9));
    expect(IKQuat.between((0, 0, 0), (1, 0, 0), q, 0), isFalse);
  });
}
