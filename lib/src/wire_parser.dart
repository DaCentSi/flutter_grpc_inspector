/// Protobuf wire format 通用解析：没有 .proto 也能拆字段。
///
/// wire 格式每个字段 = tag(varint: fieldNumber<<3 | wireType) + 值。
/// wireType: 0=varint, 1=64位, 2=length-delimited, 5=32位。
/// 3/4 是已废弃的 group，遇到直接报错。
library;

import 'dart:convert';
import 'dart:typed_data';

class WireField {
  final int number;
  final int wireType;

  /// varint / fixed 的整数值；length-delimited 时为 null。
  final int? intValue;

  /// length-delimited 的原始字节；其他类型为 null。
  final Uint8List? bytesValue;

  /// length-delimited 尝试按嵌套 message 解析的结果，失败为 null。
  final List<WireField>? nested;

  const WireField(this.number, this.wireType,
      {this.intValue, this.bytesValue, this.nested});

  /// length-delimited 且是合法 UTF-8 时的字符串值。
  String? get stringValue {
    final b = bytesValue;
    if (b == null) return null;
    try {
      final s = utf8.decode(b);
      // 控制字符太多说明大概率不是字符串。
      final ctrl = s.codeUnits.where((c) => c < 0x20 && c != 0x0A).length;
      return ctrl == 0 ? s : null;
    } on FormatException {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
        'field': number,
        'wireType': wireType,
        if (intValue != null) 'value': intValue,
        if (bytesValue != null) 'bytes': bytesValue!.length,
        if (stringValue != null) 'string': stringValue,
        if (nested != null) 'nested': nested!.map((f) => f.toJson()).toList(),
      };

  @override
  String toString() {
    final v = intValue ?? stringValue ?? '${bytesValue?.length} bytes';
    return '#$number (wt$wireType) = $v';
  }
}

class WireParseException implements Exception {
  final String message;
  final int offset;
  WireParseException(this.message, this.offset);
  @override
  String toString() => 'WireParseException at $offset: $message';
}

/// 解析一段 protobuf 字节。数据不完整/不合法时抛 [WireParseException]。
List<WireField> parseWire(List<int> data, {int maxDepth = 8}) {
  final bytes = data is Uint8List ? data : Uint8List.fromList(data);
  return _parse(bytes, 0, bytes.length, 0, maxDepth);
}

List<WireField> _parse(Uint8List b, int start, int end, int depth, int maxDepth) {
  final fields = <WireField>[];
  var pos = start;
  while (pos < end) {
    final tagStart = pos;
    final (tag, next) = _readVarint(b, pos, end);
    pos = next;
    final number = tag >> 3;
    final wireType = tag & 7;
    if (number == 0) throw WireParseException('field number 0', tagStart);
    switch (wireType) {
      case 0:
        final (v, n) = _readVarint(b, pos, end);
        pos = n;
        fields.add(WireField(number, wireType, intValue: v));
      case 1:
        if (pos + 8 > end) throw WireParseException('truncated fixed64', pos);
        final v = ByteData.sublistView(b, pos, pos + 8).getUint64(0, Endian.little);
        pos += 8;
        fields.add(WireField(number, wireType, intValue: v));
      case 5:
        if (pos + 4 > end) throw WireParseException('truncated fixed32', pos);
        final v = ByteData.sublistView(b, pos, pos + 4).getUint32(0, Endian.little);
        pos += 4;
        fields.add(WireField(number, wireType, intValue: v));
      case 2:
        final (len, n) = _readVarint(b, pos, end);
        pos = n;
        if (len < 0 || pos + len > end) {
          throw WireParseException('length $len out of range', pos);
        }
        final slice = Uint8List.sublistView(b, pos, pos + len);
        List<WireField>? nested;
        if (depth < maxDepth && len > 0) {
          try {
            nested = _parse(b, pos, pos + len, depth + 1, maxDepth);
            if (nested.isEmpty) nested = null;
          } on WireParseException {
            nested = null; // 不是嵌套 message，按 bytes/字符串处理
          }
        }
        pos += len;
        fields.add(WireField(number, wireType,
            bytesValue: Uint8List.fromList(slice), nested: nested));
      default:
        throw WireParseException('unsupported wire type $wireType', tagStart);
    }
  }
  return fields;
}

/// 读 varint，返回 (值, 新位置)。最多 10 字节。
(int, int) _readVarint(Uint8List b, int pos, int end) {
  var result = 0;
  var shift = 0;
  var p = pos;
  while (true) {
    if (p >= end) throw WireParseException('truncated varint', pos);
    final byte = b[p++];
    result |= (byte & 0x7F) << shift;
    if (byte & 0x80 == 0) break;
    shift += 7;
    if (shift >= 70) throw WireParseException('varint too long', pos);
  }
  return (result, p);
}

/// zigzag 解码（sint32/sint64 用）。
int zigzagDecode(int v) => (v >> 1) ^ -(v & 1);
