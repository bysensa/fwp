import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Match Flutter's widget preview scaffold, including the DDS auth path.
Uri buildInspectorUri(Uri devToolsUri, Uri vmServiceUri) => devToolsUri.replace(
  pathSegments: [
    ...devToolsUri.pathSegments.where((segment) => segment.isNotEmpty),
    'inspector',
  ],
  queryParameters: {
    ...devToolsUri.queryParameters,
    'embedMode': 'one',
    'uri': vmServiceUri.toString(),
  },
);

/// A single Chrome debug session controlled through Flutter's daemon protocol.
final class FlutterRunner {
  FlutterRunner._(this._process, this._connectEditor) {
    _process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => _log(line, error: true));
    _process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _receive,
          onDone: () {
            _stopping = true;
            if (!_started.isCompleted) _started.complete(false);
            for (final request in _pending.values) {
              request.completeError(StateError('Flutter disconnected.'));
            }
            _pending.clear();
          },
        );
  }

  final Process _process;
  final Future<Map<String, String>> Function(Uri) _connectEditor;
  Uri? _appUri;
  bool _editorRequested = false;

  final _started = Completer<bool>();
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  String? _appId;
  Uri? _devToolsUri;
  Uri? _vmServiceUri;
  bool _stopping = false;
  int _id = 0;
  bool _compileFailed = false;
  bool get compileFailed => _compileFailed;
  Future<int> get exitCode => _process.exitCode;

  static Future<FlutterRunner> start(
    Directory root, {
    required Future<Map<String, String>> Function(Uri) connectEditor,
  }) async {
    final process = await Process.start(
      'flutter',
      [
        'run',
        '--machine',
        '--no-pub',
        '-d',
        'chrome',
        '--web-hostname',
        '127.0.0.1',
        '--no-web-resources-cdn',
        '-t',
        '.dart_tool/fwp/main.dart',
      ],
      workingDirectory: root.path,
      runInShell: Platform.isWindows,
    );
    return FlutterRunner._(process, connectEditor);
  }

  void _log(String line, {bool error = false}) {
    if (line.trim() == 'FWP: request editor connection') {
      _editorRequested = true;
      unawaited(_sendEditorConnection());
      return;
    }
    if (line.trim() == 'FWP: request inspector connection') {
      unawaited(_connectInspector());
      return;
    }
    if (line.contains('Failed to compile application') ||
        line.contains('.dart:') && line.contains('Error:')) {
      _compileFailed = true;
    }
    if (line.isNotEmpty) (error ? stderr : stdout).writeln(line);
  }

  void _receive(String line) {
    if (!line.startsWith('[{')) {
      _log(line);
      return;
    }
    final List<dynamic> messages;
    try {
      messages = jsonDecode(line) as List<dynamic>;
    } on FormatException {
      _log(line);
      return;
    }
    for (final Map<String, dynamic> message in messages) {
      final params = message['params'];
      switch (message['event']) {
        case 'app.start':
          _appId = params['appId'];
        case 'app.debugPort':
          _vmServiceUri = Uri.tryParse(params['wsUri'] ?? '');
          unawaited(_connectInspector());
        case 'app.devTools':
          _devToolsUri = Uri.tryParse(params['uri'] ?? '');
          unawaited(_connectInspector());
        case 'app.started':
          if (!_started.isCompleted) _started.complete(true);
          unawaited(_connectInspector());
          stdout.writeln('FWP ready. Watching for changes (Ctrl+C to stop).');
        case 'app.webLaunchUrl':
          _appUri = Uri.tryParse(params['url']);
          unawaited(_sendEditorConnection());
          stdout.writeln('Preview server: ${params['url']}');
        case 'app.log':
          _log(params['log'], error: params['error'] == true);
        case 'daemon.logMessage':
        case 'daemon.log':
          _log(
            params['message'] ?? params['log'] ?? '',
            error: params['level'] == 'error',
          );
        case null:
          _pending.remove(message['id'])?.complete(message);
      }
    }
  }

  Future<void> _sendEditorConnection() async {
    final app = _appUri;
    if (!_editorRequested || app == null || _stopping) return;
    _editorRequested = false;
    try {
      final params = await _connectEditor(app);
      await _send('app.callServiceExtension', {
        'methodName': 'ext.fwp.setEditorConnection',
        'params': params,
      });
    } catch (_) {
      stderr.writeln('Could not connect editor. Retry from Code.');
    }
  }

  Future<void> _connectInspector() async {
    final server = _devToolsUri;
    final service = _vmServiceUri;
    if (!_started.isCompleted || server == null || service == null) return;
    if (!server.hasAuthority || !service.hasAuthority) return;
    final uri = buildInspectorUri(server, service);
    // app.started can precede registration of the extension in the web isolate.
    // This must never delay reloads or prevent an app from starting.
    for (final delay in [0, 150, 400, 900, 1800]) {
      if (delay != 0) await Future<void>.delayed(Duration(milliseconds: delay));
      if (_stopping) return;
      try {
        await _send('app.callServiceExtension', {
          'methodName': 'ext.fwp.setInspectorUri',
          'params': {'uri': uri.toString()},
        });
        return;
      } on StateError {
        // The new isolate may still be starting.
      } on TimeoutException {
        break;
      } on IOException {
        break;
      }
    }
    if (!_stopping) {
      stderr.writeln('DevTools unavailable. Retry from Inspector → Widget.');
    }
  }

  Future<Map<String, dynamic>> _send(
    String method, [
    Map<String, Object>? params,
  ]) async {
    final id = ++_id;
    final request = Completer<Map<String, dynamic>>();
    _pending[id] = request;
    try {
      _process.stdin.writeln(
        jsonEncode([
          {
            'id': id,
            'method': method,
            'params': {'appId': _appId, ...?params},
          },
        ]),
      );
      final reply = await request.future.timeout(const Duration(seconds: 90));
      if (reply['error'] != null) throw StateError('${reply['error']}');
      return reply;
    } finally {
      _pending.remove(id);
    }
  }

  Future<void> reload({bool fullRestart = false}) async {
    if (!await _started.future) return;
    _compileFailed = false;
    if (_devToolsUri != null && _vmServiceUri != null) {
      // DevTools enables pause-on-start on connection. With an embedded
      // debugger, DWDS can pause the client that should resume the app.
      // Keep watch's non-pausing launch mode for reload and restart.
      try {
        await _send('app.callServiceExtension', {
          'methodName': 'setFlag',
          'params': {'name': 'pause_isolates_on_start', 'value': 'false'},
        }).timeout(const Duration(seconds: 3));
      } on StateError {
        stderr.writeln('Flutter could not disable pause-on-start for reload.');
      } on TimeoutException {
        stderr.writeln('Timed out configuring Flutter for reload.');
      }
    }
    final response = await _send('app.restart', {
      'fullRestart': fullRestart,
      'reason': 'save',
    });
    final result = response['result'];
    if (result['code'] != 0) {
      if (!fullRestart && !_compileFailed) {
        stderr.writeln(
          'Hot reload rejected. Restarting, widget state will reset.',
        );
        return reload(fullRestart: true);
      }
      throw StateError(result['message'] ?? 'Compilation failed.');
    }
    if (fullRestart) unawaited(_connectInspector());
    stdout.writeln(fullRestart ? 'Restarted previews.' : 'Reloaded previews.');
  }

  Future<void> stop() async {
    _stopping = true;
    try {
      if (_appId != null && _started.isCompleted) {
        await _send('app.stop').timeout(const Duration(seconds: 4));
      } else {
        _process.kill(ProcessSignal.sigint);
      }
      await exitCode.timeout(const Duration(seconds: 4));
    } catch (_) {
      _process.kill();
      await exitCode.timeout(
        const Duration(seconds: 3),
        onTimeout: () {
          _process.kill(ProcessSignal.sigkill);
          return 1;
        },
      );
    }
  }
}
