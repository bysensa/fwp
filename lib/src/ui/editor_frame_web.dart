import 'dart:js_interop';

import 'package:flutter/widgets.dart';

import '../editor_connection.dart';

extension type _Frame(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
  external set onload(JSFunction? fn);
  external _Window? get contentWindow;
}

extension type _Window(JSObject _) implements JSObject {
  external void postMessage(JSAny? data, String targetOrigin);
}

class EditorFrame extends StatefulWidget {
  const EditorFrame({super.key, required this.connection, required this.state});
  final EditorConnection connection;
  final Map<String, Object?> state;

  @override
  State<EditorFrame> createState() => _EditorFrameState();
}

class _EditorFrameState extends State<EditorFrame> {
  _Frame? _frame;

  void _sync() {
    _frame?.contentWindow?.postMessage(
      {'token': widget.connection.token, ...widget.state}.jsify(),
      widget.connection.uri.origin,
    );
  }

  @override
  void didUpdateWidget(EditorFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _frame?.onload = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      _frame = _Frame(element as JSObject)
        ..setAttribute('title', 'Dart code editor')
        ..setAttribute('style', 'width:100%;height:100%;border:0;display:block')
        ..setAttribute('referrerpolicy', 'no-referrer')
        ..onload = _sync.toJS
        ..setAttribute('src', widget.connection.uri.toString());
    },
  );
}
