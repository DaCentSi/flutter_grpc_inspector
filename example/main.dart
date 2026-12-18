// ignore_for_file: avoid_print
/// 最小示例：wire 解析（可直接 dart run example/main.dart）。
///
/// 挂拦截器的完整用法见 README，核心就三行：
///   final store = GrpcCallStore();
///   final client = GreeterClient(channel,
///       interceptors: [GrpcInspectorInterceptor(store)]);
///   // 打开调试页：GrpcInspectorPage(store: store)
library;

import 'package:flutter_grpc_inspector/src/wire_parser.dart';

void main() {
  // 一段没有 .proto 的 protobuf 字节：
  // field 1 varint = 150, field 2 string = "testing", field 3 { field 1 = 1 }
  final bytes = [
    0x08, 0x96, 0x01, //
    0x12, 0x07, ...'testing'.codeUnits,
    0x1A, 0x02, 0x08, 0x01,
  ];
  for (final field in parseWire(bytes)) {
    print(field);
    field.nested?.forEach((f) => print('  $f'));
  }
}
