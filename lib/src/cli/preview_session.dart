import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:watcher/watcher.dart';

import 'analysis_server.dart';
import 'code_generator.dart';
import 'editor_server.dart';
import 'flutter_runner.dart';

final class PreviewSession {
  PreviewSession(this.root);

  final Directory root;
  final _done = Completer<int>();
  final _generator = CodeGenerator();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  AnalysisServer? _server;
  Future<EditorServer>? _editor;
  FlutterRunner? _runner;
  Timer? _timer;
  bool _dirty = false;
  bool _dependenciesChanged = false;
  Future<void>? _refreshing;

  Future<Map<String, String>> _connectEditor(Uri origin) async {
    late final EditorServer editor;
    try {
      editor = await (_editor ??= EditorServer.start(root));
    } catch (_) {
      _editor = null;
      rethrow;
    }
    return editor.connect(origin);
  }

  void _finish(int code) {
    if (!_done.isCompleted) _done.complete(code);
  }

  Future<int> watch() async {
    final config = File.fromUri(
      root.uri.resolve('.dart_tool/package_config.json'),
    );
    if (!File.fromUri(root.uri.resolve('pubspec.yaml')).existsSync() ||
        !config.existsSync() ||
        !(jsonDecode(await config.readAsString())['packages'] as List).any(
          (p) => p['name'] == 'flutter',
        )) {
      throw StateError(
        'Run flutter pub get, then dart run fwp watch from a Flutter package root.',
      );
    }
    stdout.writeln('FWP  0.1.0');
    for (final signal in [
      ProcessSignal.sigint,
      if (!Platform.isWindows) ProcessSignal.sigterm,
    ]) {
      _subscriptions.add(signal.watch().listen((_) => _finish(0)));
    }
    final watcher = DirectoryWatcher(root.absolute.path);
    _subscriptions.add(
      watcher.events.listen(
        _onFile,
        onError: (Object error) {
          stderr.writeln('File watcher: $error');
          _finish(1);
        },
      ),
    );
    await watcher.ready;
    await refresh();
    return _done.future;
  }

  void _onFile(WatchEvent event) {
    if (_done.isCompleted) return;
    final uri = File(event.path).absolute.uri;
    if (uri == root.absolute.uri.resolve('pubspec.yaml')) {
      _dependenciesChanged = true;
    } else if (!uri.path.endsWith('.dart') ||
        !uri.path.startsWith(root.absolute.uri.resolve('lib/').path)) {
      return;
    }
    if (!_dependenciesChanged && _editor != null) {
      unawaited(_editor!.then((editor) => editor.onFileChanged(uri)));
    }
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 220), refresh);
  }

  Future<void> refresh() {
    _dirty = true;
    return _refreshing ??= _drain().whenComplete(() => _refreshing = null);
  }

  Future<void> _drain() async {
    while (_dirty && !_done.isCompleted) {
      _dirty = false;
      try {
        if (_dependenciesChanged) {
          _dependenciesChanged = false;
          stdout.writeln('Dependencies changed. Restarting Flutter…');
          await _stopProcesses();
          final result = await Process.run(
            'flutter',
            ['pub', 'get'],
            workingDirectory: root.path,
            runInShell: Platform.isWindows,
          );
          if (result.exitCode != 0) {
            _dependenciesChanged = true;
            throw FormatException(result.stderr.toString());
          }
        }
        _server ??= await AnalysisServer.start(root);
        await _server!.waitForAnalysis();
        final result = await _server!.getPreviews();
        if (_done.isCompleted || _dirty) continue;
        final code = _generator.generate(result);
        final target = File.fromUri(
          root.uri.resolve('.dart_tool/fwp/main.dart'),
        );
        if (await _generator.write(target, code) || _runner == null) {
          final declarations = (result['previews'] as List).where(
            (p) => p['packageName'] != null,
          );
          final count = declarations.map((p) => p['scriptUri']).toSet().length;
          stdout.writeln(
            'Found ${declarations.length} preview declaration${declarations.length == 1 ? '' : 's'} in $count file${count == 1 ? '' : 's'}.',
          );
        }
        if (_runner == null) {
          final runner = _runner = await FlutterRunner.start(
            root,
            connectEditor: _connectEditor,
          );
          unawaited(
            runner.exitCode.then((code) {
              if (_runner != runner || _done.isCompleted) return;
              _runner = null;
              if (code != 0 && runner.compileFailed) {
                stderr.writeln('Build failed. Waiting for changes.');
              } else {
                if (code != 0) {
                  stderr.writeln(
                    'Could not launch the preview. Check Flutter Web and Chrome.',
                  );
                }
                _finish(code);
              }
            }),
          );
        } else {
          try {
            await _runner!.reload();
          } on StateError catch (error) {
            stderr.writeln('$error Waiting for changes.');
          }
        }
      } on FormatException catch (error) {
        stderr.writeln('${error.message}\nWaiting for changes.');
      } catch (error) {
        stderr.writeln('FWP: $error');
        _finish(1);
      }
    }
  }

  Future<void> _stopProcesses() async {
    final runner = _runner;
    final server = _server;
    _runner = null;
    _server = null;
    await Future.wait([
      if (runner != null) runner.stop(),
      if (server != null) server.dispose(),
    ]);
  }

  Future<void> dispose() async {
    _finish(0);
    _timer?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _refreshing;
    await _stopProcesses();
    final editor = await _editor;
    await editor?.dispose();
  }
}
