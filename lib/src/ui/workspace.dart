import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../inspector_connection.dart';
import '../preview_controller.dart';
import '../preview_surface.dart';
import 'preview_canvas.dart';
import 'preview_inspector.dart';
import 'preview_tree.dart';
import 'theme.dart';

class Workspace extends StatefulWidget {
  const Workspace({super.key, required this.controller});
  final PreviewController controller;

  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> {
  static const _overlayThreshold = 940.0;
  final _tree = GlobalKey<PreviewTreeState>();
  final _scaffold = GlobalKey<ScaffoldState>();
  final _picking =
      WidgetsBinding.instance.debugShowWidgetInspectorOverrideNotifier;
  final _selection = WidgetInspectorService.instance.selection;
  double _left = 260;
  double _right = 420;
  bool _inspecting = false;
  ThemeMode _theme = ThemeMode.system;
  PreviewController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _picking.addListener(_beginPick);
  }

  void _beginPick() {
    // An earlier tree selection must not keep the overlay over the canvas.
    if (_picking.value &&
        _inspecting &&
        MediaQuery.sizeOf(context).width < _overlayThreshold) {
      _selection.clear();
    }
  }

  @override
  void dispose() {
    _picking.removeListener(_beginPick);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FWP · Widget previews',
    debugShowCheckedModeBanner: false,
    theme: workspaceTheme(Brightness.light),
    darkTheme: workspaceTheme(Brightness.dark),
    themeMode: _theme,
    home: LayoutBuilder(builder: _layout),
  );

