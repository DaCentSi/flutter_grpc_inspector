import 'dart:async';

import 'package:flutter_grpc_inspector/src/interceptor.dart';
import 'package:flutter_grpc_inspector/src/store.dart';
import 'package:grpc/grpc.dart';
import 'package:test/test.dart';

/// ResponseFuture 只能用 ClientCall 构造，这里造一个假的：
/// headers/trailers 直接给值，then/catchError 转发到自己的 future。
class _FakeResponseFuture extends ResponseFuture<String> {
  final Future<String> _inner;
  final Map<String, String> _trailers;

  _FakeResponseFuture(this._inner, this._trailers)
      : super(ClientCall<String, String>(
          ClientMethod('/svc/M', (s) => s.codeUnits, String.fromCharCodes),
          const Stream.empty(),
          CallOptions(),
        ));

  @override
  Future<Map<String, String>> get headers async => {};
  @override
  Future<Map<String, String>> get trailers async => _trailers;
  @override
  Future<S> then<S>(FutureOr<S> Function(String) onValue,
          {Function? onError}) =>
      _inner.then(onValue, onError: onError);
  @override
  Future<String> catchError(Function onError,
          {bool Function(Object)? test}) =>
      _inner.catchError(onError, test: test);
}

void main() {
  final method = ClientMethod<String, String>(
    '/helloworld.Greeter/SayHello',
    (s) => s.codeUnits,
    String.fromCharCodes,
  );

  test('unary success is captured', () async {
    final store = GrpcCallStore();
    final interceptor = GrpcInspectorInterceptor(store);
    final future = interceptor.interceptUnary(
      method,
      'bob',
      CallOptions(metadata: {'x-token': '1'}),
      (m, req, opts) =>
          _FakeResponseFuture(Future.value('hello bob'), {'grpc-status': '0'}),
    );
    expect(await future, 'hello bob');
    await Future<void>.delayed(Duration.zero);

    final record = store.records.single;
    expect(record.method, '/helloworld.Greeter/SayHello');
    expect(record.requestMetadata, {'x-token': '1'});
    expect(record.requests.single.bytes, 'bob'.codeUnits);
    expect(record.responses.single.bytes, 'hello bob'.codeUnits);
    expect(record.statusCode, 0);
    expect(record.completed, isTrue);
    expect(record.durationMs, isNotNull);
  });

  test('unary error is captured', () async {
    final store = GrpcCallStore();
    final interceptor = GrpcInspectorInterceptor(store);
    final future = interceptor.interceptUnary(
      method,
      'bob',
      CallOptions(),
      (m, req, opts) => _FakeResponseFuture(
        Future.error(GrpcError.unavailable('down')),
        {'grpc-status': '14'},
      ),
    );
    await expectLater(future, throwsA(isA<GrpcError>()));
    await Future<void>.delayed(Duration.zero);

    final record = store.records.single;
    expect(record.statusCode, 14);
    expect(record.error, contains('down'));
    expect(record.ok, isFalse);
  });
}
