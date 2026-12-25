import 'dart:io';

import 'lsp_connection.dart';

/// Catalog analysis always sees the files on disk.
final class AnalysisServer {
  AnalysisServer._(this._connection, this._lib);

  final LspConnection _connection;
  final Uri _lib;
  final _errors = <Uri, String>{};

  static Future<AnalysisServer> start(Directory root) async {
    final connection = await LspConnection.start(root);
    final server = AnalysisServer._(
      connection,
      root.absolute.uri.resolve('lib/'),
    );
    connection.onNotification = (method, params) {
      if (method == 'textDocument/publishDiagnostics')
        server._diagnostics(params);
    };
    try {
      final capabilities = await connection.initialize(root, {});
      if (capabilities['experimental']?['workspaceAnalysisComplete'] == null) {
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
    await _connection.request('dart/workspace/analysis/complete');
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
