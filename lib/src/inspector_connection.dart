import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

final _inspectorUri = ValueNotifier<Uri?>(null);

ValueListenable<Uri?> get inspectorUri => _inspectorUri;

void registerInspectorConnection() {
  developer.registerExtension('ext.fwp.setInspectorUri', _setInspectorUri);
}

bool _local(Uri uri) =>
    uri.userInfo.isEmpty &&
    const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host);

Future<developer.ServiceExtensionResponse> _setInspectorUri(
  String method,
  Map<String, String> parameters,
) async {
  final uri = Uri.tryParse(parameters['uri'] ?? '');
  final service = Uri.tryParse(uri?.queryParameters['uri'] ?? '');
  if (uri == null ||
      !_local(uri) ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      !uri.path.endsWith('/inspector') ||
      uri.queryParameters['embedMode'] != 'one' ||
      service == null ||
      !_local(service) ||
      !const {'ws', 'wss'}.contains(service.scheme)) {
    return developer.ServiceExtensionResponse.error(
      developer.ServiceExtensionResponse.invalidParams,
      '{"message":"Expected a local DevTools inspector and VM service."}',
    );
  }
  _inspectorUri.value = uri;
  return developer.ServiceExtensionResponse.result('{"type":"Success"}');
}

void exitWidgetSelection() {
  final binding = WidgetsBinding.instance;
  if (binding.debugShowWidgetInspectorOverride) {
    binding.debugShowWidgetInspectorOverride = false;
    // Keep DevTools' toolbar in sync when Esc is handled by the workspace.
    developer.postEvent('Flutter.ServiceExtensionStateChanged', {
      'extension': 'ext.flutter.inspector.show',
      'value': false,
    });
  }
  WidgetInspectorService.instance.selection.clear();
}
