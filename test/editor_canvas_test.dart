import 'package:flutter/widget_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/fwp.dart';
import 'package:fwp/src/preview_controller.dart';
import 'package:fwp/src/ui/editor_canvas.dart';
import 'package:fwp/src/ui/preview_canvas.dart';
import 'package:fwp/src/ui/preview_tree.dart';
import 'package:fwp/src/ui/workspace.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Code follows explicit tree selections and preserves the preview, mode and inspector',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1240, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final entries = [
        for (final i in [1, 2])
          PreviewEntry(
            id: '$i',
            source: '/lib/$i.dart',
            line: i * 10,
            symbol: 'example$i',
            config: Preview(name: 'Example $i'),
            create: () => Text('Rendered $i'),
          ),
      ];
      final c = PreviewController(entries);
      await tester.pumpWidget(Workspace(controller: c));
      await tester.pumpAndSettle();
      expect(find.byType(EditorCanvas), findsNothing);
      final canvas = tester.state(find.byType(PreviewCanvas));
      await tester.tap(find.text('All'));
      await tester.tap(find.text('Inspector'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit Dart code'));
      await tester.pumpAndSettle();
      EditorCanvas editor() => tester.widget(find.byType(EditorCanvas));
      expect(editor().entry!.line, 10);
      expect(find.byTooltip('Close inspector'), findsNothing);
      await tester.tap(
        find.descendant(
          of: find.byType(PreviewTree),
          matching: find.text('Example 2'),
        ),
      );
      await tester.pump();
      expect(editor().entry!.source, '/lib/2.dart');
      final request = editor().request;
      c.updateEntries(entries);
      await tester.pump();
      expect(editor().request, request);
      await tester.tap(
        find.descendant(
          of: find.byType(PreviewTree),
          matching: find.text('Example 2'),
        ),
      );
      await tester.pump();
      expect(editor().request, greaterThan(request));
      await tester.tap(find.byTooltip('Show preview'));
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(PreviewCanvas)), same(canvas));
      expect(c.mode, PreviewMode.all);
      expect(c.selected!.id, '2');
      expect(find.byTooltip('Close inspector'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
