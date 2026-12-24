import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

/// One transformed configuration. The widget factory is only called on mount.
final class PreviewEntry {
  const PreviewEntry({
    required this.id,
    required this.source,
    required this.line,
    required this.symbol,
    required this.config,
    required this.create,
  });

  final String id;
  final String source;
  final int line;
  final String symbol;
  final Preview config;
  final Widget Function() create;

  String get title => config.name ?? symbol;
  String get group => config.group;
  String get path {
    final path = source.replaceAll(r'\', '/');
    final lib = path.lastIndexOf('/lib/');
    return lib < 0 ? path : path.substring(lib + 1);
  }

  String get file => path.split('/').last;
  String get location => '$path:$line';
  GlobalKey get rootKey => GlobalObjectKey(this);
}
