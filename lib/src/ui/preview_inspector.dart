import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../inspector_connection.dart';
import '../preview_controller.dart';
import '../preview_surface.dart';
import 'inspector_frame_stub.dart'
    if (dart.library.js_interop) 'inspector_frame_web.dart';
import 'theme.dart';

class PreviewInspector extends StatefulWidget {
  const PreviewInspector({super.key, required this.controller});
  final PreviewController controller;

  @override
  State<PreviewInspector> createState() => _PreviewInspectorState();
}

class _PreviewInspectorState extends State<PreviewInspector> {
  int _tab = 0;
  PreviewController get _c => widget.controller;

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => exitWidgetSelection());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Segments(const ['Widget', 'Preview'], _tab, (tab) {
          if (tab == _tab) return;
          exitWidgetSelection();
          setState(() => _tab = tab);
        }),
      ),
      const Divider(),
      Expanded(
        child: _tab == 0
            ? _WidgetTab(
                key: ValueKey((
                  _c.selected!,
                  _c.mode,
                  _c.revisionOf(_c.selected!),
                )),
              )
            : _previewTab(),
      ),
    ],
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: label.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  Widget _previewTab() {
    final entry = _c.selected!;
    final size = PreviewSurface.viewport(entry, _c.sizeFor(entry));
    final brightness = _c.brightnessFor(entry);
    final scale = _c.scaleFor(entry);
    const modes = [null, Brightness.light, Brightness.dark];
    return ListView(
      primary: false,
      padding: const EdgeInsets.all(16),
      children: [
        _label('VIEWPORT'),
        Row(
          children: [
            Expanded(
              child: _dimension(
                'Width',
                size.width,
                (w) => _c.setSize(Size(w, size.height)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _dimension(
                'Height',
                size.height,
                (h) => _c.setSize(Size(size.width, h)),
              ),
            ),
          ],
        ),
        const Divider(height: 40),
        _label('APPEARANCE'),
        Align(
          alignment: Alignment.centerLeft,
          child: Segments(
            const ['Auto', 'Light', 'Dark'],
            modes.indexOf(brightness),
            (i) => _c.setBrightness(modes[i]),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Text('Text scale', style: TextStyle(fontSize: 13)),
            ),
            DropdownButton<double>(
              value: scale ?? 0,
              style: mono.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
              items: [
                const DropdownMenuItem(value: 0, child: Text('Auto')),
                for (final s in [0.8, 1.0, 1.25, 1.5, 2.0, 3.0])
                  DropdownMenuItem(value: s, child: Text('$s×')),
              ],
              onChanged: (value) => _c.setTextScale(value == 0 ? null : value),
            ),
          ],
        ),
        const Divider(height: 40),
        _label('SOURCE'),
        Row(
          children: [
            Expanded(child: SelectableText(entry.location, style: mono)),
            IconButton(
              tooltip: 'Copy source location',
              icon: const Icon(Icons.copy_rounded, size: 15),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: entry.location)),
            ),
          ],
        ),
        SelectableText(entry.symbol, style: mono),
        const SizedBox(height: 24),
        OutlinedButton(
          onPressed: _c.resetOverrides,
          child: const Text('Reset to annotation'),
        ),
      ],
    );
  }

  Widget _dimension(String title, double value, ValueChanged<double> apply) =>
      TextFormField(
        key: ValueKey((_c.selected!.id, title, value)),
        initialValue: value.toStringAsFixed(
          value == value.roundToDouble() ? 0 : 1,
        ),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: mono,
        decoration: InputDecoration(labelText: title, suffixText: 'px'),
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: (input) {
          final number = double.tryParse(input ?? '');
          return number == null || !number.isFinite || number <= 0
              ? 'Positive value'
              : null;
        },
        onFieldSubmitted: (text) {
          final number = double.tryParse(text);
          if (number != null && number.isFinite && number > 0) apply(number);
        },
      );
}

// The web debugger does not emit IsolateReload on a non-pausing reload.
// The new catalog supplies fresh entries, so key the tab by the entry itself
// and attach DevTools after the new subtree mounts. Resizing keeps the frame.
class _WidgetTab extends StatefulWidget {
  const _WidgetTab({required super.key});

  @override
  State<_WidgetTab> createState() => _WidgetTabState();
}

class _WidgetTabState extends State<_WidgetTab> {
  Timer? _timeout;
  bool _ready = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      WidgetInspectorService.instance.selection.clear();
      inspectorUri.addListener(_connected);
      setState(() => _ready = true);
      if (inspectorUri.value == null) _wait();
    });
  }

  void _connected() {
    _timeout?.cancel();
    setState(() => _failed = false);
  }

  void _wait() {
    _timeout = Timer(const Duration(seconds: 8), () {
      setState(() => _failed = true);
    });
  }

  void _retry() {
    setState(() => _failed = false);
    _wait();
    // Flutter forwards app logs to the runner, which owns the session URI.
    print('FWP: request inspector connection');
  }

  @override
  void dispose() {
    inspectorUri.removeListener(_connected);
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uri = inspectorUri.value;
    if (_ready && uri != null) {
      // The iframe is transparent until DevTools paints its first frame.
      return Stack(
        fit: StackFit.expand,
        children: [
          const ExcludeSemantics(
            child: Center(child: Text('Loading Flutter DevTools…')),
          ),
          buildInspectorFrame(uri, key: ObjectKey(uri)),
        ],
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_failed) ...[
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            const Text('Connecting to Flutter DevTools…'),
          ] else ...[
            const Text('Flutter DevTools unavailable'),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _retry, child: const Text('Retry')),
          ],
        ],
      ),
    );
  }
}
