/// 简单的调用列表 + 详情页。核心逻辑在 store/interceptor，这里只负责显示。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../export.dart';
import '../store.dart';
import '../wire_parser.dart';

class GrpcInspectorPage extends StatelessWidget {
  final GrpcCallStore store;
  const GrpcInspectorPage({super.key, required this.store});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('gRPC Inspector'),
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_all),
            tooltip: 'Copy JSON',
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: exportJson(store.records))),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Clear',
            onPressed: store.clear,
          ),
        ],
      ),
      body: StreamBuilder<void>(
        stream: store.changes,
        builder: (context, _) {
          final records = store.records;
          if (records.isEmpty) {
            return const Center(child: Text('No calls yet'));
          }
          return ListView.separated(
            itemCount: records.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final r = records[i];
              return ListTile(
                leading: Icon(
                  !r.completed
                      ? Icons.hourglass_top
                      : r.ok
                          ? Icons.check_circle
                          : Icons.error,
                  color: !r.completed
                      ? Colors.orange
                      : r.ok
                          ? Colors.green
                          : Colors.red,
                ),
                title: Text(r.method, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${r.streaming ? 'stream' : 'unary'} · '
                  'status ${r.statusCode ?? '-'} · '
                  '${r.durationMs ?? '-'}ms · '
                  'req ${r.requests.length} / resp ${r.responses.length}',
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => _DetailPage(record: r)),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _DetailPage extends StatelessWidget {
  final GrpcCallRecord record;
  const _DetailPage({required this.record});

  @override
  Widget build(BuildContext context) {
    final r = record;
    return Scaffold(
      appBar: AppBar(title: Text(r.method, overflow: TextOverflow.ellipsis)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _section('Status',
              'code: ${r.statusCode ?? '-'}\nduration: ${r.durationMs ?? '-'}ms'
              '${r.error != null ? '\nerror: ${r.error}' : ''}'),
          _section('Request metadata', _mapText(r.requestMetadata)),
          if (r.responseMetadata != null)
            _section('Response metadata', _mapText(r.responseMetadata!)),
          if (r.trailers != null) _section('Trailers', _mapText(r.trailers!)),
          for (var i = 0; i < r.requests.length; i++)
            _section('Request #$i (${r.requests[i].size} bytes)',
                _messageText(r.requests[i])),
          for (var i = 0; i < r.responses.length; i++)
            _section('Response #$i (${r.responses[i].size} bytes)',
                _messageText(r.responses[i])),
        ],
      ),
    );
  }

  Widget _section(String title, String body) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            SelectableText(body,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
          ],
        ),
      );

  String _mapText(Map<String, String> m) =>
      m.isEmpty ? '(empty)' : m.entries.map((e) => '${e.key}: ${e.value}').join('\n');

  String _messageText(RecordedMessage m) {
    if (m.json != null) return m.json!;
    try {
      return parseWire(m.bytes).map(_fieldText).join('\n');
    } on WireParseException catch (e) {
      return 'not valid protobuf: $e';
    }
  }

  String _fieldText(WireField f) {
    final head = '#${f.number} wt${f.wireType}';
    if (f.intValue != null) return '$head = ${f.intValue}';
    if (f.stringValue != null) return '$head = "${f.stringValue}"';
    if (f.nested != null) {
      final inner = f.nested!.map((n) => '  ${_fieldText(n)}').join('\n');
      return '$head {\n$inner\n}';
    }
    return '$head = ${f.bytesValue!.length} bytes';
  }
}
