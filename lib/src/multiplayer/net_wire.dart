/// What goes over the wire: bytes written and read back in order.
library;

import 'dart:convert' show utf8;
import 'dart:typed_data';

/// Something came over the wire that isn't what was expected: cut short,
/// too long, or made up.
class NetFormatException implements Exception {
  /// With what is wrong.
  const NetFormatException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => 'NetFormatException: $message';
}

/// Writes values one after another into bytes. [NetReader] reads them back
/// in the same order; nothing says what each is.
class NetWriter {
  Uint8List _bytes = Uint8List(64);
  late ByteData _data = ByteData.sublistView(_bytes);
  int _length = 0;

  /// How many bytes are written.
  int get length => _length;

  void _room(int more) {
    if (_length + more <= _bytes.length) return;
    var size = _bytes.length * 2;
    while (size < _length + more) {
      size *= 2;
    }
    _bytes = Uint8List(size)..setRange(0, _length, _bytes);
    _data = ByteData.sublistView(_bytes);
  }

  /// A whole number from 0 to 255: one byte.
  void byte(int value) {
    _room(1);
    _bytes[_length++] = value;
  }

  /// Yes or no: one byte.
  void flag(bool value) => byte(value ? 1 : 0);

  /// A whole number from 0 to 2^53 - 1: a byte for each 7 bits it needs.
  void uint(int value) {
    RangeError.checkNotNegative(value, 'value');
    // Not with shifts: on the web they stop at 32 bits.
    while (value >= 128) {
      byte(value % 128 + 128);
      value ~/= 128;
    }
    byte(value);
  }

  /// A whole number either side of 0, small ones in fewer bytes.
  void int_(int value) => uint(value < 0 ? -value * 2 - 1 : value * 2);

  /// A number, to about 7 digits: four bytes.
  void number(double value) {
    _room(4);
    _data.setFloat32(_length, value, Endian.little);
    _length += 4;
  }

  /// A number, exactly: eight bytes.
  void exact(double value) {
    _room(8);
    _data.setFloat64(_length, value, Endian.little);
    _length += 8;
  }

  /// Some text.
  void text(String value) => block(utf8.encode(value));

  /// Bytes, with how many there are.
  void block(List<int> value) {
    uint(value.length);
    raw(value);
  }

  /// Bytes as they are: the reader has to know how many.
  void raw(List<int> value) {
    _room(value.length);
    _bytes.setRange(_length, _length + value.length, value);
    _length += value.length;
  }

  /// Whether what is written is just [bytes].
  bool isSame(Uint8List bytes) {
    if (bytes.length != _length) return false;
    for (var i = 0; i < _length; i++) {
      if (bytes[i] != _bytes[i]) return false;
    }
    return true;
  }

  /// What is written, as a copy.
  Uint8List take() =>
      Uint8List.fromList(Uint8List.sublistView(_bytes, 0, _length));

  /// Starts again with nothing written.
  void clear() => _length = 0;
}

/// Reads what a [NetWriter] wrote, in the same order. Throws a
/// [NetFormatException] when there isn't enough, or it makes no sense:
/// what comes over a network may be anything.
class NetReader {
  /// Reads [bytes].
  NetReader(Uint8List bytes)
    : _bytes = bytes,
      _data = ByteData.sublistView(bytes);

  final Uint8List _bytes;
  final ByteData _data;
  int _at = 0;

  /// How many bytes are left.
  int get left => _bytes.length - _at;

  /// Whether everything is read.
  bool get isDone => left == 0;

  int _take(int count) {
    if (count > left) throw const NetFormatException('cut short');
    final at = _at;
    _at += count;
    return at;
  }

  /// See [NetWriter.byte].
  int byte() => _bytes[_take(1)];

  /// See [NetWriter.flag].
  bool flag() => byte() != 0;

  /// See [NetWriter.uint]; [most] is the most it may be.
  int uint([int most = 0x1FFFFFFFFFFFFF]) {
    var value = 0, scale = 1;
    for (var i = 0; i < 8; i++) {
      final b = byte();
      value += (b & 127) * scale;
      if (b < 128) {
        if (value > most) throw NetFormatException('$value is over $most');
        return value;
      }
      scale *= 128;
    }
    throw const NetFormatException('a number too long');
  }

  /// See [NetWriter.int_].
  int int_() {
    final value = uint();
    return value.isOdd ? -((value + 1) ~/ 2) : value ~/ 2;
  }

  /// See [NetWriter.number]. Never NaN or infinite.
  double number() => _finite(_data.getFloat32(_take(4), Endian.little));

  /// See [NetWriter.exact]. Never NaN or infinite.
  double exact() => _finite(_data.getFloat64(_take(8), Endian.little));

  static double _finite(double value) =>
      value.isFinite ? value : throw const NetFormatException('not a number');

  /// See [NetWriter.text]; at most [most] bytes.
  String text([int most = 4096]) =>
      utf8.decode(block(most), allowMalformed: true);

  /// See [NetWriter.block]; at most [most] bytes.
  Uint8List block([int most = 65536]) => raw(uint(most));

  /// [count] bytes as they are.
  Uint8List raw(int count) {
    final at = _take(count);
    return Uint8List.sublistView(_bytes, at, at + count);
  }
}
