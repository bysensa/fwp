import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/src/cli/editor_session.dart';

void main() {
  late Directory root;
  late EditorSession editor;
  late File first, second, dependency;
  File file(String name) => File.fromUri(root.uri.resolve(name));
  Future<File> create(String name, String text) async {
    final target = file(name);
    await target.parent.create(recursive: true);
    return target.writeAsString(text);
  }

  setUp(() async {
    final temp = await Directory.systemTemp.createTemp('fwp-docs-');
    root = Directory(await temp.resolveSymbolicLinks());
    addTearDown(() => temp.delete(recursive: true));
    first = await create('lib/one.dart', "const s = '😀';\n");
    second = await create('lib/src/two.dart', 'int two = 2;\n');
    dependency = await create(
      'lib/modules/pkg/lib/data.dart',
      'int data = 3;\n',
    );
    await create(
      '.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/'},
          {
            'name': 'pkg',
            'rootUri': '../lib/modules/pkg/',
            'packageUri': 'lib/',
          },
        ],
      }),
    );
    editor = EditorSession(root);
    addTearDown(editor.dispose);
  });

  test(
    'Draft versions, closing and saving one tab do not change another file',
    () async {
      final one = await editor.open(first.uri);
      await editor.open(second.uri);
      await editor.change(first.uri, 2, 'broken {');
      expect(await editor.open(first.uri), same(one));
      expect((editor.restore()['documents'] as List), hasLength(2));
      await expectLater(editor.change(first.uri, 2, 'stale'), throwsStateError);
      await editor.change(second.uri, 2, 'int two = 22;\n');
      await editor.save(second.uri);
      expect(await second.readAsString(), 'int two = 22;\n');
      expect(await first.readAsString(), one.saved);
      expect(one.content, 'broken {');
      expect(one.dirty, isTrue);
      await editor.close(first.uri);
      expect((await editor.open(first.uri)).content, one.saved);
    },
  );

  test(
    'Clean files refresh. Dirty files require a conflict decision',
    () async {
      final doc = await editor.open(first.uri);
      await first.writeAsString('external');
      await editor.onFileChanged(first.uri);
      expect(doc.content, 'external');
      await editor.change(first.uri, doc.version + 1, 'draft');
      await first.writeAsString('remote');
      await editor.onFileChanged(first.uri);
      expect(doc.conflict, isTrue);
      expect(doc.content, 'draft');
      await expectLater(editor.save(first.uri), throwsStateError);
      expect(await first.readAsString(), 'remote');
      await editor.handle('reload', {'uri': first.uri.toString()});
      expect(doc.content, 'remote');
      expect(doc.dirty, isFalse);
      await editor.change(first.uri, doc.version + 1, 'chosen');
      await first.writeAsString('newer');
      await expectLater(editor.save(first.uri), throwsStateError);
      await editor.handle('overwrite', {'uri': first.uri.toString()});
      expect(await first.readAsString(), 'chosen');
    },
  );

  test(
    'The CLI refuses writes to path packages and arbitrary file access',
    () async {
      final doc = await editor.open(dependency.uri);
      expect(doc.readOnly, isTrue);
      await expectLater(
        editor.change(dependency.uri, 2, 'no'),
        throwsStateError,
      );
      await expectLater(editor.save(dependency.uri), throwsStateError);
      await expectLater(
        editor.files.save(doc, 'no'),
        throwsA(isA<FileSystemException>()),
      );
      for (final name in [
        'lib2/private.dart',
        '.dart_tool/fwp/main.dart',
        'lib/a.txt',
        'secret.dart',
      ]) {
        final external = await create(name, 'no');
        await expectLater(editor.open(external.uri), throwsA(anything));
      }
      await create('lib/nested/pubspec.yaml', 'name: nested');
      final nested = await create('lib/nested/lib/test.dart', 'no');
      expect(await editor.files.canEdit(nested.uri), isFalse);
      expect(await dependency.readAsString(), 'int data = 3;\n');
    },
  );

  test('A symbolic link replaced after opening cannot redirect Save', () async {
    final alias = Link(file('lib/alias.dart').path);
    await alias.create(dependency.path);
    expect((await editor.open(alias.uri)).readOnly, isTrue);
    await editor.open(first.uri);
    await editor.change(first.uri, 2, 'local');
    await first.delete();
    await Link(first.path).create(dependency.path);
    await expectLater(
      editor.save(first.uri),
      throwsA(isA<FileSystemException>()),
    );
    expect(await dependency.readAsString(), 'int data = 3;\n');
  }, skip: Platform.isWindows);

  test(
    'An unsafe workspace edit is rejected as a unit before any tab changes',
    () async {
      final doc = await editor.open(first.uri);
      final insert = {
        'newText': '// edit\n',
        'range': {
          'start': {'line': 0, 'character': 0},
          'end': {'line': 0, 'character': 0},
        },
      };
      await expectLater(
        editor.applyWorkspaceEdit({
          'changes': {
            first.uri.toString(): [insert],
            dependency.uri.toString(): [insert],
          },
        }),
        throwsStateError,
      );
      await expectLater(
        editor.applyWorkspaceEdit({
          'documentChanges': [
            {
              'textDocument': {'uri': first.uri.toString(), 'version': 1},
              'edits': [insert],
            },
            {
              'textDocument': {'uri': second.uri.toString(), 'version': 23},
              'edits': [insert],
            },
          ],
        }),
        throwsStateError,
      );
      await expectLater(
        editor.applyWorkspaceEdit({
          'documentChanges': [
            {'kind': 'delete', 'uri': dependency.uri.toString()},
          ],
        }),
        throwsUnsupportedError,
      );
      expect(doc.version, 1);
      expect(doc.content, doc.saved);
      expect((editor.restore()['documents'] as List), hasLength(1));
    },
  );

  test(
    'UTF-16 workspace edits include unopened files and wait for Save All',
    () async {
      final doc = await editor.open(first.uri);
      Map replace(int start, int end, String text) => {
        'newText': text,
        'range': {
          'start': {'line': 0, 'character': start},
          'end': {'line': 0, 'character': end},
        },
      };
      await editor.applyWorkspaceEdit({
        'changes': {
          first.uri.toString(): [
            replace(15, 15, ' // done'),
            replace(6, 7, 'message'),
          ],
          second.uri.toString(): [replace(10, 11, '3')],
        },
      });
      expect(doc.content, "const message = '😀'; // done\n");
      expect(await second.readAsString(), 'int two = 2;\n');
      await editor.saveAll();
      expect(await first.readAsString(), doc.content);
      expect(await second.readAsString(), 'int two = 3;\n');
    },
  );
}
