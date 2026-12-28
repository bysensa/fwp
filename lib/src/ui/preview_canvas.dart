import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../preview_controller.dart';
import '../preview_entry.dart';
import '../preview_surface.dart';
import 'theme.dart';

class PreviewCanvas extends StatefulWidget {
  const PreviewCanvas({super.key, required this.controller});
  final PreviewController controller;

  @override
  State<PreviewCanvas> createState() => _PreviewCanvasState();
}

class _PreviewCanvasState extends State<PreviewCanvas> {
  static const _extent = 332.0;
  late final _scroll = ScrollController()..addListener(_onScroll);
  double? _zoom;
  int? _activeIndex;
  PreviewController get _c => widget.controller;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _activate(PreviewEntry entry) {
    _activeIndex = _c.filteredEntries.indexOf(entry);
    _c.select(entry.id);
  }

  void _onScroll() {
    final active = _c.selected;
    if (active == null || _c.mode != PreviewMode.all || !_scroll.hasClients) {
      return;
    }
    final start = _scroll.offset;
    final height = _scroll.position.viewportDimension;
    final entries = _c.filteredEntries;
    final top = (_activeIndex ?? entries.indexOf(active)) * _extent;
    if (top + _extent > start && top < start + height) return;
    final index = ((start + height / 2) / _extent).floor().clamp(
      0,
      entries.length - 1,
    );
    _activate(entries[index]);
  }

  void _reveal(PreviewEntry entry) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients || entry != _c.selected) return;
      final position = _scroll.position;
      final top = _c.filteredEntries.indexOf(entry) * _extent;
      final target = top - (position.viewportDimension - _extent) / 2;
      _scroll.jumpTo(target.clamp(0.0, position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final entry = _c.selected;
      final all = _c.mode == PreviewMode.all;
      final index = all && entry != null
          ? _c.filteredEntries.indexOf(entry)
          : null;
      if (index != _activeIndex && entry != null && all) _reveal(entry);
      _activeIndex = index;
      return ColoredBox(
        color: colors.surfaceContainerLow,
        child: Column(
          children: [
            Material(
              color: colors.surface,
              child: SizedBox(
                height: 52,
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    Segments(
                      const ['Selected', 'All'],
                      _c.mode.index,
                      (i) => _c.setMode(PreviewMode.values[i]),
                    ),
                    const SizedBox(width: 8),
                    if (entry != null && !all)
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            reverse: true,
                            child: Row(
                              children: [
                                IconButton(
                                  tooltip: 'Zoom out',
                                  icon: const Icon(Icons.remove),
                                  onPressed: () => _changeZoom(-0.25),
                                ),
                                Tooltip(
                                  message: 'Actual size',
                                  child: InkWell(
                                    onTap: () => setState(() => _zoom = 1),
                                    child: SizedBox(
                                      width: 48,
                                      height: 32,
                                      child: Center(
                                        child: Text(
                                          _zoom == null
                                              ? 'Fit'
                                              : '${(_zoom! * 100).round()}%',
                                          style: mono,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Zoom in',
                                  icon: const Icon(Icons.add),
                                  onPressed: () => _changeZoom(0.25),
                                ),
                                IconButton(
                                  tooltip: 'Fit to view',
                                  icon: const Icon(Icons.fit_screen_outlined),
                                  onPressed: () => setState(() => _zoom = null),
                                ),
                                const SizedBox(
                                  height: 20,
                                  child: VerticalDivider(width: 16),
                                ),
                                ..._actions(entry),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
            const Divider(),
            Expanded(
              child: CustomPaint(
                painter: _Dots(colors.outlineVariant),
                child: SizedBox.expand(
                  child: entry == null
                      ? _empty(colors)
                      : all
                      ? _list(colors)
                      : _single(entry),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  void _changeZoom(double delta) {
    setState(() => _zoom = ((_zoom ?? 1) + delta).clamp(0.25, 4.0));
  }

  List<Widget> _actions(PreviewEntry entry) {
    final brightness =
        _c.brightnessFor(entry) ??
        entry.config.brightness ??
        MediaQuery.platformBrightnessOf(context);
    final dark = brightness == Brightness.dark;
    return [
      IconButton(
        tooltip: 'Toggle preview brightness',
        icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
        onPressed: () {
          _activate(entry);
          _c.setBrightness(dark ? Brightness.light : Brightness.dark);
        },
      ),
      IconButton(
        tooltip: 'Reset widget',
        icon: const Icon(Icons.refresh_rounded),
        onPressed: () {
          _activate(entry);
          _c.resetWidget();
        },
      ),
    ];
  }

  Widget _empty(ColorScheme colors) {
    final searching = _c.query.isNotEmpty;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            searching ? Icons.search_off : Icons.layers_outlined,
            size: 34,
            color: colors.primary,
          ),
          const SizedBox(height: 12),
          Text(
            searching ? 'No matching previews' : 'No previews yet',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
          ),
          const SizedBox(height: 8),
          Text(
            searching ? 'Try another name, group or path.' : "@Preview(name: 'Hello')\nWidget hello() => const Text('Hello');",
            textAlign: TextAlign.center,
            style: mono.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _surface(PreviewEntry entry) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border.all(
        color: Theme.of(context).colorScheme.outlineVariant,
        strokeAlign: BorderSide.strokeAlignOutside,
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x12132332),
          blurRadius: 16,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: PreviewSurface(
      key: ValueKey((entry.id, _c.revisionOf(entry))),
      entry: entry,
      inspectable: entry == _c.selected,
      brightness: _c.brightnessFor(entry),
      size: _c.sizeFor(entry),
      textScale: _c.scaleFor(entry),
    ),
  );

  Widget _single(PreviewEntry entry) => LayoutBuilder(
    builder: (context, constraints) {
      final size = PreviewSurface.viewport(entry, _c.sizeFor(entry));
      final fit = math.min(
        (constraints.maxWidth - 40) / size.width,
        (constraints.maxHeight - 40) / size.height,
      );
      final scale = _zoom ?? fit.clamp(0.01, 1.0);
      return Center(
        child: SingleChildScrollView(
          primary: false,
          child: SingleChildScrollView(
            primary: false,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(18),
            child: SizedBox(
              width: size.width * scale,
              height: size.height * scale,
              child: FittedBox(child: _surface(entry)),
            ),
          ),
        ),
      );
    },
  );

  Widget _list(ColorScheme colors) {
    final items = _c.filteredEntries;
    return ListView.builder(
      controller: _scroll,
      itemCount: items.length,
      itemExtent: _extent,
      addAutomaticKeepAlives: false,
      findChildIndexCallback: (key) {
        final index = items.indexWhere((e) => ValueKey(e.id) == key);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) {
        final entry = items[index];
        final active = entry == _c.selected;
        return Listener(
          key: ValueKey(entry.id),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (_) => _activate(entry),
          child: Container(
            margin: const EdgeInsets.fromLTRB(18, 14, 18, 2),
            decoration: BoxDecoration(
              color: colors.surface.withValues(alpha: 0.62),
              border: Border.all(
                color: active ? colors.primary : colors.outlineVariant,
                width: active ? 1.5 : 1,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 5, 6, 5),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${entry.group}  /  ${entry.title}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: active ? colors.primary : colors.onSurface,
                          ),
                        ),
                      ),
                      ..._actions(entry),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _surface(entry),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Dots extends CustomPainter {
  const _Dots(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (double y = 10; y < size.height; y += 20) {
      for (double x = 10; x < size.width; x += 20) {
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots oldDelegate) => oldDelegate.color != color;
}
