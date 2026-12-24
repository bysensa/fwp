import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';

/// Serial LSP client. The session waits for each request before issuing another.
final class AnalysisServer {
  AnalysisServer._(this._process, this._lib)
    : _reader = ChunkedStreamReader(_process.stdout);

  final Process _process;
  final Uri _lib;
  final ChunkedStreamReader<int> _reader;
  final _errors = <Uri, String>{};
  int _id = 0;
  bool _closed = false;

  static Future<AnalysisServer> start(Directory root) async {
    final process = await Process.start(Platform.resolvedExecutable, [
      'language-server',
      '--suppress-analytics',
      '--no-plugins',
    ], workingDirectory: root.path);
    process.stderr.listen(stderr.add);
    final uri = root.absolute.uri;
    final server = AnalysisServer._(process, uri.resolve('lib/'));
    try {
      final result = await server._request('initialize', {
        'processId': pid,
        'rootUri': uri.toString(),
        'workspaceFolders': [
          {'uri': uri.toString(), 'name': 'fwp'},
        ],
        'capabilities': <String, Object>{},
      });
      server._send({'method': 'initialized', 'params': <String, Object>{}});
      if (result['capabilities']?['experimental']?['workspaceAnalysisComplete'] ==
          null) {
        throw UnsupportedError(
          'FWP requires the Dart SDK bundled with Flutter 3.50 or later.',
        );
      }
      return server;
    } catch (_) {
      await server.dispose();
      rethrow;
    }
  }

  void _send(Map<String, Object?> message) {
    final data = utf8.encode(jsonEncode({'jsonrpc': '2.0', ...message}));
    _process.stdin
      ..write('Content-Length: ${data.length}\r\n\r\n')
      ..add(data);
  }

  Future<Map<String, dynamic>> _read() async {
    final header = StringBuffer();
    while (!header.toString().endsWith('\r\n\r\n')) {
      final byte = await _reader.readChunk(1);
      if (byte.isEmpty) throw StateError('Analysis server disconnected.');
      header.writeCharCode(byte.single);
      if (header.length > 8192)
        throw const FormatException('Invalid LSP header.');
    }
    final size = RegExp(
      r'content-length:\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(header.toString())?.group(1);
    if (size == null)
      throw const FormatException('Missing LSP Content-Length.');
    final data = await _reader.readBytes(int.parse(size));
    return jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
  }

  void _diagnostics(Map<String, dynamic> params) {
    final uri = Uri.parse(params['uri']);
    if (!uri.toString().startsWith(_lib.toString())) return;
    _errors.remove(uri);
    for (final item in params['diagnostics']) {
      if (item['severity'] == 1) {
        final line = item['range']['start']['line'] + 1;
        _errors[uri] = '${uri.toFilePath()}:$line: ${item['message']}';
        break;
      }
    }
  }

  Future<dynamic> _request(
    String method, [
    Map<String, Object?>? params,
  ]) async {
    final id = ++_id;
    _send({'id': id, 'method': method, 'params': ?params});
    while (true) {
      final message = await _read().timeout(const Duration(seconds: 90));
      if (message['method'] != null) {
        if (message['method'] == 'textDocument/publishDiagnostics') {
          _diagnostics(message['params']);
        }
        if (message['id'] != null) {
          _send({
            'id': message['id'],
            'error': {'code': -32601, 'message': 'Unsupported client request'},
          });
        }
        continue;
      }
      if (message['id'] != id) continue;
      final error = message['error'];
      if (error != null) {
        if (error['code'] == -32601) {
          throw UnsupportedError(
            'Missing $method. Use the Dart SDK from Flutter 3.50 or later.',
          );
        }
        throw StateError('$method: ${error['message']}');
      }
      return message['result'];
    }
  }

  Future<void> waitForAnalysis() async {
    await _request('dart/workspace/analysis/complete');
  }

  Future<Map<String, dynamic>> getPreviews() async {
    final result = await _request('dart/workspace/getFlutterWidgetPreviews');
    if (result == null) throw StateError('No Flutter workspace found.');
    _errors.removeWhere((uri, _) => !File.fromUri(uri).existsSync());
    if (_errors.isNotEmpty) throw FormatException(_errors.values.join('\n'));
    // A package can contain independent packages, e.g. example/. The
    // workspace request includes those even though the runner cannot import
    // them from the package that owns this session.
    final workspace = result as Map<String, dynamic>;
    (workspace['previews'] as List).removeWhere(
      (p) => !(p['scriptUri'] as String).startsWith(_lib.toString()),
    );
    return workspace;
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    try {
      await _request('shutdown').timeout(const Duration(seconds: 2));
      _send({'method': 'exit'});
      await _process.stdin.close();
      await _process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      _process.kill();
    } finally {
      await _reader.cancel();
    }
  }
}
