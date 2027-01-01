// The 3-D half of definitions_round_trip_test.dart: every component
// Graphics3D and Physics3D install saves and loads every field it writes.
// For each of their definitions and each field a codec reads back, a value
// changed within the field's limits is written, read and written again
// unchanged; and each type's default round-trips whole.
@Tags(['graphics3d', 'physics3d'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';
import 'package:just_game_engine/just_game_engine_3d.dart';

import 'definitions_round_trip.dart';

/// Fields whose saved value is not what was written, on purpose — each
/// with why. A field listed here is still decoded by the whole-component
/// round trip below.
const Map<String, String> _notRoundTripped = {
  'WheeledVehicle3DComponent.gearRatios':
      'numbers written as text: text that is not a list of them keeps the '
      'ratios it had (checked on its own below)',
};

void main() {
  final context = EngineContext(extensions: [BuiltInComponents.extension]);
  final defs = context.definitions;
  final engineTypes = defs.types.toSet();
  Graphics3D.registerDefinitions(context);
  Physics3D.registerDefinitions(context);
  final added = [
    for (final definition in defs.definitions)
      if (!engineTypes.contains(definition.type)) definition,
  ];
  tearDownAll(context.dispose);

  test('Graphics3D and Physics3D installed all their types', () {
    expect(added.map((d) => d.type).toSet(), {
      ...BuiltInComponents.graphics3DTypes,
      ...BuiltInComponents.physics3DTypes,
    });
  });

  var checked = 0;
  group('every field of every 3-D definition round-trips', () {
    for (final definition in added) {
      test(definition.type, () {
        checked += expectFieldsRoundTrip(definition, exempt: _notRoundTripped);
      });
    }

    test('(and that is most of them)', () {
      expect(checked, greaterThan(250), reason: 'the check checked little');
    });
  });

  test('every 3-D type saved at its defaults reads back the same', () {
    expectDefaultsRoundTrip(defs, added);
  });

  test("a vehicle's gear ratios round-trip as text", () {
    final field = Physics3DDefinitions.wheeledVehicle.fields.singleWhere(
      (f) => f.name == 'gearRatios',
    );
    final car = WheeledVehicle3DComponent();
    field.decodeInto(car, '3.1, 2.2, 1.5, 1.1');
    expect(car.gearRatios, [3.1, 2.2, 1.5, 1.1]);
    expect(field.encodeFrom(car), '3.1, 2.2, 1.5, 1.1');
    // Text with no ratio in it keeps the ones it had; a bad part is skipped.
    field.decodeInto(car, 'fast');
    expect(car.gearRatios, [3.1, 2.2, 1.5, 1.1]);
    field.decodeInto(car, '2.9 1.8x 1.2');
    expect(car.gearRatios, [2.9, 1.2]);
  });
}
