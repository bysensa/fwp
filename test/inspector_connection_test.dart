import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/fwp.dart';
import 'package:fwp/src/cli/flutter_runner.dart';

void main() {
  testWidgets(
    'The runtime exposes the preview and excludes its own workspace',
    (tester) async {
      runPreviewer(
        () => [
          PreviewEntry(
            id: 'target',
            source: '/project/lib/preview.dart',
            line: 12,
            symbol: 'target',
            config: const Preview(),
            create: () => const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Only this preview'),
            ),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(tester.binding.debugExcludeRootWidgetInspector, isTrue);
      expect(find.byType(DisableWidgetInspectorScope), findsOneWidget);
      expect(find.byType(EnableWidgetInspectorScope), findsOneWidget);
      final tree = WidgetInspectorService.instance.getRootWidgetSummaryTree(
        'runtime',
      );
      expect(tree, contains('Padding'));
      expect(tree, isNot(contains('Workspace')));
      expect(tree, isNot(contains('Navigator')));
      expect(tree, isNot(contains('PreviewSurface')));
    },
  );

  test(
    'Embeds only Inspector using the daemon addresses and DDS auth path',
    () {
      final service = Uri.parse('ws://127.0.0.1:51390/abc=/ws?x=1&y=2');
      final server = Uri.parse(
        'http://127.0.0.1:51390/abc=/devtools/?uri=old&theme=dark',
      );
      final inspector = buildInspectorUri(server, service);
      expect(inspector.origin, server.origin);
      expect(inspector.path, '/abc=/devtools/inspector');
      expect(Uri.parse(inspector.toString()).queryParameters, {
        'theme': 'dark',
        'embedMode': 'one',
        'uri': service.toString(),
      });
    },
  );

  test('Uses the given VM service even when DevTools runs on another port', () {
    final uri = buildInspectorUri(
      Uri.parse('http://localhost:9100'),
      Uri.parse('ws://127.0.0.1:51828/auth=/ws'),
    );
    expect(uri.path, '/inspector');
    expect(uri.port, 9100);
    expect(uri.queryParameters['uri'], 'ws://127.0.0.1:51828/auth=/ws');
  });
}
