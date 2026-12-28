import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'editor_session.dart';

final class EditorServer {
  EditorServer._(this._http, this._session, this._assets) {
    _http.listen(_serve);
  }

  final HttpServer _http;
  final EditorSession _session;
  final Uri _assets;
  WebSocket? _client;
  String? _parent;
  String? _token;
  Future<void> _queue = Future.value();

  static Future<EditorServer> start(Directory root) async {
    final assets = await Isolate.resolvePackageUri(
      Uri.parse('package:fwp/src/editor/assets/index.html'),
    );
    if (assets == null || !await File.fromUri(assets).exists()) {
      throw StateError('FWP editor assets are missing.');
    }
    final session = EditorSession(root);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return EditorServer._(server, session, assets);
  }

  Uri get uri => Uri.parse('http://127.0.0.1:${_http.port}/');

  Map<String, String> connect(Uri parent) {
    if (parent.scheme != 'http' ||
        parent.host != '127.0.0.1' ||
        parent.userInfo.isNotEmpty) {
      throw StateError('Expected the local FWP window.');
    }
    _parent = parent.origin;
    final random = Random.secure();
    final token = _token = base64Url.encode(
      List.generate(32, (_) => random.nextInt(256)),
    );
    return {'uri': uri.toString(), 'token': token};
  }

  static const _types = {
    '/': 'text/html',
    '/editor.js': 'text/javascript',
    '/editor.css': 'text/css',
    '/editor.worker.js': 'text/javascript',
    '/LICENSE.txt': 'text/plain',
  };

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      final path = request.uri.path;
      if (_parent == null ||
          request.method != 'GET' ||
          request.headers.value(HttpHeaders.hostHeader) != uri.authority) {
        response.statusCode = HttpStatus.forbidden;
      } else if (path == '/ws' &&
          WebSocketTransformer.isUpgradeRequest(request)) {
        if (request.headers.value('origin') != uri.origin) {
          response.statusCode = HttpStatus.forbidden;
        } else {
          final socket = await WebSocketTransformer.upgrade(request);
          unawaited(_accept(socket));
          return;
        }
      } else if (_types.containsKey(path)) {
        response.headers
          ..set('X-Content-Type-Options', 'nosniff')
          ..set('Cache-Control', 'no-store')
          ..set(
            'Content-Security-Policy',
            "default-src 'self'; connect-src ${uri.origin.replaceFirst('http:', 'ws:')}; style-src 'self' 'unsafe-inline'; font-src 'self' data:; img-src 'self' data:; frame-ancestors $_parent",
          )
          ..set('Content-Type', '${_types[path]}; charset=utf-8');
        if (path == '/') {
          final html = await File.fromUri(_assets).readAsString();
          response.write(html.replaceAll('{{PARENT}}', _parent!));
        } else {
          await response.addStream(
            File.fromUri(_assets.resolve(path.substring(1))).openRead(),
          );
        }
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
    } on IOException {
      // A Flutter restart can destroy the frame during an asset request.
    }
  }

  void onFileChanged(Uri uri) {
    _queue = _queue.then((_) => _session.onFileChanged(uri));
  }

  Future<void> _accept(WebSocket socket) async {
    try {
      final messages = StreamIterator(socket);
      if (!await messages.moveNext().timeout(const Duration(seconds: 10)) ||
          _token == null ||
          messages.current != _token) {
        await socket.close(WebSocketStatus.policyViolation);
        return;
      }
      unawaited(_client?.close());
      _client = socket;
      _session.send = (event, data) =>
          socket.add(jsonEncode({'event': event, 'data': data}));
      while (await messages.moveNext() && _client == socket) {
        final Map<String, dynamic> message = jsonDecode(messages.current);
        final String method = message['method'];
        Future<void> respond() async {
          try {
            final result = await _session.handle(method, message['params']);
            if (_client == socket) {
              socket.add(jsonEncode({'id': message['id'], 'result': result}));
            }
          } catch (error) {
            if (_client != socket) return;
            socket.add(
              jsonEncode({'id': message['id'], 'error': error.toString()}),
            );
          }
        }

        // Queries can run concurrently once preceding document changes are visible.
        if (method.startsWith('textDocument/') ||
            method == 'completionItem/resolve') {
          unawaited(_queue.then((_) => respond()));
        } else {
          _queue = _queue.then((_) => respond());
        }
      }
    } catch (_) {
      await socket.close(WebSocketStatus.protocolError);
    } finally {
      if (_client == socket) {
        _client = null;
        _session.send = null;
      }
    }
  }

  Future<void> dispose() async {
    _token = null;
    _session.send = null;
    await _http.close(force: true);
    await _client?.close();
    await _queue;
    await _session.dispose();
  }
}
