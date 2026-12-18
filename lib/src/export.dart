/// 导出为 JSON 或 HAR 风格日志，方便贴到 issue 或用现有工具打开。
library;

import 'dart:convert';

import 'store.dart';
import 'wire_parser.dart';

/// 全部记录的 JSON。消息附带 wire 解析结果（解析失败则省略）。
String exportJson(List<GrpcCallRecord> records) {
  final list = records.map((r) {
    final json = r.toJson();
    json['requests'] = r.requests.map(_messageJson).toList();
    json['responses'] = r.responses.map(_messageJson).toList();
    return json;
  }).toList();
  return const JsonEncoder.withIndent('  ').convert(list);
}

Map<String, Object?> _messageJson(RecordedMessage m) {
  final json = m.toJson();
  try {
    json['wire'] = parseWire(m.bytes).map((f) => f.toJson()).toList();
  } on WireParseException {
    // 不是合法 protobuf 就不附
  }
  return json;
}

/// HAR 1.2 风格：每个 RPC 一条 entry，method 用 POST，url 用 grpc://方法路径。
/// 不是标准 HTTP 流量，Charles/Proxyman 能打开但字段是近似映射。
String exportHar(List<GrpcCallRecord> records) {
  final entries = records.map((r) {
    final reqBytes = r.requests.fold<int>(0, (s, m) => s + m.size);
    final respBytes = r.responses.fold<int>(0, (s, m) => s + m.size);
    return {
      'startedDateTime': r.startedAt.toIso8601String(),
      'time': r.durationMs ?? 0,
      'request': {
        'method': 'POST',
        'url': 'grpc://${r.method}',
        'httpVersion': 'HTTP/2',
        'headers': _headers(r.requestMetadata),
        'bodySize': reqBytes,
        'postData': {
          'mimeType': 'application/grpc',
          'text': r.requests.map((m) => base64Encode(m.bytes)).join('\n'),
        },
      },
      'response': {
        'status': r.statusCode ?? -1,
        'statusText': r.error ?? (r.ok ? 'OK' : ''),
        'httpVersion': 'HTTP/2',
        'headers': _headers({...?r.responseMetadata, ...?r.trailers}),
        'bodySize': respBytes,
        'content': {
          'size': respBytes,
          'mimeType': 'application/grpc',
          'text': r.responses.map((m) => base64Encode(m.bytes)).join('\n'),
          'encoding': 'base64',
        },
      },
      'cache': <String, Object?>{},
      'timings': {'send': 0, 'wait': r.durationMs ?? 0, 'receive': 0},
    };
  }).toList();
  return const JsonEncoder.withIndent('  ').convert({
    'log': {
      'version': '1.2',
      'creator': {'name': 'flutter_grpc_inspector', 'version': '0.1.0'},
      'entries': entries,
    },
  });
}

List<Map<String, String>> _headers(Map<String, String> metadata) =>
    metadata.entries.map((e) => {'name': e.key, 'value': e.value}).toList();
