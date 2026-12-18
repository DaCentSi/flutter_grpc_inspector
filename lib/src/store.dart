/// 调用记录与环形缓冲存储。纯 Dart，不依赖 Flutter。
library;

import 'dart:async';
import 'dart:convert';

/// 一条请求/响应消息。
class RecordedMessage {
  final List<int> bytes;

  /// GeneratedMessage 的 proto3 JSON 表示，非 protobuf 消息为 null。
  final String? json;
  final DateTime at;

  RecordedMessage(this.bytes, {this.json, DateTime? at}) : at = at ?? DateTime.now();

  int get size => bytes.length;

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'size': size,
        'base64': base64Encode(bytes),
        if (json != null) 'json': json,
      };
}

/// 一次 RPC 的完整记录。字段随调用进行逐步填充。
class GrpcCallRecord {
  final int id;

  /// 形如 /package.Service/Method
  final String method;
  final bool streaming;
  final DateTime startedAt;
  final Map<String, String> requestMetadata;
  final List<RecordedMessage> requests = [];
  final List<RecordedMessage> responses = [];

  Map<String, String>? responseMetadata;
  Map<String, String>? trailers;

  /// gRPC 状态码，0=OK。未结束为 null。
  int? statusCode;
  String? error;
  DateTime? endedAt;

  GrpcCallRecord({
    required this.id,
    required this.method,
    required this.streaming,
    required this.requestMetadata,
    DateTime? startedAt,
  }) : startedAt = startedAt ?? DateTime.now();

  bool get completed => endedAt != null;
  bool get ok => statusCode == 0 && error == null;
  int? get durationMs => endedAt?.difference(startedAt).inMilliseconds;

  void finish({int? statusCode, String? error}) {
    if (completed) return;
    this.statusCode = statusCode ?? this.statusCode;
    this.error = error ?? this.error;
    endedAt = DateTime.now();
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'method': method,
        'streaming': streaming,
        'startedAt': startedAt.toIso8601String(),
        'durationMs': durationMs,
        'statusCode': statusCode,
        'error': error,
        'requestMetadata': requestMetadata,
        'responseMetadata': responseMetadata,
        'trailers': trailers,
        'requests': requests.map((m) => m.toJson()).toList(),
        'responses': responses.map((m) => m.toJson()).toList(),
      };
}

/// 环形缓冲：超过容量淘汰最旧的。UI 通过 [changes] 监听刷新。
class GrpcCallStore {
  final int capacity;
  final List<GrpcCallRecord> _records = [];
  final _changes = StreamController<void>.broadcast();
  int _nextId = 1;

  GrpcCallStore({this.capacity = 200});

  /// 最新在前。
  List<GrpcCallRecord> get records => List.unmodifiable(_records.reversed);
  Stream<void> get changes => _changes.stream;
  int get length => _records.length;

  GrpcCallRecord add({
    required String method,
    required bool streaming,
    required Map<String, String> requestMetadata,
  }) {
    final record = GrpcCallRecord(
      id: _nextId++,
      method: method,
      streaming: streaming,
      requestMetadata: Map.of(requestMetadata),
    );
    _records.add(record);
    while (_records.length > capacity) {
      _records.removeAt(0);
    }
    notify();
    return record;
  }

  void notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  void clear() {
    _records.clear();
    notify();
  }

  Future<void> dispose() => _changes.close();
}
