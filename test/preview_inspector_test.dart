import 'package:flutter/services.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/fwp.dart';
import 'package:fwp/src/preview_controller.dart';
import 'package:fwp/src/ui/preview_inspector.dart';
import 'package:fwp/src/ui/workspace.dart';
import 'package:material_ui/material_ui.dart';

Future<PreviewController> _open(WidgetTester tester) async {
  tester.binding.debugExcludeRootWidgetInspector = true;
  await tester.binding.setSurfaceSize(const Size(1240, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final c = PreviewController([
    PreviewEntry(
      id: 'a',
      source: '/lib/labels.dart',
      line: 42,
      symbol: 'label',
      config: const Preview(name: 'First', size: Size(230, 120)),
      create: () =>
          const Padding(padding: EdgeInsets.all(10), child: Text('Pick me')),
    ),
    PreviewEntry(
      id: 'b',
      source: '/lib/other.dart',
      line: 2,
      symbol: 'other',
      config: const Preview(name: 'Second'),
      create: () => const SizedBox(width: 100, height: 50, child: Text('Next')),
    ),
  ]);
  await tester.pumpWidget(
    DisableWidgetInspectorScope(child: Workspace(controller: c)),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Inspector'));
  await tester.pump();
  await tester.pump();
  return c;
}

void main() {
  testWidgets(
    'SDK tree and two-way selection track only the active mounted preview',
    (tester) async {
      final c = await _open(tester);
      final service = WidgetInspectorService.instance;
      final selection = service.selection;
      String tree() => service.getRootWidgetSummaryTree('fwp-test');
      expect(tree(), contains('Padding'));
      expect(tree(), isNot(contains('MaterialApp')));
      expect(tree(), isNot(contains('Scaffold')));
      expect(tree(), isNot(contains('PreviewCanvas')));
      expect(tree(), isNot(contains('PreviewInspector')));

      // Selecting a node in DevTools updates the SDK's shared selection.
      selection.currentElement = tester.element(find.text('Pick me'));
      await tester.pump();
      expect(find.byType(WidgetInspector), findsOneWidget);
      expect(selection.current!.semanticBounds.size, isNot(Size.zero));
      tester.binding.debugShowWidgetInspectorOverride = true;
      await tester.pump();
      await tester.tapAt(tester.getCenter(find.text('Pick me')));
      await tester.pump();
      expect(selection.currentElement!.widget, isA<RichText>());
      expect(tester.binding.debugShowWidgetInspectorOverride, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(tester.binding.debugShowWidgetInspectorOverride, isFalse);
      expect(selection.currentElement, isNull);

      c.setMode(PreviewMode.all);
      await tester.pump();
      await tester.pump();
      expect(find.text('Next'), findsOneWidget);
      expect(find.byType(EnableWidgetInspectorScope), findsOneWidget);
      expect(tree(), contains('Padding'));
      expect(tree(), isNot(contains('SizedBox')));
      selection.currentElement = tester.element(find.text('Pick me'));
      await tester.pump();
      c.select('b');
      await tester.pump();
      await tester.pump();
      expect(selection.currentElement, isNull);
      expect(tree(), contains('SizedBox'));
      expect(tree(), isNot(contains('Padding')));

      tester.binding.debugShowWidgetInspectorOverride = true;
      await tester.pump();
      expect(find.byType(WidgetInspector), findsOneWidget);
      await tester.tapAt(tester.getCenter(find.text('Next')));
      await tester.pump();
      expect(selection.currentElement!.widget, isA<RichText>());
      await tester.tap(find.byTooltip('Close inspector'));
      await tester.pumpAndSettle();
      expect(tester.binding.debugShowWidgetInspectorOverride, isFalse);
      expect(selection.currentElement, isNull);
      expect(find.byType(PreviewInspector), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Unavailable DevTools allows retry and leaves Preview usable', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Connecting to Flutter DevTools…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Flutter DevTools unavailable'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Connecting to Flutter DevTools…'), findsOneWidget);
    await tester.tap(find.text('Preview'));
    await tester.pumpAndSettle();
    expect(find.text('VIEWPORT'), findsOneWidget);
    expect(find.text('Pick me'), findsOneWidget);
  });

  testWidgets(
    'Preview settings only affect the active variant, and can be restored',
    (tester) async {
      final c = await _open(tester);
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '320');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.text('Pick me'));
      expect(MediaQuery.sizeOf(ctx), const Size(320, 120));
      expect(Theme.of(ctx).brightness, Brightness.dark);
      c.setMode(PreviewMode.all);
      c.select('b');
      await tester.pumpAndSettle();
      expect(find.text('lib/other.dart:2'), findsWidgets);
      expect(
        Theme.of(tester.element(find.text('Next'))).brightness,
        Brightness.light,
      );
      c.select('a');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reset to annotation'));
      await tester.pumpAndSettle();
      final reset = tester.element(find.text('Pick me'));
      expect(MediaQuery.sizeOf(reset), const Size(230, 120));
      expect(Theme.of(reset).brightness, Brightness.light);
    },
  );
}
