import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:async/async.dart';

/// One reader owns stdout, including while the server is calling back into us.
final class LspConnection {
  LspConnection._(this._process)
    : _reader = ChunkedStreamReader(_process.stdout) {
    _listening = _listen();
  }

  final Process _process;
  final ChunkedStreamReader<int> _reader;
  final _pending = <int, Completer<Object?>>{};
  late final Future<void> _listening;
  int _id = 0;
  bool _closed = false;
  bool _disconnected = false;

  Future<void> get done => _listening;

  void Function(String method, Map<String, dynamic> params)? onNotification;
  Future<Object?> Function(String method, Map<String, dynamic> params)?
  onRequest;

  static Future<LspConnection> start(Directory root) async {
    final process = await Process.start(Platform.resolvedExecutable, [
      'language-server',
      '--suppress-analytics',
      '--no-plugins',
    ], workingDirectory: root.path);
    process.stderr.listen(stderr.add);
    return LspConnection._(process);
  }

  Future<Map<String, dynamic>> initialize(
    Directory root,
    Map<String, Object> capabilities,
  ) async {
    final uri = root.absolute.uri.toString();
    final result = await request('initialize', {
      'processId': pid,
      'rootUri': uri,
      'workspaceFolders': [
        {'uri': uri, 'name': 'fwp'},
      ],
      'capabilities': capabilities,
    }) as Map<String, dynamic>;
    notify('initialized', {});
    return result['capabilities'];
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
      if (header.length > 8192) {
        throw const FormatException('Invalid LSP header.');
      }
    }
    final size = RegExp(
      r'content-length:\s*(\d+)',
      caseSensitive: false,
    ).firstMatch(header.toString())?.group(1);
    if (size == null) {
      throw const FormatException('Missing LSP Content-Length.');
    }
    final data = await _reader.readBytes(int.parse(size));
    return jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
  }

  void notify(String method, Map<String, Object?> params) {
    if (!_disconnected) _send({'method': method, 'params': params});
  }

  Future<Object?> request(String method, [Map<String, Object?>? params]) async {
    if (_disconnected) throw StateError('Analysis server disconnected.');
    final id = ++_id;
    final result = _pending[id] = Completer<Object?>();
    try {
      _send({'id': id, 'method': method, 'params': ?params});
      return await result.future.timeout(const Duration(seconds: 90));
    } finally {
      _pending.remove(id);
    }
  }

  Future<void> _reply(
    Object id,
    String method,
    Map<String, dynamic> params,
  ) async {
    try {
      final result = await onRequest?.call(method, params);
      if (!_disconnected) _send({'id': id, 'result': result});
    } catch (error) {
      if (!_disconnected) {
        _send({
          'id': id,
          'error': {'code': -32603, 'message': '$error'},
        });
      }
    }
  }

  Future<void> _listen() async {
    try {
      while (true) {
        final message = await _read();
        final id = message['id'];
        final String? method = message['method'];
        if (method != null) {
          final Map<String, dynamic> params =
              message['params'] ?? <String, dynamic>{};
          if (id == null) {
            onNotification?.call(method, params);
          } else if (onRequest != null) {
            unawaited(_reply(id, method, params));
          } else {
            _send({
              'id': id,
              'error': {
                'code': -32601,
                'message': 'Unsupported client request',
              },
            });
          }
          continue;
        }
        final pending = _pending.remove(id);
        if (pending == null) continue;
        final error = message['error'];
        if (error == null) {
          pending.complete(message['result']);
        } else if (error['code'] == -32601) {
          pending.completeError(
            UnsupportedError(error['message'] ?? 'Unsupported LSP method.'),
          );
        } else {
          pending.completeError(
            StateError(error['message'] ?? 'LSP request failed'),
          );
        }
      }
    } catch (error) {
      _disconnected = true;
      for (final request in _pending.values) {
        request.completeError(error);
      }
      _pending.clear();
    }
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    try {
      await request('shutdown').timeout(const Duration(seconds: 2));
      _send({'method': 'exit'});
      await _process.stdin.close();
      await _process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      _process.kill();
    } finally {
      await _reader.cancel();
      await _listening;
    }
  }
}