  Widget _layout(BuildContext context, BoxConstraints box) {
    final colors = Theme.of(context).colorScheme;
    final wide = box.maxWidth >= 700;
    final overlay = box.maxWidth < _overlayThreshold;
    final left = _left
        .clamp(
          210.0,
          math.max(210.0, box.maxWidth - (overlay || !_inspecting ? 380 : 660)),
        )
        .toDouble();
    final right = overlay
        ? math.min(420.0, box.maxWidth)
        : _right
              .clamp(310.0, math.max(310.0, box.maxWidth - left - 370))
              .toDouble();
    final tree = Column(
      children: [
        SizedBox(
          height: 55,
          child: Row(
            children: [
              const SizedBox(width: 17),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  color: colors.primary,
                ),
                child: Icon(
                  Icons.layers_outlined,
                  size: 20,
                  color: colors.surface,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'FWP',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Toggle workspace theme',
                icon: Icon(
                  colors.brightness == Brightness.light
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                ),
                onPressed: () => setState(() {
                  _theme = colors.brightness == Brightness.light
                      ? ThemeMode.dark
                      : ThemeMode.light;
                }),
              ),
              const SizedBox(width: 10),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: PreviewTree(key: _tree, controller: _c),
        ),
      ],
    );

    void search() {
      if (!wide) {
        _scaffold.currentState!.openDrawer();
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _tree.currentState?.focusSearch(),
        );
      } else {
        _tree.currentState?.focusSearch();
      }
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): search,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): search,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_picking.value) {
            exitWidgetSelection();
          } else if (_inspecting) {
            setState(() => _inspecting = false);
          }
        },
      },
      child: Scaffold(
        key: _scaffold,
        drawer: wide ? null : Drawer(width: 270, child: tree),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Row(
                      children: [
                        if (wide) ...[
                          SizedBox(width: left, child: tree),
                          const VerticalDivider(),
                        ],
                        Expanded(
                          key: const ValueKey('canvas'),
                          child: Column(
                            children: [
                              SizedBox(
                                height: 55,
                                child: _header(context, wide),
                              ),
                              const Divider(),
                              Expanded(child: PreviewCanvas(controller: _c)),
                            ],
                          ),
                        ),
                        if (_inspecting && !overlay) SizedBox(width: right + 1),
                      ],
                    ),
                    if (wide)
                      _split(
                        left - 3,
                        (dx) => setState(() => _left = left + dx),
                      ),
                    if (_inspecting) ...[
                      Positioned(
                        key: const ValueKey('inspector'),
                        right: 0,
                        top: 0,
                        bottom: 0,
                        width: right + 1,
                        child: ListenableBuilder(
                          listenable: Listenable.merge([_picking, _selection]),
                          builder: (_, child) => Offstage(
                            offstage:
                                overlay && _picking.value && !_selection.active,
                            child: child,
                          ),
                          child: _inspector(colors, overlay),
                        ),
                      ),
                      if (!overlay)
                        _split(
                          box.maxWidth - right - 4,
                          (dx) => setState(() => _right = right - dx),
                        ),
                    ],
                  ],
                ),
              ),
              const Divider(),
              SizedBox(height: 34, child: _footer(context, wide)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inspector(ColorScheme colors, bool overlay) => Material(
    color: colors.surface,
    elevation: overlay ? 8 : 0,
    child: Row(
      children: [
        const VerticalDivider(),
        Expanded(
          child: Column(
            children: [
              SizedBox(
                height: 55,
                child: Row(
                  children: [
                    const SizedBox(width: 16),
                    const Text(
                      'Inspector',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Close inspector',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _inspecting = false),
                    ),
                    const SizedBox(width: 10),
                  ],
                ),
              ),
              const Divider(),
              Expanded(
                child: ListenableBuilder(
                  listenable: _c,
                  builder: (context, _) => _c.selected == null
                      ? const Center(child: Text('No preview selected'))
                      : PreviewInspector(controller: _c),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _split(double x, ValueChanged<double> adjust) => Positioned(
    top: 0,
    bottom: 0,
    left: x,
    width: 7,
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (event) => adjust(event.delta.dx),
      ),
    ),
  );

  Widget _header(BuildContext context, bool wide) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final colors = Theme.of(context).colorScheme;
      final current = _c.selected;
      return Row(
        children: [
          if (!wide)
            IconButton(
              tooltip: 'Open previews',
              icon: const Icon(Icons.menu),
              onPressed: () => _scaffold.currentState!.openDrawer(),
            ),
          SizedBox(width: wide ? 20 : 6),
          Expanded(
            child: Row(
              children: [
                if (current != null) ...[
                  Flexible(
                    child: Text(
                      current.group,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.chevron_right, size: 16),
                  ),
                ],
                Expanded(
                  flex: 2,
                  child: Text(
                    current?.title ?? 'Previews',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: _inspecting
                  ? colors.primary
                  : colors.onSurfaceVariant,
              backgroundColor: _inspecting ? colors.primaryContainer : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(7),
              ),
            ),
            onPressed: () => setState(() => _inspecting = !_inspecting),
            icon: const Icon(Icons.view_sidebar_outlined, size: 18),
            label: const Text('Inspector', style: TextStyle(fontSize: 13)),
          ),
          const SizedBox(width: 12),
        ],
      );
    },
  );

  Widget _footer(BuildContext context, bool wide) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final entry = _c.selected;
      if (entry == null) return const SizedBox.shrink();
      final size = PreviewSurface.viewport(entry, _c.sizeFor(entry));
      final colors = Theme.of(context).colorScheme;
      return DefaultTextStyle(
        style: mono.copyWith(color: colors.onSurfaceVariant, fontSize: 11.5),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(Icons.code, size: 16, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Tooltip(
                  message: 'Copy source location',
                  child: InkWell(
                    onTap: () =>
                        Clipboard.setData(ClipboardData(text: entry.location)),
                    child: Text(
                      entry.location,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ),
              if (wide) Text('${size.width.round()} × ${size.height.round()}'),
              const SizedBox(width: 24),
              Text(
                '${_c.filteredEntries.indexOf(entry) + 1} / ${_c.filteredEntries.length}',
              ),
            ],
          ),
        ),
      );
    },
  );
}
