// GameWidget's own overlays (the FPS badge, the developer terminal) draw
// their text in their own plain style, whatever the app puts above it: a
// GameWidget straight under MaterialApp, with no Material, used to show
// Flutter's "no Material" fallback, its text underlined twice in yellow.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

/// The style [text] is drawn with: the ambient style its Text merged.
TextStyle _drawn(WidgetTester tester, Finder text) =>
    tester.widget<RichText>(find.descendant(of: text, matching: find.byType(RichText))).text.style!;

void _expectPlain(TextStyle style) {
  expect(style.decoration ?? TextDecoration.none, TextDecoration.none, reason: 'no fallback underline');
  expect(style.fontWeight ?? FontWeight.normal, isNot(FontWeight.w900));
  expect(style.fontFamily, 'monospace');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the FPS badge with no Material above the GameWidget: plain, not underlined', (tester) async {
    final engine = Engine();
    addTearDown(() => tester.runAsync(engine.dispose));
    await tester.runAsync(engine.initialize);
    await tester.pumpWidget(MaterialApp(home: GameWidget(engine: engine)));
    await tester.pump(const Duration(milliseconds: 16));
    final fps = find.textContaining('FPS:');
    expect(fps, findsOneWidget);
    final style = _drawn(tester, fps);
    _expectPlain(style);
    expect(style.color, Colors.white);
    expect(style.fontSize, 14);
  });

  testWidgets('the developer terminal with no Material above it: plain too', (tester) async {
    final engine = Engine();
    addTearDown(() => tester.runAsync(engine.dispose));
    await tester.runAsync(engine.initialize);
    engine.terminal.toggle();
    await tester.pumpWidget(MaterialApp(home: GameWidget(engine: engine, showFPS: false, showTerminal: true)));
    await tester.pump(const Duration(milliseconds: 16));
    final hint = find.textContaining('DEV TERMINAL');
    expect(hint, findsOneWidget);
    _expectPlain(_drawn(tester, hint));
  });
}
