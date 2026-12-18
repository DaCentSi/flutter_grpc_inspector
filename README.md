# flutter_grpc_inspector

给 Flutter/Dart 的 gRPC 客户端用的流量调试工具。挂一个拦截器，每次调用的方法、元数据、请求/响应、状态码、耗时都会记下来，可以在 App 内看，也可以导出 JSON。

做这个是因为调机器人和 IoT 设备的 gRPC 接口时，抓包工具基本帮不上忙：HTTP/2 + protobuf，Charles 里看到的是一堆二进制。服务端日志又不一定拿得到。最后发现最实用的办法是在客户端拦截器里把调用记下来，顺手把 protobuf 字节拆开看。

## 接入

```yaml
dependencies:
  flutter_grpc_inspector:
    git: https://github.com/DaCentSi/flutter_grpc_inspector
```

```dart
import 'package:flutter_grpc_inspector/flutter_grpc_inspector.dart';

// 1. 建一个 store，默认保留最近 200 条
final store = GrpcCallStore();

// 2. 挂到生成的 Client 上
final client = GreeterClient(
  channel,
  interceptors: [GrpcInspectorInterceptor(store)],
);

// 3. 需要看的时候打开页面（比如摇一摇、设置页入口）
Navigator.of(context).push(
  MaterialPageRoute(builder: (_) => GrpcInspectorPage(store: store)),
);
```

只在 debug 包里挂就行，release 不加拦截器，零开销。

## 能看到什么

- 方法路径、unary/streaming、开始时间、耗时
- 请求元数据、响应 headers、trailers
- gRPC 状态码和错误信息
- 请求/响应消息：是 protobuf 生成类的话显示 proto3 JSON，不是的话按 wire format 拆字段

导出：

```dart
final json = exportJson(store.records); // 含 wire 解析结果，贴 issue 用
final har = exportHar(store.records);   // HAR 风格，Charles/Proxyman 能打开
```

## 没有 .proto 也能看

`parseWire` 是独立的通用解析器，不依赖生成的代码。给它一段 protobuf 字节，它按 wire format 拆出 field number、wire type 和值：varint、fixed32/64 直接给整数，length-delimited 会尝试按嵌套 message 解析，失败再退回字符串/原始字节。

```dart
for (final f in parseWire(bytes)) {
  print(f); // #1 (wt0) = 150
}
```

当然，没有 .proto 就不知道字段名和语义，枚举、packed repeated、map 这些只能看到原始结构。够定位问题了，要精确语义还是得对着 .proto 看。

## 限制

- 只做客户端。服务端拦截不在范围内。
- 流式调用：请求消息逐条记录；响应流是单订阅的，拦截器里没法再 listen 一份，所以响应不逐条记录，只记 headers、trailers 和最终状态。unary 调用没有这个问题。
- 单条消息默认最多存 64KB，超过截断（`maxMessageBytes` 可调）。store 默认保留 200 条，满了淘汰最旧的。
- HAR 导出是近似映射，gRPC 不是 HTTP 请求，字段对不齐的地方按能填的填。

## 结构

```
lib/src/interceptor.dart   ClientInterceptor 实现
lib/src/store.dart         记录模型 + 环形缓冲（纯 Dart）
lib/src/wire_parser.dart   protobuf wire 解析（纯 Dart）
lib/src/export.dart        JSON / HAR 导出
lib/src/ui/                列表+详情页
```

核心逻辑不依赖 Flutter，可以单独测。`dart run example/main.dart` 能跑 wire 解析的演示。

## License

MIT
