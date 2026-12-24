import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/src/cli/code_generator.dart';

Map<String, dynamic> preview(
  String symbol,
  int line, {
  bool multi = false,
  bool builder = false,
}) => {
  'packageName': 'demo',
  'functionName': symbol,
  'scriptUri': 'file:///project/lib/src/part.dart',
  'libraryUri': 'package:demo/components.dart',
  'isBuilder': builder,
  'isMultiPreview': multi,
  'previewAnnotation': multi ? '_i2.Variants()' : "_i3.Preview(name: 'Same')",
  'position': {'line': line, 'character': 1},
};

Map<String, dynamic> payload(List<Map<String, dynamic>> declarations) => {
  'namespaces': {
    'package:demo/components.dart': '_i2',
    'package:nested_example/cards.dart': '_i1',
    'package:flutter/src/widget_previews/widget_previews.dart': '_i3',
  },
  'previews': declarations,
};

void main() {
  final generator = CodeGenerator();

  test('Uses library imports, source positions and deferred WidgetBuilder variants', () {
    final declarations = [
      preview('Badge.demo', 15),
      preview('button', 9, multi: true, builder: true),
      preview('button', 5),
    ];
    final source = generator.generate(payload(declarations));
    expect(source, generator.generate(payload(declarations.reversed.toList())));
    expect(source, contains("import \"package:demo/components.dart\" as _i2;"));
    expect(source, contains('package:flutter/widget_previews.dart'));
    expect(source, contains('/project/lib/src/part.dart", line: 16'));
    expect(source, contains('create: () => _i2.Badge.demo()'));
    expect(source, contains('create: () => ui.Builder(builder: _i2.button())'));
    expect(source, contains('_i2.Variants().transform()'));
    expect(source, contains('#button:0:'));
    expect(source, contains('#button:1:'));
    expect(source, isNot(contains('dart:io')));
    expect(source, isNot(contains('flutter_tools')));
    expect(source, isNot(contains('nested_example')));
  });

  test('Skips non-package declarations and rejects analysis failures', () {
    final skipped = preview('ignored', 5)..['packageName'] = null;
    expect(generator.generate(payload([skipped])), isNot(contains('ignored')));
    for (final flag in ['hasError', 'dependencyHasErrors']) {
      expect(
        () =>
            generator.generate(payload([preview('broken', 1)..[flag] = true])),
        throwsFormatException,
      );
    }
  });

  test(
    'Unchanged output retains the original file and leaves no temporary files',
    () async {
      final dir = await Directory.systemTemp.createTemp('fwp-catalog');
      addTearDown(() => dir.delete(recursive: true));
      final target = File.fromUri(dir.uri.resolve('main.dart'));
      expect(await generator.write(target, 'one'), isTrue);
      final time = target.lastModifiedSync();
      expect(await generator.write(target, 'one'), isFalse);
      expect(target.lastModifiedSync(), time);
      expect(await generator.write(target, 'two'), isTrue);
      expect(await target.readAsString(), 'two');
      expect(dir.listSync().length, 1);
    },
  );
}
