import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fwp/fwp.dart';
import 'package:fwp/src/preview_controller.dart';

PreviewEntry entry(
  String id, {
  String group = 'Forms',
  String? name,
  int line = 2,
}) => PreviewEntry(
  id: id,
  symbol: 'build$id',
  source: '/project/lib/views/$id.dart',
  line: line,
  config: Preview(group: group, name: name),
  create: () => throw StateError('Unexpected eager build'),
);

void main() {
  test(
    'Keeps the selected declaration and overrides on regrouping and line moves',
    () {
      final c = PreviewController([
        entry('a', name: 'Same'),
        entry('b', name: 'Same'),
      ]);
      c.select('b');
      c.setSize(const Size(230, 120));
      c.setTextScale(1.5);
      c.setBrightness(Brightness.dark);
      c.setMode(PreviewMode.all);
      c.search('views');
      c.updateEntries([entry('b', group: 'Moved', line: 42), entry('a')]);
      final selected = c.selected!;
      expect(selected.id, 'b');
      expect(selected.location, 'lib/views/b.dart:42');
      expect(c.mode, PreviewMode.all);
      expect(c.query, 'views');
      expect(c.sizeFor(selected), const Size(230, 120));
      expect(c.scaleFor(selected), 1.5);
      expect(c.brightnessFor(selected), Brightness.dark);
      c.select('a');
      expect(c.sizeFor(c.selected!), isNull);
      c.select('b');
      c.resetOverrides();
      expect(c.sizeFor(selected), isNull);
      expect(c.scaleFor(selected), isNull);
      expect(c.brightnessFor(selected), isNull);
    },
  );

  test(
    'Deletion chooses the next available item and clears obsolete overrides',
    () {
      final c = PreviewController([entry('a'), entry('b'), entry('c')]);
      c.select('b');
      c.setTextScale(2);
      c.updateEntries([entry('a'), entry('c')]);
      expect(c.selected!.id, 'c');
      c.updateEntries([entry('a')]);
      expect(c.selected!.id, 'a');
      c.updateEntries([]);
      expect(c.selected, isNull);
      c.updateEntries([entry('b')]);
      expect(c.scaleFor(c.selected!), isNull);
    },
  );

  test('Filters without invoking factories and uses a symbol for an unnamed preview', () {
    final c = PreviewController([
      entry('save'),
      entry('badge', group: 'States', name: 'Online'),
    ]);
    for (final term in ['STates', 'ONLINE', 'badge.dart', 'buildBadge']) {
      c.search(term);
      expect(c.filteredEntries.single.id, 'badge');
    }
    c.search('absent');
    expect(c.selected, isNull);
    c.search('forms');
    expect(c.selected!.title, 'buildsave');
  });
}
