import 'package:flutter/services.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/fwp.dart';
import 'package:fwp/src/preview_controller.dart';
import 'package:fwp/src/preview_surface.dart';
import 'package:fwp/src/ui/preview_canvas.dart';
import 'package:fwp/src/ui/workspace.dart';
import 'package:material_ui/material_ui.dart';

PreviewEntry _entry(int i, [Widget Function()? create]) => PreviewEntry(
  id: '$i',
  source: '/project/lib/example.dart',
  line: i + 1,
  symbol: 'build$i',
  config: Preview(group: 'Controls', name: 'Variant $i'),
  create: create ?? () => Text('Body $i'),
);

void main() {
  testWidgets(
    'The tree expands, filters, navigates and survives catalog replacement',
    (tester) async {
      final c = PreviewController([_entry(0), _entry(1)]);
      await tester.pumpWidget(Workspace(controller: c));
      await tester.pumpAndSettle();
      await tester.tap(find.text('example.dart'));
      await tester.pumpAndSettle();
      expect(find.text('Variant 1'), findsNothing);
      await tester.tap(find.text('example.dart'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Variant 1'));
      await tester.pumpAndSettle();
      expect(find.text('Body 1'), findsOneWidget);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(find.byType(TextField), 'variant 1');
      await tester.pumpAndSettle();
      expect(find.text('Variant 0'), findsNothing);
      c.updateEntries([_entry(0), _entry(1, () => const Text('Reloaded'))]);
      await tester.pumpAndSettle();
      expect(find.text('Reloaded'), findsOneWidget);
      expect(c.selected!.id, '1');
      await tester.enterText(find.byType(TextField), 'nothing');
      await tester.pumpAndSettle();
      expect(find.text('No matching previews'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Body 0'), findsOneWidget);
    },
  );

  testWidgets(
    'All is lazy with 1000 factories and can jump to an unmounted item',
    (tester) async {
      final built = <int>{};
      final c = PreviewController(
        List.generate(
          1000,
          (i) => _entry(i, () {
            built.add(i);
            return Text('Preview $i');
          }),
        ),
      );
      await tester.pumpWidget(Workspace(controller: c));
      await tester.pumpAndSettle();
      expect(built, {0});
      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(built.length, inInclusiveRange(2, 5));
      c.select('986');
      await tester.pumpAndSettle();
      expect(find.text('Preview 986'), findsOneWidget);
      expect(built.length, lessThan(12));
      expect(find.byType(PreviewSurface).evaluate().length, lessThan(6));
      expect(find.byType(EnableWidgetInspectorScope), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(EnableWidgetInspectorScope),
          matching: find.text('Preview 986'),
        ),
        findsOneWidget,
      );
      c.search('Variant 98');
      await tester.pumpAndSettle();
      expect(c.selected!.id, '986');
      expect(find.text('Preview 986'), findsOneWidget);
      c.search('');
      await tester.pumpAndSettle();
      expect(c.selected!.id, '986');
      expect(find.text('Preview 986'), findsOneWidget);
      await tester.drag(
        find.descendant(
          of: find.byType(PreviewCanvas),
          matching: find.byType(ListView),
        ),
        const Offset(0, -740),
      );
      await tester.pumpAndSettle();
      expect(c.selected!.id, isNot('986'));
      final active = c.selected!;
      expect(
        find.descendant(
          of: find.byType(EnableWidgetInspectorScope),
          matching: find.text('Preview ${active.id}'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Selected'));
      await tester.pumpAndSettle();
      expect(find.text('Preview ${active.id}'), findsOneWidget);
      expect(find.byType(PreviewSurface), findsOneWidget);
    },
  );

  testWidgets(
    'Changing brightness and zoom retains state, reset only resets the widget',
    (tester) async {
      final c = PreviewController([_entry(1, () => const _Counter())]);
      await tester.pumpWidget(Workspace(controller: c));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Value 0'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Toggle preview brightness'));
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      expect(find.text('Value 1'), findsOneWidget);
      expect(find.text('125%'), findsOneWidget);
      await tester.tap(find.byTooltip('Reset widget'));
      await tester.pumpAndSettle();
      expect(find.text('Value 0'), findsOneWidget);
      expect(c.brightnessFor(c.selected!), Brightness.dark);
      expect(find.text('125%'), findsOneWidget);
      await tester.tap(find.byTooltip('Fit to view'));
      await tester.pumpAndSettle();
      expect(find.text('Fit'), findsOneWidget);
      await tester.tap(find.text('Fit'));
      await tester.pumpAndSettle();
      expect(find.text('100%'), findsOneWidget);
      expect(tester.getSize(find.byType(PreviewSurface)), const Size(360, 200));
    },
  );

  testWidgets(
    'Arrow keys navigate variants without mounting collapsed branches',
    (tester) async {
      final c = PreviewController([_entry(0), _entry(1)]);
      await tester.pumpWidget(Workspace(controller: c));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(find.text('Body 1'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.text('Body 0'), findsOneWidget);
      await tester.tap(find.text('example.dart'));
      await tester.pumpAndSettle();
      c.updateEntries([_entry(0), _entry(1)]);
      await tester.pumpAndSettle();
      expect(find.text('Variant 1'), findsNothing);
    },
  );

  testWidgets(
    'Narrow view uses a drawer, and inspector and empty catalog fit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 540));
      tester.binding.debugExcludeRootWidgetInspector = true;
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final c = PreviewController([]);
      await tester.pumpWidget(Workspace(controller: c));
      expect(find.text('No previews yet'), findsOneWidget);
      c.updateEntries([_entry(0), _entry(1)]);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open previews'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Variant 1'));
      await tester.pumpAndSettle();
      expect(find.text('Body 1'), findsOneWidget);
      await tester.tap(find.text('Inspector'));
      await tester.pump();
      await tester.pump();
      final selection = WidgetInspectorService.instance.selection;
      selection.currentElement = tester.element(find.text('Body 1'));
      await tester.pump();
      tester.binding.debugShowWidgetInspectorOverride = true;
      await tester.pump();
      expect(find.byTooltip('Close inspector'), findsNothing);
      await tester.tapAt(tester.getCenter(find.text('Body 1')));
      await tester.pump();
      expect(find.byTooltip('Close inspector'), findsOneWidget);
      expect(
        WidgetInspectorService.instance.selection.currentElement!.widget,
        isA<RichText>(),
      );
      await tester.tap(find.text('Preview'));
      await tester.pumpAndSettle();
      expect(tester.binding.debugShowWidgetInspectorOverride, isFalse);
      expect(find.text('VIEWPORT'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(1240, 800));
      await tester.pumpAndSettle();
      expect(find.text('VIEWPORT'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(360, 540));
      await tester.pumpAndSettle();
      expect(find.text('VIEWPORT'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int value = 0;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => value++),
    child: Text('Value $value'),
  );
}
