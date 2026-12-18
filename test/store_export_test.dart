import 'dart:convert';

import 'package:flutter_grpc_inspector/src/export.dart';
import 'package:flutter_grpc_inspector/src/store.dart';
import 'package:test/test.dart';

void main() {
  group('GrpcCallStore', () {
    test('ring buffer evicts oldest', () {
      final store = GrpcCallStore(capacity: 3);
      for (var i = 0; i < 5; i++) {
        store.add(method: '/svc/M$i', streaming: false, requestMetadata: {});
      }
      expect(store.length, 3);
      // 最新在前，最旧两条已被淘汰
      expect(store.records.map((r) => r.method), ['/svc/M4', '/svc/M3', '/svc/M2']);
    });

    test('clear empties', () {
      final store = GrpcCallStore();
      store.add(method: '/svc/M', streaming: false, requestMetadata: {});
      store.clear();
      expect(store.length, 0);
    });
  });

  group('export', () {
    GrpcCallRecord sample() {
      final store = GrpcCallStore();
      final r = store.add(
        method: '/helloworld.Greeter/SayHello',
        streaming: false,
        requestMetadata: {'authorization': 'Bearer x'},
      );
      r.requests.add(RecordedMessage([0x0A, 0x03, ...'bob'.codeUnits]));
      r.responses.add(RecordedMessage([0x0A, 0x05, ...'hello'.codeUnits]));
      r.trailers = {'grpc-status': '0'};
      r.finish(statusCode: 0);
      return r;
    }

    test('exportJson contains method, status and wire fields', () {
      final decoded = jsonDecode(exportJson([sample()])) as List;
      final entry = decoded.single as Map;
      expect(entry['method'], '/helloworld.Greeter/SayHello');
      expect(entry['statusCode'], 0);
      final wire = ((entry['requests'] as List).single as Map)['wire'] as List;
      expect((wire.single as Map)['string'], 'bob');
    });

    test('exportHar has HAR structure', () {
      final decoded = jsonDecode(exportHar([sample()])) as Map;
      final log = decoded['log'] as Map;
      expect(log['version'], '1.2');
      final entry = (log['entries'] as List).single as Map;
      expect((entry['request'] as Map)['url'],
          'grpc:///helloworld.Greeter/SayHello');
      expect((entry['response'] as Map)['status'], 0);
    });
  });
}
