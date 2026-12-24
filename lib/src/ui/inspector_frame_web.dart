import 'dart:js_interop';

import 'package:flutter/widgets.dart';

extension type _Frame(JSObject _) implements JSObject {
  external void setAttribute(String name, String value);
}

Widget buildInspectorFrame(Uri uri, {required Key key}) =>
    HtmlElementView.fromTagName(
      key: key,
      tagName: 'iframe',
      onElementCreated: (element) {
        _Frame(element as JSObject)
          ..setAttribute('title', 'Flutter Inspector')
          ..setAttribute(
            'style',
            'width:100%;height:100%;border:0;display:block',
          )
          ..setAttribute('referrerpolicy', 'no-referrer')
          ..setAttribute('src', uri.toString());
      },
    );
