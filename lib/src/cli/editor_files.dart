import 'dart:convert';
import 'dart:io';
import 'dart:math';

final class EditorDocument {
  EditorDocument(this.uri, this.content, this.readOnly, this._bom)
    : saved = content;

  final Uri uri;
  final bool readOnly;
  final bool _bom;
  String saved;
  String content;
  int version = 1;
  bool conflict = false;
  bool get dirty => content != saved;

  Map<String, Object> toJson() => {
    'uri': uri.toString(),
    'content': content,
    'saved': saved,
    'readOnly': readOnly,
    'version': version,
    'conflict': conflict,
  };
}

/// Permissions are based on the resolved file, never a flag sent by the UI.
final class EditorFiles {
  EditorFiles(Directory root)
    : _root = Directory(root.resolveSymbolicLinksSync()).uri {
    final config = File.fromUri(
      _root.resolve('.dart_tool/package_config.json'),
    );
    final data = jsonDecode(config.readAsStringSync());
    for (final package in data['packages']) {
      final uri = config.uri.resolve(package['rootUri']);
      if (uri.scheme != 'file') continue;
      final dir = Directory.fromUri(uri);
      if (!dir.existsSync()) continue;
      final resolved = Directory(dir.resolveSymbolicLinksSync()).uri;
      if (resolved == _root) continue;
      final sources = Directory.fromUri(
        resolved.resolve(package['packageUri'] ?? 'lib/'),
      );
      if (sources.existsSync()) {
        _libraries.add(Directory(sources.resolveSymbolicLinksSync()).uri);
      }
      if (_inside(resolved, _lib)) _dependencies.add(resolved);
    }
    final sdk = File(Platform.resolvedExecutable).parent.parent;
    _libraries.add(
      Directory(sdk.resolveSymbolicLinksSync()).uri.resolve('lib/'),
    );
    if (data['flutterRoot'] case String flutter) {
      final dir = Directory.fromUri(Uri.parse(flutter));
      if (dir.existsSync()) {
        _libraries.add(
          Directory(dir.resolveSymbolicLinksSync()).uri
              .resolve('bin/cache/dart-sdk/lib/'),
        );
      }
    }
  }

  final Uri _root;
  Uri get _lib => _root.resolve('lib/');
  final _libraries = <Uri>{};
  final _dependencies = <Uri>{};

  bool _inside(Uri file, Uri directory) => file.path.startsWith(directory.path);

  bool _owned(Uri uri) {
    if (!_inside(uri, _lib) ||
        _dependencies.any((d) => _inside(uri, d)) ||
        _libraries.any((d) => _inside(uri, d))) {
      return false;
    }
    for (
      var dir = File.fromUri(uri).parent;
      dir.uri != _root;
      dir = dir.parent
    ) {
      if (dir.parent.path == dir.path ||
          File.fromUri(dir.uri.resolve('pubspec.yaml')).existsSync()) {
        return false;
      }
    }
    return true;
  }

  Future<Uri> _resolve(Uri uri) async {
    if (uri.scheme != 'file' ||
        uri.authority.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !uri.path.endsWith('.dart')) {
      throw const FormatException('Expected a local Dart source file.');
    }
    final file = File.fromUri(uri);
    final resolved = File(await file.resolveSymbolicLinks()).uri;
    if (!resolved.path.endsWith('.dart') ||
        (!_owned(resolved) &&
            !_libraries.any((dir) => _inside(resolved, dir))) ||
        !await File.fromUri(resolved).exists()) {
      throw const FileSystemException('Outside the package and its libraries.');
    }
    return resolved;
  }

  Future<bool> canEdit(Uri uri) async {
    try {
      final resolved = await _resolve(uri);
      return resolved == uri && _owned(resolved);
    } on FileSystemException {
      return false;
    } on FormatException {
      return false;
    }
  }

  Future<EditorDocument> open(Uri uri) async {
    final path = await _resolve(uri);
    final bytes = await File.fromUri(path).readAsBytes();
    final bom =
        bytes.length >= 3 &&
        bytes[0] == 0xef &&
        bytes[1] == 0xbb &&
        bytes[2] == 0xbf;
    return EditorDocument(path, utf8.decode(bytes), !_owned(path), bom);
  }

  Future<void> save(EditorDocument document, String content) async {
    final uri = document.uri;
    if (document.readOnly || !await canEdit(uri)) {
      throw const FileSystemException('Read-only file.');
    }
    final file = File.fromUri(uri);
    // A rename keeps the watcher from seeing a truncated Dart source.
    final tmp = File(
      '${file.path}.fwp-$pid-${Random.secure().nextInt(1 << 32)}.tmp',
    );
    await tmp.create(exclusive: true);
    try {
      await tmp.writeAsString(
        document._bom ? '\ufeff$content' : content,
        flush: true,
      );
      final current = await open(uri);
      if (current.readOnly ||
          current.uri != uri ||
          current.content != document.saved ||
          current._bom != document._bom) {
        document.conflict = true;
        throw StateError(
          'File changed on disk. Reload it or explicitly overwrite the changes.',
        );
      }
      await tmp.rename(file.path);
      document.saved = content;
      document.conflict = false;
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }
}
