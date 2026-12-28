import 'dart:async';
import 'dart:io';

import 'editor_files.dart';
import 'lsp_connection.dart';

/// The editor owns its LSP overlays for the lifetime of watch, not the iframe.
final class EditorSession {
  EditorSession(this.root) : files = EditorFiles(root);

  final Directory root;
  final EditorFiles files;
  final _documents = <Uri, EditorDocument>{};
  final _diagnostics = <Uri, List>{};
  final _actions = <Uri, Map<int, Map<String, dynamic>>>{};
  int _nextAction = 0;
  bool _executing = false;
  Uri? active;
  void Function(String event, Object data)? send;
  LspConnection? _lsp;
  Map<String, dynamic>? _legend;
  Future<void>? _starting;

  Future<void> start() =>
      _starting ??= _initialize().whenComplete(() => _starting = null);

  Future<void> _initialize() async {
    if (_lsp != null) return;
    final lsp = await LspConnection.start(root);
    try {
      lsp.onNotification = (method, params) {
        if (method != 'textDocument/publishDiagnostics') return;
        final uri = Uri.parse(params['uri']);
        final document = _documents[uri];
        if (document == null ||
            params['version'] != null &&
                params['version'] != document.version) {
          return;
        }
        _diagnostics[uri] = params['diagnostics'];
        send?.call('diagnostics', params);
      };
      lsp.onRequest = (method, params) async {
        if (method == 'workspace/applyEdit' && _executing) {
          try {
            await applyWorkspaceEdit(params['edit']);
            return {'applied': true};
          } catch (e) {
            send?.call('actionError', e.toString());
            return {'applied': false, 'failureReason': e.toString()};
          }
        }
        throw UnsupportedError('Unsupported server request $method.');
      };
      final capabilities = await lsp.initialize(root, {
        'workspace': {
          'applyEdit': true,
          'workspaceEdit': {'documentChanges': true},
        },
        'textDocument': {
          'publishDiagnostics': {'versionSupport': true},
          'hover': {
            'contentFormat': ['markdown', 'plaintext'],
          },
          'completion': {
            'completionItem': {
              'snippetSupport': true,
              'documentationFormat': ['markdown', 'plaintext'],
              'resolveSupport': {
                'properties': [
                  'additionalTextEdits',
                  'documentation',
                  'detail',
                ],
              },
            },
          },
          'codeAction': {
            'codeActionLiteralSupport': {
              'codeActionKind': {
                'valueSet': [
                  'quickfix',
                  'refactor',
                  'refactor.extract',
                  'refactor.inline',
                  'refactor.rewrite',
                  'source',
                  'source.organizeImports',
                  'source.fixAll',
                ],
              },
            },
          },
          'semanticTokens': {
            'requests': {'full': true},
            'formats': ['relative'],
            'tokenTypes': [
              'namespace',
              'type',
              'class',
              'enum',
              'interface',
              'struct',
              'typeParameter',
              'parameter',
              'variable',
              'property',
              'enumMember',
              'event',
              'function',
              'method',
              'macro',
              'keyword',
              'modifier',
              'comment',
              'string',
              'number',
              'regexp',
              'operator',
              'decorator',
            ],
            'tokenModifiers': [
              'declaration',
              'definition',
              'readonly',
              'static',
              'deprecated',
              'abstract',
              'async',
              'modification',
              'documentation',
              'defaultLibrary',
            ],
          },
        },
      });
      _legend = capabilities['semanticTokensProvider']?['legend'];
      _lsp = lsp;
      for (final doc in _documents.values) {
        _didOpen(doc);
      }
    } catch (_) {
      await lsp.dispose();
      rethrow;
    }
  }

  Map<String, Object?> restore() => {
    'documents': _documents.values.toList(),
    'active': active?.toString(),
    'legend': _legend,
    'diagnostics': {
      for (final d in _diagnostics.entries) d.key.toString(): d.value,
    },
  };

  void _didOpen(EditorDocument doc) {
    _lsp?.notify('textDocument/didOpen', {
      'textDocument': {
        'uri': doc.uri.toString(),
        'languageId': 'dart',
        'version': doc.version,
        'text': doc.content,
      },
    });
  }

  Future<EditorDocument> open(Uri uri) async {
    final existing = _documents[uri];
    if (existing != null) return existing;
    final doc = await files.open(uri);
    return _documents.putIfAbsent(doc.uri, () {
      _didOpen(doc);
      return doc;
    });
  }

