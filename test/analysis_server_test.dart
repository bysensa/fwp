import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('The real language server discovers all supported declarations, including Unicode names', () async {
    final temp = await Directory.systemTemp.createTemp('fwp-lsp-');
    addTearDown(() => temp.delete(recursive: true));
    final config = File('.dart_tool/package_config.json').absolute;
    final packages = jsonDecode(await config.readAsString());
    final dart = File.fromUri(
      Uri.parse('${packages['flutterRoot']}/bin/cache/dart-sdk/bin/dart'),
    ).path;
    final lib = await Directory.fromUri(temp.uri.resolve('lib/')).create();
    await File.fromUri(temp.uri.resolve('pubspec.yaml'))
        .writeAsString('name: fwp\nenvironment:\n  sdk: ^3.13.0\n');
    final local = File.fromUri(
      temp.uri.resolve('.dart_tool/package_config.json'),
    );
    await local.parent.create();
    await config.copy(local.path);
    final nested = Directory.fromUri(temp.uri.resolve('example/'));
    final child = File.fromUri(nested.uri.resolve('lib/demo.dart'));
    await child.parent.create(recursive: true);
    await File.fromUri(nested.uri.resolve('pubspec.yaml'))
        .writeAsString('name: nested_example\n');
    final nestedConfig = File.fromUri(
      nested.uri.resolve('.dart_tool/package_config.json'),
    );
    await nestedConfig.parent.create();
    packages['packages'].singleWhere((p) => p['name'] == 'fwp')['name'] =
        'nested_example';
    await nestedConfig.writeAsString(jsonEncode(packages));
    await child.writeAsString("""
import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

@Preview()
Widget nestedPreview() => const Text('Other project');
""");
    await File.fromUri(lib.uri.resolve('cards.dart')).writeAsString('''
import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

@Preview(name: 'Пример')
@Preview(name: 'Again')
Widget sample() => const Text('A');

final class Both extends MultiPreview {
  const Both();
  @override
  List<Preview> get previews => const [Preview(), Preview()];
}

class Card extends StatelessWidget {
  @Preview()
  const Card({super.key});
  @Preview()
  factory Card.factory() => const Card();
  @Both()
  static WidgetBuilder builder() => (_) => const Card();
  @override
  Widget build(BuildContext context) => const Text('B');
}
''');

    // flutter_tester cannot run language-server. Exercise the same Dart VM
    // entry path as the CLI in a package isolated from the test suite.
    final probe = File.fromUri(temp.uri.resolve('probe.dart'));
    await probe.writeAsString('''
import 'dart:io';
import 'dart:convert';
import 'package:fwp/src/cli/analysis_server.dart';

Future<void> main() async {
  final server = await AnalysisServer.start(Directory.current);
  try {
    await Future.wait([server.waitForAnalysis(), server.waitForAnalysis()]);
    // No new file event is required to read an already analyzed workspace.
    await server.waitForAnalysis().timeout(const Duration(seconds: 10));
    print(jsonEncode(await server.getPreviews()));
  } finally {
    await server.dispose();
  }
}
''');
    final result = await Process.run(dart, [
      '--packages=${config.path}',
      probe.path,
    ], workingDirectory: temp.path);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final previews = (jsonDecode(result.stdout)['previews'] as List);
    expect(
      previews.map((e) => e['functionName']),
      unorderedEquals([
        'sample',
        'sample',
        'Card',
        'Card.factory',
        'Card.builder',
      ]),
    );
    final multi = previews.singleWhere(
      (e) => e['functionName'] == 'Card.builder',
    );
    expect(multi['isBuilder'], isTrue);
    expect(multi['isMultiPreview'], isTrue);
    expect(
      previews.any((e) => e['previewAnnotation'].contains('Пример')),
      isTrue,
    );
  }, timeout: const Timeout(Duration(minutes: 2)));
}
