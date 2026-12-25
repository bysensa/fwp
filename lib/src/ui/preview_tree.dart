import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../inspector_connection.dart';
import '../preview_controller.dart';
import '../preview_entry.dart';
import 'theme.dart';

class PreviewTree extends StatefulWidget {
  const PreviewTree({super.key, required this.controller, this.onSelected});
  final ValueChanged<PreviewEntry>? onSelected;
  final PreviewController controller;

  @override
  State<PreviewTree> createState() => PreviewTreeState();
}

class PreviewTreeState extends State<PreviewTree> {
  final _collapsed = <(String, String?)>{};
  final _scroll = ScrollController();
  final _search = FocusNode();
  late final _text = TextEditingController(text: widget.controller.query);
  PreviewEntry? _last;
  static const _height = 32.0;

  void focusSearch() {
    _search.requestFocus();
    _text.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _text.text.length,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _text.dispose();
    _search.dispose();
    super.dispose();
  }

  void _select(PreviewEntry entry) {
    widget.controller.select(entry.id);
    widget.onSelected?.call(entry);
  }

  void _step(int delta) {
    final entries = widget.controller.filteredEntries;
    if (entries.isEmpty) return;
    final index = entries.indexOf(widget.controller.selected!);
    _select(entries[(index + delta).clamp(0, entries.length - 1)]);
  }

  void _reveal(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients || index < 0) return;
      final position = _scroll.position;
      final y = index * _height;
      if (y < position.pixels ||
          y + _height > position.pixels + position.viewportDimension) {
        _scroll.jumpTo(
          (y - position.viewportDimension / 2).clamp(
            0.0,
            position.maxScrollExtent,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final colors = Theme.of(context).colorScheme;
      final selected = c.selected;
      final reveal =
          _last?.id != selected?.id ||
          _last?.group != selected?.group ||
          _last?.path != selected?.path;
      _last = selected;
      if (reveal && selected != null) {
        _collapsed.remove((selected.group, null));
        _collapsed.remove((selected.group, selected.path));
      }

      final groups = PreviewController.groupEntries(c.filteredEntries);
      final rows = <WidgetBuilder>[];
      for (final group in groups.entries) {
        final key = (group.key, null);
        final count = group.value.values.fold(
          0,
          (n, children) => n + children.length,
        );
        rows.add((_) => _branch(key, group.key, count));
        if (_collapsed.contains(key)) continue;
        for (final file in group.value.entries) {
          final fileKey = (group.key, file.key);
          rows.add((_) => _branch(fileKey, file.value.first.file, null));
          if (_collapsed.contains(fileKey)) continue;
          for (final e in file.value) {
            if (e == selected && reveal) _reveal(rows.length);
            rows.add((_) => _leaf(e, e == selected));
          }
        }
      }
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => _step(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => _step(-1),
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (WidgetsBinding.instance.debugShowWidgetInspectorOverride) {
              exitWidgetSelection();
              return;
            }
            _text.clear();
            c.search('');
            _search.unfocus();
          },
        },
        child: Focus(
          autofocus: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 14, 13, 18),
                child: TextField(
                  controller: _text,
                  focusNode: _search,
                  style: const TextStyle(fontSize: 13),
                  onChanged: c.search,
                  onSubmitted: (_) => _search.unfocus(),
                  decoration: InputDecoration(
                    hintText: 'Search previews',
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    prefixIconConstraints: const BoxConstraints(minWidth: 34),
                    suffixIconConstraints: const BoxConstraints(minWidth: 34),
                    suffixIcon: c.query.isEmpty
                        ? Text(
                            Theme.of(context).platform == TargetPlatform.macOS
                                ? '⌘ K'
                                : 'Ctrl K',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          )
                        : IconButton(
                            icon: const Icon(Icons.close, size: 15),
                            tooltip: 'Clear search',
                            onPressed: () {
                              _text.clear();
                              c.search('');
                            },
                          ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 9),
                child: Row(
                  children: [
                    Text(
                      'PREVIEWS',
                      style: label.copyWith(color: colors.onSurfaceVariant),
                    ),
                    const Spacer(),
                    Text(
                      '${c.filteredEntries.length}',
                      style: mono.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: rows.isEmpty
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: Text(
                          c.query.isEmpty ? 'No previews yet' : 'No matches',
                        ),
                      )
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        itemExtent: _height,
                        itemCount: rows.length,
                        itemBuilder: (context, i) => rows[i](context),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _branch((String, String?) key, String title, int? count) {
    final colors = Theme.of(context).colorScheme;
    final file = key.$2 != null;
    final closed = _collapsed.contains(key);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => setState(() {
        if (!_collapsed.remove(key)) _collapsed.add(key);
      }),
      child: Padding(
        padding: EdgeInsets.only(left: file ? 20 : 2, right: 10),
        child: Row(
          children: [
            Icon(closed ? Icons.chevron_right : Icons.expand_more, size: 16),
            const SizedBox(width: 4),
            Icon(
              file
                  ? Icons.description_outlined
                  : closed
                  ? Icons.folder_outlined
                  : Icons.folder_open_rounded,
              size: 16,
              color: file ? colors.onSurfaceVariant : colors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Tooltip(
                message: key.$2 ?? title,
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: file ? 12 : 13,
                    fontWeight: file ? FontWeight.w400 : FontWeight.w600,
                    color: file ? colors.onSurfaceVariant : colors.onSurface,
                  ),
                ),
              ),
            ),
            if (count != null)
              Text(
                '$count',
                style: mono.copyWith(
                  color: colors.onSurfaceVariant,
                  fontSize: 11,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _leaf(PreviewEntry entry, bool selected) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: Material(
        color: selected ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () {
            _select(entry);
            final scaffold = Scaffold.maybeOf(context);
            if (scaffold?.isDrawerOpen ?? false) scaffold!.closeDrawer();
          },
          child: Row(
            children: [
              const SizedBox(width: 61),
              Transform.rotate(
                angle: 0.785398,
                child: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: selected ? colors.primary : null,
                    borderRadius: BorderRadius.circular(2),
                    border: Border.all(
                      color: selected
                          ? colors.primary
                          : colors.onSurfaceVariant,
                      width: 1.3,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  entry.title,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    fontSize: 13,
                    color: selected ? colors.primary : colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
