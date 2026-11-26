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

/// Where the middle joint [b] and the tip [c] end up after the limb a–b–c
/// turns by [aTurn] and [bTurn], each put after its joint's own turn
/// ([aGlobal], [bGlobal]: `local · turn`).
(IKVec, IKVec) _turned(
  IKVec a,
  IKVec b,
  IKVec c,
  Float64List aGlobal,
  Float64List bGlobal,
  Float64List aTurn,
  Float64List bTurn,
) {
  // A local turn t on a joint whose turn in the world is g turns what
  // hangs below it by g · t · g⁻¹ in the world.
  Float64List inWorld(Float64List g, Float64List t) {
    final out = Float64List(4);
    IKQuat.multiply(g, 0, t, 0, out, 0);
    final inverse = Float64List.fromList([-g[0], -g[1], -g[2], g[3]]);
    IKQuat.multiply(out, 0, inverse, 0, out, 0);
    return out;
  }

  final wa = inWorld(aGlobal, aTurn), wb = inWorld(bGlobal, bTurn);
  final b2 = IKVecs.add(a, IKQuat.rotate(wa, 0, IKVecs.sub(b, a)));
  final both = Float64List(4);
  IKQuat.multiply(wa, 0, wb, 0, both, 0);
  return (b2, IKVecs.add(b2, IKQuat.rotate(both, 0, IKVecs.sub(c, b))));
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

    test('a bent limb reaches with a pole off its bend plane, bending '
        'toward the pole', () {
      // An arm bent in the x–y plane, turned joints, a pole out along +z:
      // the bend has to swing out of the plane it is in now.
      const a = (0.0, 0.0, 0.0), b = (0.3, 0.25, 0.0), c = (0.0, 0.55, 0.0);
      const target = (0.15, 0.3, 0.2), pole = (0.0, 0.3, 1.0);
      final aGlobal = Float64List(4), bGlobal = Float64List(4);
      IKQuat.axisAngle(IKVecs.normalized((1, 2, 3))!, 0.7, aGlobal, 0);
      IKQuat.axisAngle(IKVecs.normalized((-2, 1, 0.5))!, 1.3, bGlobal, 0);
      final aTurn = Float64List(4), bTurn = Float64List(4);
      final left = solveTwoBone(
        a: a,
        b: b,
        c: c,
        target: target,
        aGlobal: aGlobal,
        bGlobal: bGlobal,
        aTurn: aTurn,
        bTurn: bTurn,
        pole: pole,
      );
      expect(left, closeTo(0, 1e-6));
      final (elbow, tip) = _turned(a, b, c, aGlobal, bGlobal, aTurn, bTurn);
      expect(_distance(tip, target), lessThan(1e-6), reason: 'reached');
      expect(_distance(elbow, a), closeTo(_distance(b, a), 1e-9));
      // The elbow in the plane of the root, the target and the pole, on
      // the pole's side of the line from the root to the target.
      final along = IKVecs.normalized(IKVecs.sub(target, a))!;
      IKVec across(IKVec p) {
        final d = IKVecs.sub(p, a);
        return IKVecs.sub(d, IKVecs.scale(along, IKVecs.dot(d, along)));
      }

      final normal = IKVecs.normalized(IKVecs.cross(along, across(pole)))!;
      expect(IKVecs.dot(IKVecs.sub(elbow, a), normal).abs(), lessThan(1e-6));
      expect(IKVecs.dot(across(elbow), across(pole)), greaterThan(0));
    });

    test('a straight limb reaches with a pole, bending toward it', () {
      const target = (0.3, 1.2, 0.4), pole = (-1.0, 1.0, 0.0);
      final aTurn = Float64List(4), bTurn = Float64List(4);
      solveTwoBone(
        a: a,
        b: b,
        c: c,
        target: target,
        aGlobal: identity,
        bGlobal: identity,
        aTurn: aTurn,
        bTurn: bTurn,
        pole: pole,
      );
      final (elbow, tip) = _turned(a, b, c, identity, identity, aTurn, bTurn);
      expect(_distance(tip, target), lessThan(1e-6));
      final normal = IKVecs.normalized(IKVecs.cross(target, pole))!;
      expect(IKVecs.dot(elbow, normal).abs(), lessThan(1e-6));
      expect(elbow.$1, lessThan(0), reason: 'toward the pole (-x)');
    });

    test('a pole on the line to the target leaves the bend as it is', () {
      const b0 = (0.2, 0.5, 0.0), c0 = (0.0, 1.0, 0.0);
      const target = (0.0, 0.9, 0.0);
      final withPole = Float64List(4), without = Float64List(4);
      final bTurn = Float64List(4), bTurn2 = Float64List(4);
      solveTwoBone(
        a: a,
        b: b0,
        c: c0,
        target: target,
        aGlobal: identity,
        bGlobal: identity,
        aTurn: withPole,
        bTurn: bTurn,
        pole: (0, 2, 0),
      );
      solveTwoBone(
        a: a,
        b: b0,
        c: c0,
        target: target,
        aGlobal: identity,
        bGlobal: identity,
        aTurn: without,
        bTurn: bTurn2,
      );
      for (var k = 0; k < 4; k++) {
        expect(withPole[k], closeTo(without[k], 1e-9));
        expect(bTurn[k], closeTo(bTurn2[k], 1e-9));
      }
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
