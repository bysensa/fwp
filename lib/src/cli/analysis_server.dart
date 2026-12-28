import 'dart:async';
import 'dart:io';

import 'lsp_connection.dart';

/// Catalog analysis always sees the files on disk.
final class AnalysisServer {
  AnalysisServer._(this._connection, this._lib);

  final LspConnection _connection;
  final Uri _lib;
  final _errors = <Uri, String>{};

  // Dart 3.13 reports analysis cycles through $/analyzerStatus. Start waiting
  // before initialization so an early idle notification cannot be lost.
  // Null selects the explicit completion request on newer servers.
  Completer<bool>? _analysis = Completer<bool>();

  static Future<AnalysisServer> start(Directory root) async {
    final connection = await LspConnection.start(root);
    final server = AnalysisServer._(
      connection,
      root.absolute.uri.resolve('lib/'),
    );
    connection.onNotification = (method, params) {
      switch (method) {
        case 'textDocument/publishDiagnostics':
          server._diagnostics(params);
        case r'$/analyzerStatus':
          server._onAnalysisStatus(params['isAnalyzing']);
      }
    };
    try {
      final capabilities = await connection.initialize(root, {});
      if (capabilities['experimental']?['workspaceAnalysisComplete'] != null) {
        server._analysis = null;
      } else {
        unawaited(
          connection.done.then((_) {
            final analysis = server._analysis!;
            if (!analysis.isCompleted) analysis.complete(false);
          }),
        );
      }
      return server;
    } catch (_) {
      await server.dispose();
      rethrow;
    }
  }

  void _onAnalysisStatus(bool isAnalyzing) {
    final analysis = _analysis;
    if (analysis == null) return;
    if (isAnalyzing) {
      if (analysis.isCompleted) _analysis = Completer<bool>();
    } else if (!analysis.isCompleted) {
      analysis.complete(true);
    }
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

  Future<void> waitForAnalysis() async {
    final analysis = _analysis;
    if (analysis == null) {
      await _connection.request('dart/workspace/analysis/complete');
    } else if (!await analysis.future.timeout(const Duration(seconds: 90))) {
      throw StateError('Analysis server disconnected.');
    }
  }

  Future<Map<String, dynamic>> getPreviews() async {
    final result = await _connection.request(
      'dart/workspace/getFlutterWidgetPreviews',
    );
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

  Future<void> dispose() => _connection.dispose();
}
