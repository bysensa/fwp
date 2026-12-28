import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';

/// A single variant in the preview catalog.
///
/// One declaration can produce multiple entries. Each entry pairs a
/// transformed [Preview] configuration with a widget factory and its source
/// location.
final class PreviewEntry {
  /// Describes a variant without building its widget.
  const PreviewEntry({
    required this.id,
    required this.source,
    required this.line,
    required this.symbol,
    required this.config,
    required this.create,
  });

  /// Identifies this variant across reloads using its library, declaration,
  /// annotation order and variant index.
  final String id;

  /// Absolute path to the Dart file that declares the preview.
  final String source;

  /// One-based line number where the editor opens [source].
  final int line;

  /// Name of the annotated function, constructor or static method.
  final String symbol;

  /// The configuration after Flutter applies the annotation's transformation.
  final Preview config;

  /// Builds the widget before the preview wrapper and theme are applied.
  final Widget Function() create;

  /// Display name of the variant, falling back to [symbol].
  String get title => config.name ?? symbol;

  /// Group used to organize this variant in the preview tree.
  String get group => config.group;

  /// Display path starting at the last `lib/` directory, if present.
  String get path {
    final path = source.replaceAll(r'\', '/');
    final lib = path.lastIndexOf('/lib/');
    return lib < 0 ? path : path.substring(lib + 1);
  }

  /// File name at the end of [path].
  String get file => path.split('/').last;

  /// Source location displayed as a path followed by a line number.
  String get location => '$path:$line';

  /// Key for the root of this entry's preview subtree.
  GlobalKey get rootKey => GlobalObjectKey(this);
}