  EditorDocument _document(Uri uri, [int? version]) {
    final doc = _documents[uri];
    if (doc == null) throw StateError('File is not open.');
    if (version != null && version != doc.version) {
      throw StateError('Stale document version.');
    }
    return doc;
  }

  void _replace(EditorDocument doc, String content) {
    doc.content = content;
    doc.version++;
    _actions.remove(doc.uri);
    _diagnostics.remove(doc.uri);
    _lsp?.notify('textDocument/didChange', {
      'textDocument': {'uri': doc.uri.toString(), 'version': doc.version},
      'contentChanges': [
        {'text': content},
      ],
    });
  }

  Future<void> change(Uri uri, int version, String content) async {
    final doc = _document(uri, version - 1);
    if (doc.readOnly) throw StateError('Read-only file.');
    _replace(doc, content);
  }

  Future<void> save(Uri uri) async {
    final doc = _document(uri);
    if (doc.readOnly) throw StateError('Read-only file.');
    if (!doc.dirty) return;
    try {
      await files.save(doc, doc.content);
    } finally {
      send?.call('status', {
        'uri': uri.toString(),
        'saved': doc.saved,
        'conflict': doc.conflict,
      });
    }
  }

  Future<void> saveAll() async {
    for (final doc in _documents.values.toList()) {
      if (doc.dirty) await save(doc.uri);
    }
  }

  Future<void> close(Uri uri) async {
    if (_documents.remove(uri) == null) return;
    if (active == uri) active = null;
    _actions.remove(uri);
    _diagnostics.remove(uri);
    _lsp?.notify('textDocument/didClose', {
      'textDocument': {'uri': uri.toString()},
    });
  }

  Future<void> onFileChanged(Uri uri) async {
    final doc = _documents[uri];
    if (doc == null) return;
    try {
      final current = await files.open(uri);
      if (current.uri != uri || current.readOnly != doc.readOnly) {
        throw StateError('File ownership changed.');
      }
      if (current.content == doc.saved && !doc.conflict) return;
      if (!doc.dirty || doc.content == current.content) {
        doc.saved = current.content;
        doc.conflict = false;
        if (doc.content != doc.saved) _replace(doc, doc.saved);
      } else {
        doc.conflict = current.content != doc.saved;
      }
    } on Object {
      doc.conflict = true;
    }
    send?.call('document', doc);
  }

  /// Validate the complete edit and all versions before touching any buffer.
  Future<void> applyWorkspaceEdit(Map<String, dynamic> edit) async {
    final changes = <Uri, ({List edits, int? version})>{};
    if (edit['changes'] case Map map) {
      for (final item in map.entries) {
        changes[Uri.parse(item.key)] = (
          edits: item.value as List,
          version: null,
        );
      }
    }
    for (final change in edit['documentChanges'] ?? []) {
      final target = change['textDocument'];
      if (target == null) {
        throw UnsupportedError('File operations are not supported.');
      }
      final uri = Uri.parse(target['uri']);
      if (changes.containsKey(uri)) {
        throw StateError('Duplicate document edit.');
      }
      changes[uri] = (
        edits: change['edits'] as List,
        version: target['version'] as int?,
      );
    }
    final staged = <EditorDocument, String>{};
    for (final item in changes.entries) {
      final uri = item.key;
      if (!await files.canEdit(uri)) {
        throw StateError('Action includes a read-only file.');
      }
      final doc = _documents[uri] ?? await files.open(uri);
      if (doc.readOnly ||
          doc.conflict ||
          item.value.version != null && doc.version != item.value.version) {
        throw StateError('Cannot apply changes to $uri.');
      }
      staged[doc] = _edited(doc.content, item.value.edits);
    }
    for (final doc in staged.keys) {
      _documents.putIfAbsent(doc.uri, () {
        _didOpen(doc);
        return doc;
      });
      _replace(doc, staged[doc]!);
      send?.call('document', doc);
    }
  }

