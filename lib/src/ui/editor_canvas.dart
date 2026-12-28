import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../editor_connection.dart';
import '../preview_entry.dart';
import 'editor_frame_stub.dart'
    if (dart.library.js_interop) 'editor_frame_web.dart';

class EditorCanvas extends StatefulWidget {
  const EditorCanvas({
    super.key,
    required this.entry,
    required this.request,
    required this.visible,
  });
  final PreviewEntry? entry;
  final int request;
  final bool visible;

  @override
  State<EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends State<EditorCanvas> {
  Timer? _timeout;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    editorConnection.addListener(_ready);
    if (editorConnection.value == null) _connect();
  }

  void _connect() {
    print('FWP: request editor connection');
    _timeout = Timer(
      const Duration(seconds: 8),
      () => setState(() => _failed = true),
    );
  }

  void _ready() {
    _timeout?.cancel();
    setState(() => _failed = false);
  }

  @override
  void dispose() {
    _timeout?.cancel();
    editorConnection.removeListener(_ready);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = editorConnection.value;
    if (connection == null) {
      return Center(
        child: _failed
            ? TextButton.icon(
                onPressed: () {
                  setState(() => _failed = false);
                  _connect();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Retry editor connection'),
              )
            : const Text('Connecting to editor…'),
      );
    }
    return EditorFrame(
      key: ValueKey(connection),
      connection: connection,
      state: {
        'dark': Theme.of(context).brightness == Brightness.dark,
        'visible': widget.visible,
        'request': widget.request,
        'source': widget.entry?.source,
        'line': widget.entry?.line,
      },
    );
  }
}
