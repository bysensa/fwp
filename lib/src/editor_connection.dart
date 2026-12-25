import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

typedef EditorConnection = ({Uri uri, String token});
final _connection = ValueNotifier<EditorConnection?>(null);
ValueListenable<EditorConnection?> get editorConnection => _connection;

void registerEditorConnection() {
  developer.registerExtension('ext.fwp.setEditorConnection', (
    method,
    params,
  ) async {
    final uri = Uri.tryParse(params['uri'] ?? '');
    final token = params['token'];
    if (uri == null ||
        uri.scheme != 'http' ||
        uri.host != '127.0.0.1' ||
        uri.userInfo.isNotEmpty ||
        !uri.hasPort ||
        uri.path != '/' ||
        uri.hasQuery ||
        uri.hasFragment ||
        token == null ||
        token.isEmpty) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.invalidParams,
        '{"message":"Expected a local FWP editor connection."}',
      );
    }
    _connection.value = (uri: uri, token: token);
    return developer.ServiceExtensionResponse.result('{"type":"Success"}');
  });
}
