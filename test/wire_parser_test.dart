import 'package:flutter_grpc_inspector/src/wire_parser.dart';
import 'package:test/test.dart';

void main() {
  group('parseWire', () {
    test('varint field', () {
      // field 1, varint 150（protobuf 官方文档示例）
      final fields = parseWire([0x08, 0x96, 0x01]);
      expect(fields, hasLength(1));
      expect(fields[0].number, 1);
      expect(fields[0].wireType, 0);
      expect(fields[0].intValue, 150);
    });

    test('length-delimited string', () {
      // field 2, "testing"
      final fields = parseWire([0x12, 0x07, ...'testing'.codeUnits]);
      expect(fields[0].number, 2);
      expect(fields[0].stringValue, 'testing');
    });

    test('nested message', () {
      // field 3 { field 1 = 150 }
      final fields = parseWire([0x1A, 0x03, 0x08, 0x96, 0x01]);
      expect(fields[0].nested, isNotNull);
      expect(fields[0].nested![0].intValue, 150);
    });

    test('fixed32 and fixed64', () {
      // field 5 fixed32 = 0x3F800000 (float 1.0 的位模式)
      final f32 = parseWire([0x2D, 0x00, 0x00, 0x80, 0x3F]);
      expect(f32[0].intValue, 0x3F800000);
      // field 1 fixed64 = 1
      final f64 = parseWire([0x09, 1, 0, 0, 0, 0, 0, 0, 0]);
      expect(f64[0].intValue, 1);
    });

    test('multiple fields', () {
      final fields = parseWire([0x08, 0x01, 0x10, 0x02, 0x18, 0x03]);
      expect(fields.map((f) => f.intValue), [1, 2, 3]);
    });

    test('empty input', () {
      expect(parseWire([]), isEmpty);
    });

    test('truncated data throws', () {
      expect(() => parseWire([0x08]), throwsA(isA<WireParseException>()));
      expect(() => parseWire([0x12, 0x07, 0x61]),
          throwsA(isA<WireParseException>()));
      expect(() => parseWire([0x0B]), throwsA(isA<WireParseException>()));
    });

    test('non-protobuf bytes are not nested', () {
      // field 2, 内容 0xFF 0xFF 不是合法 message
      final fields = parseWire([0x12, 0x02, 0xFF, 0xFF]);
      expect(fields[0].nested, isNull);
      expect(fields[0].bytesValue, [0xFF, 0xFF]);
    });

    test('zigzag', () {
      expect(zigzagDecode(0), 0);
      expect(zigzagDecode(1), -1);
      expect(zigzagDecode(2), 1);
      expect(zigzagDecode(4294967295), -2147483648);
    });
  });
}
