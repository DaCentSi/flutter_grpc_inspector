/// ClientInterceptor 实现：挂到生成的 Client 上即可捕获全部调用。
///
/// 用法：`MyClient(channel, interceptors: [GrpcInspectorInterceptor(store)])`
library;

import 'dart:async';

import 'package:grpc/grpc.dart';
import 'package:protobuf/protobuf.dart';

import 'store.dart';

class GrpcInspectorInterceptor extends ClientInterceptor {
  final GrpcCallStore store;

  /// 单条消息记录上限（字节），超过只记大小不存内容。0 表示不限。
  final int maxMessageBytes;

  GrpcInspectorInterceptor(this.store, {this.maxMessageBytes = 64 * 1024});

  RecordedMessage _recordBytes(List<int> bytes, Object? message) {
    String? json;
    if (message is GeneratedMessage) {
      try {
        json = message.writeToJson();
      } catch (_) {
        json = null;
      }
    }
    final kept = (maxMessageBytes > 0 && bytes.length > maxMessageBytes)
        ? bytes.sublist(0, maxMessageBytes)
        : bytes;
    return RecordedMessage(kept, json: json);
  }

  RecordedMessage _recordResponse<R>(R response) {
    if (response is GeneratedMessage) {
      return _recordBytes(response.writeToBuffer(), response);
    }
    // 非 protobuf 响应拿不到原始字节，退化为 toString。
    return RecordedMessage(response.toString().codeUnits);
  }

  void _watchMetadata(Response response, GrpcCallRecord record) {
    response.headers.then((h) {
      record.responseMetadata = h;
      store.notify();
    }).catchError((_) {});
    response.trailers.then((t) {
      record.trailers = t;
      final status = int.tryParse(t['grpc-status'] ?? '');
      if (status != null) record.statusCode = status;
      store.notify();
    }).catchError((_) {});
  }

  @override
  ResponseFuture<R> interceptUnary<Q, R>(
    ClientMethod<Q, R> method,
    Q request,
    CallOptions options,
    ClientUnaryInvoker<Q, R> invoker,
  ) {
    final record = store.add(
      method: method.path,
      streaming: false,
      requestMetadata: options.metadata,
    );
    try {
      record.requests.add(_recordBytes(method.requestSerializer(request), request));
    } catch (_) {
      // 序列化失败不影响正常调用
    }
    final future = invoker(method, request, options);
    _watchMetadata(future, record);
    // 旁路监听，不改变返回给调用方的 future。
    future.then((response) {
      record.responses.add(_recordResponse(response));
      record.finish(statusCode: record.statusCode ?? 0);
      store.notify();
    }).catchError((Object e) {
      record.finish(
        statusCode: e is GrpcError ? e.code : record.statusCode,
        error: e.toString(),
      );
      store.notify();
    });
    return future;
  }

  @override
  ResponseStream<R> interceptStreaming<Q, R>(
    ClientMethod<Q, R> method,
    Stream<Q> requests,
    CallOptions options,
    ClientStreamingInvoker<Q, R> invoker,
  ) {
    final record = store.add(
      method: method.path,
      streaming: true,
      requestMetadata: options.metadata,
    );
    // 包装请求流逐条记录。响应流是单订阅的，拦截器里不能再 listen，
    // 所以响应消息不逐条记录，只记 headers/trailers 和最终状态。
    final tapped = requests.map((req) {
      try {
        record.requests.add(_recordBytes(method.requestSerializer(req), req));
        store.notify();
      } catch (_) {}
      return req;
    });
    final stream = invoker(method, tapped, options);
    _watchMetadata(stream, record);
    stream.trailers.then((t) {
      final status = int.tryParse(t['grpc-status'] ?? '');
      record.finish(
        statusCode: status ?? 0,
        error: (status != null && status != 0) ? t['grpc-message'] : null,
      );
      store.notify();
    }).catchError((Object e) {
      record.finish(
        statusCode: e is GrpcError ? e.code : record.statusCode,
        error: e.toString(),
      );
      store.notify();
    });
    return stream;
  }
}
