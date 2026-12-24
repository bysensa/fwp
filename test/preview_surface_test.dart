import 'package:flutter/widget_previews.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/fwp.dart';
import 'package:fwp/src/preview_surface.dart';
import 'package:material_ui/material_ui.dart';

final class _Theme extends PreviewThemeData {
  @override
  Widget apply(BuildContext context, Widget child) =>
      Theme(data: ThemeData.dark(), child: child);
}

void main() {
  testWidgets('Switching inspector scopes and picking preserves live state', (
    tester,
  ) async {
    tester.binding.debugExcludeRootWidgetInspector = true;
    final entry = PreviewEntry(
      id: 'editor',
      source: 'a.dart',
      line: 1,
      symbol: 'editor',
      config: const Preview(),
      create: () => const TextField(),
    );
    Future<void> mount(bool active) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: PreviewSurface(entry: entry, inspectable: active),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await mount(true);
    await tester.enterText(find.byType(TextField), 'Editing');
    final state = tester.state(find.byType(TextField));
    await mount(false);
    expect(find.byType(EnableWidgetInspectorScope), findsNothing);
    tester.binding.debugShowWidgetInspectorOverride = true;
    await tester.pump();
    expect(find.byType(WidgetInspector), findsNothing);
    await mount(true);
    expect(find.byType(WidgetInspector), findsOneWidget);
    tester.binding.debugShowWidgetInspectorOverride = false;
    await tester.pump();
    expect(tester.state(find.byType(TextField)), same(state));
    expect(find.text('Editing'), findsOneWidget);
  });

  testWidgets(
    'Applies viewport, localization, scale, wrapper and custom theme to the preview',
    (tester) async {
      final entry = PreviewEntry(
        id: 'a',
        source: 'a.dart',
        line: 1,
        symbol: 'probe',
        config: Preview(
          size: const Size(220, 130),
          textScaleFactor: 1.5,
          theme: _Theme.new,
          localizations: () => const PreviewLocalizationsData(
            locale: Locale('en', 'GB'),
            supportedLocales: [Locale('en', 'GB')],
          ),
          wrapper: (child) =>
              Padding(padding: const EdgeInsets.all(13), child: child),
        ),
        create: () => const Text('Probe'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: PreviewSurface(entry: entry)),
        ),
      );
      await tester.pumpAndSettle();
      final ctx = tester.element(find.text('Probe'));
      expect(MediaQuery.sizeOf(ctx), const Size(220, 130));
      expect(MediaQuery.textScalerOf(ctx).scale(12), 18);
      expect(Theme.of(ctx).brightness, Brightness.dark);
      expect(Localizations.localeOf(ctx), const Locale('en', 'GB'));
      expect(
        find.ancestor(
          of: find.text('Probe'),
          matching: find.byWidgetPredicate(
            (w) => w is Padding && w.padding == const EdgeInsets.all(13),
          ),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'A failing preview factory does not prevent its neighbor from rendering',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: [
              for (final id in ['bad', 'good'])
                PreviewSurface(
                  entry: PreviewEntry(
                    id: id,
                    source: '$id.dart',
                    line: 2,
                    symbol: id,
                    config: const Preview(),
                    create: () => id == 'bad'
                        ? throw StateError('broken')
                        : const Text('Ready'),
                  ),
                ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('broken'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
