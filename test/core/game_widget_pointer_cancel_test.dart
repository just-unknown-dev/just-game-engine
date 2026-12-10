// A touch the system takes away (a notification, a system gesture, a palm)
// ends with a pointer cancel, not an up: the game must hear it, or the
// finger stays down for ever.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a cancelled touch is let go of', (tester) async {
    final engine = Engine(
      config: const EngineConfig(defaultSystems: DefaultSystems.all),
    );
    addTearDown(() => tester.runAsync(engine.dispose));
    await tester.runAsync(engine.initialize);
    engine.start();
    await tester.pumpWidget(
      MaterialApp(home: GameWidget(engine: engine, showFPS: false)),
    );
    await tester.pump(const Duration(milliseconds: 16));

    Future<void> frames() async {
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 17));
      }
    }

    final touch = await tester.startGesture(const Offset(200, 200));
    await frames();
    expect(engine.input.touchscreen.touches, hasLength(1), reason: 'down');

    await touch.cancel();
    await frames();
    expect(engine.input.touchscreen.touches, isEmpty, reason: 'cancelled');
  });
}