  static String _edited(String text, List edits) {
    final lines = [0, for (final m in '\n'.allMatches(text)) m.end];
    int offset(Map p) {
      final int row = p['line'], col = p['character'];
      final start = lines[row];
      final end = row + 1 < lines.length ? lines[row + 1] - 1 : text.length;
      if (col < 0 || start + col > end) {
        throw const FormatException('Invalid edit range.');
      }
      return start + col;
    }

    final replacements = [
      for (final e in edits)
        (
          start: offset(e['range']['start']),
          end: offset(e['range']['end']),
          text: e['newText'] as String,
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final result = StringBuffer();
    int last = 0;
    for (final r in replacements) {
      if (r.start < last || r.end < r.start) {
        throw const FormatException('Overlapping edits.');
      }
      result
        ..write(text.substring(last, r.start))
        ..write(r.text);
      last = r.end;
    }
    return (result..write(text.substring(last))).toString();
  }

  Future<Object?> handle(String method, Map<String, dynamic> p) async {
    if (method == 'restore') {
      await start();
      _actions.clear();
      return restore();
    }
    if (method == 'saveAll') {
      await saveAll();
      return null;
    }
    final uri = method == 'open' && p['source'] != null
        ? File(p['source']).absolute.uri
        : Uri.parse(p['uri']);
    if (method == 'releaseActions') {
      final actions = _actions[uri];
      if (actions != null) {
        for (final id in p['ids']) {
          actions.remove(id);
        }
      }
      return null;
    }
    if (method == 'open') {
      final doc = await open(uri);
      active = doc.uri;
      return doc;
    }
    if (method == 'change') {
      await change(uri, p['version'], p['content']);
      return null;
    }
    final doc = _document(uri, p['version']);
    switch (method) {
      case 'activate':
        active = uri;
        return null;
      case 'save':
        await save(uri);
        return null;
      case 'close':
        await close(uri);
        return null;
      case 'reload':
      case 'overwrite':
        final disk = await files.open(uri);
        if (disk.uri != uri || doc.readOnly || disk.readOnly) {
          throw StateError('File ownership changed.');
        }
        doc.saved = disk.content;
        doc.conflict = false;
        if (method == 'overwrite') {
          await save(uri);
        } else {
          _replace(doc, disk.content);
        }
        send?.call('document', doc);
        return null;
      case 'applyAction':
        if (doc.readOnly) throw StateError('Read-only file.');
        final action = _actions[uri]?[p['id']];
        if (action == null) throw StateError('Code action expired.');
        final edit = action['edit'];
        if (edit != null) await applyWorkspaceEdit(edit);
        final command = action['command'];
        if (command != null) {
          _executing = true;
          try {
            await _lsp!.request('workspace/executeCommand', {
              'command': command is String ? command : command['command'],
              'arguments': command is String
                  ? action['arguments']
                  : command['arguments'],
            });
          } finally {
            _executing = false;
          }
        }
        return null;
    }

    // Only the operations used by Monaco may reach the language server.
    final params = <String, Object?>{
      'textDocument': {'uri': uri.toString()},
    };
    switch (method) {
      case 'textDocument/completion':
      case 'textDocument/hover':
      case 'textDocument/definition':
        params['position'] = p['position'];
        if (method == 'textDocument/completion') {
          params['context'] = p['context'];
        }
      case 'textDocument/semanticTokens/full':
        break;
      case 'completionItem/resolve':
        if (doc.readOnly) throw StateError('Read-only file.');
        return _lsp!.request(method, p['item']);
      case 'textDocument/formatting':
        if (doc.readOnly) throw StateError('Read-only file.');
        params['options'] = p['options'];
      case 'textDocument/codeAction':
        if (doc.readOnly) return [];
        params['range'] = p['range'];
        params['context'] = {
          'diagnostics': _diagnostics[uri] ?? [],
          if (p['only'] != null) 'only': [p['only']],
        };
      default:
        throw UnsupportedError('Unsupported editor operation.');
    }
    final version = doc.version;
    final result = await _lsp!.request(method, params);
    if (_documents[uri] != doc || doc.version != version) return null;
    if (method != 'textDocument/codeAction') return result;
    final actions = _actions.putIfAbsent(uri, () => {});
    final available = <Map<String, Object?>>[];
    for (final action in (result as List? ?? [])) {
      if (action['disabled'] != null) continue;
      final id = ++_nextAction;
      actions[id] = action;
      available.add({
        'id': id,
        'title': action['title'],
        'kind': action['kind'],
        'isPreferred': action['isPreferred'],
      });
    }
    return available;
  }

  Future<void> dispose() async {
    await _starting;
    await _lsp?.dispose();
    _lsp = null;
  }
}
