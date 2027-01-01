// Text in a 2-D world: drawn centred on its entity, wrapped, outlined,
// faded, and saved with its scene.
//
// Tests draw with Flutter's test font, whose letters are solid squares one
// font size wide: where a letter is, its colour is.

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_game_engine/just_game_engine.dart';

const _size = 64;

Future<ByteData> _draw(Text2DComponent text, {double opacity = 1}) async {
  final r = text.renderable
    ..position = Vector3(32, 32, 0)
    ..opacity = opacity;
  final recorder = ui.PictureRecorder();
  r.render(Canvas(recorder), const Size(64, 64));
  final picture = recorder.endRecording();
  final image = await picture.toImage(_size, _size);
  final data = (await image.toByteData())!;
  picture.dispose();
  image.dispose();
  return data;
}

Color _at(ByteData d, int x, int y) {
  final i = (y * _size + x) * 4;
  return Color.fromARGB(
    d.getUint8(i + 3),
    d.getUint8(i),
    d.getUint8(i + 1),
    d.getUint8(i + 2),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('drawn centred on its position, in its colour', () async {
    final text = Text2DComponent(
      text: 'X',
      size: 20,
      color: const Color(0xFFFF0000),
    );
    expect(text.extent.width, closeTo(20, 0.5), reason: 'one letter, 20 wide');
    final d = await _draw(text);
    expect(_at(d, 32, 32), const Color(0xFFFF0000), reason: 'the letter');
    expect(_at(d, 25, 32), const Color(0xFFFF0000), reason: 'its left half');
    expect(_at(d, 20, 32).a, 0, reason: 'past its left edge');
    expect(_at(d, 44, 32).a, 0, reason: 'past its right edge');
    expect(text.bounds.center, Offset.zero);
  });

  test('wraps into lines no wider than its width', () {
    final line = Text2DComponent(text: 'XX XX XX', size: 10);
    final oneLine = line.extent;
    expect(oneLine.width, closeTo(80, 0.5));
    line.width = 25;
    final wrapped = line.extent;
    expect(wrapped.width, 25, reason: 'as wide as its width');
    expect(wrapped.height, greaterThan(oneLine.height * 2.5), reason: '3 lines');
  });

  test('an outline round each letter, under its fill', () async {
    final text = Text2DComponent(
      text: 'X',
      size: 20,
      color: const Color(0xFFFF0000),
      outlineColor: const Color(0xFF0000FF),
      outlineWidth: 3,
    );
    expect(text.extent.width, closeTo(26, 0.5), reason: 'the outline counted');
    final d = await _draw(text);
    expect(_at(d, 32, 32), const Color(0xFFFF0000), reason: 'the fill on top');
    final edge = _at(d, 20, 32);
    expect(edge.b, greaterThan(0.9), reason: 'the outline, past the letter');
    expect(edge.r, lessThan(0.1));
    expect(_at(d, 16, 32).a, 0, reason: 'past the outline');
  });

  test('faded with its entity, outlined or not', () async {
    final plain = Text2DComponent(text: 'X', size: 20);
    var d = await _draw(plain, opacity: 0.5);
    expect(_at(d, 32, 32).a, closeTo(0.5, 0.02));
    final outlined = Text2DComponent(text: 'X', size: 20, outlineWidth: 2);
    d = await _draw(outlined, opacity: 0.5);
    expect(_at(d, 32, 32).a, closeTo(0.5, 0.02), reason: 'one layer, faded');
  });

  test('nothing drawn for no text', () async {
    final d = await _draw(Text2DComponent(text: ''));
    expect(_at(d, 32, 32).a, 0);
  });

  test('saved with its scene, every field', () {
    final engine = Engine();
    addTearDown(engine.dispose);
    final definitions = engine.context.definitions;
    final made =
        definitions.definitionByType('Text2DComponent')!.create()
            as Text2DComponent;
    expect([made.text, made.size, made.weight], ['Text', 24, 400]);
    final c = Text2DComponent(
      text: 'H₂O\nwater',
      size: 18,
      color: const Color(0xFF7CFFB2),
      weight: 700,
      font: 'SpaceGrotesk',
      align: Text2DAlign.left,
      width: 120,
      outlineColor: const Color(0xFF101020),
      outlineWidth: 1.5,
    );
    final back =
        definitions.decode(
              jsonDecode(jsonEncode(definitions.encode(c)))
                  as Map<String, dynamic>,
            )!
            as Text2DComponent;
    expect(
      [
        back.text,
        back.size,
        back.color,
        back.weight,
        back.font,
        back.align,
        back.width,
        back.outlineColor,
        back.outlineWidth,
      ],
      [
        'H₂O\nwater',
        18,
        const Color(0xFF7CFFB2),
        700,
        'SpaceGrotesk',
        Text2DAlign.left,
        120,
        const Color(0xFF101020),
        1.5,
      ],
    );
  });

  test('an editor scales the letters with its box', () {
    final engine = Engine();
    addTearDown(engine.dispose);
    final definition = engine.context.definitions.definitionByType(
      'Text2DComponent',
    )!;
    final c = Text2DComponent(text: 'X', size: 20, width: 100);
    expect(definition.extent!.sizeOf(c)!.width, 100);
    definition.extent!.scale(c, 2, 1.5);
    expect([c.size, c.width], [30, 200]);
  });
}
