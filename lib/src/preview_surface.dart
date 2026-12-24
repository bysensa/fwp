import 'package:material_ui/material_ui.dart';

import 'preview_entry.dart';

/// Provides a separate navigator, media query, theme and locale to each preview.
class PreviewSurface extends StatefulWidget {
  const PreviewSurface({
    super.key,
    required this.entry,
    this.inspectable = true,
    this.brightness,
    this.size,
    this.textScale,
  });

  final PreviewEntry entry;
  final bool inspectable;
  final Brightness? brightness;
  final Size? size;
  final double? textScale;

  static Size viewport(PreviewEntry entry, Size? override) {
    final size = override ?? entry.config.size;
    return Size(
      size != null && size.width.isFinite ? size.width : 360,
      size != null && size.height.isFinite ? size.height : 200,
    );
  }

  @override
  State<PreviewSurface> createState() => _PreviewSurfaceState();
}

class _PreviewSurfaceState extends State<PreviewSurface> {
  // Preserve the live subtree when the inspector overlay is inserted or a
  // reloaded catalog supplies a new descriptor for this same preview.
  final _content = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final config = entry.config;
    final size = PreviewSurface.viewport(entry, widget.size);
    final brightness =
        widget.brightness ??
        config.brightness ??
        MediaQuery.platformBrightnessOf(context);
    final scale = widget.textScale ?? config.textScaleFactor;
    final media = MediaQuery.of(context).copyWith(
      size: size,
      padding: EdgeInsets.zero,
      viewPadding: EdgeInsets.zero,
      platformBrightness: brightness,
      textScaler: scale == null ? null : TextScaler.linear(scale),
    );
    try {
      final locale = config.localizations?.call();
      return SizedBox.fromSize(
        size: size,
        child: ClipRect(
          child: MediaQuery(
            data: media,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(brightness: brightness),
              themeAnimationDuration: Duration.zero,
              locale: locale?.locale,
              supportedLocales:
                  locale?.supportedLocales ?? const [Locale('en', 'US')],
              localizationsDelegates: locale?.localizationsDelegates,
              localeListResolutionCallback:
                  locale?.localeListResolutionCallback,
              localeResolutionCallback: locale?.localeResolutionCallback,
              // Mounting a card must not steal focus from the tree or search.
              builder: (_, _) => Navigator(
                requestFocus: false,
                pages: [
                  MaterialPage<void>(
                    child: Material(
                      child: Center(child: Builder(builder: _buildContent)),
                    ),
                  ),
                ],
                onDidRemovePage: (_) {},
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      return SizedBox.fromSize(size: size, child: _error(error));
    }
  }

  Widget _buildContent(BuildContext context) {
    final entry = widget.entry;
    final config = entry.config;
    try {
      final raw = entry.create();
      final child = config.wrapper?.call(raw) ?? raw;
      final content = KeyedSubtree(key: _content, child: child);
      final selecting =
          WidgetsBinding.instance.debugShowWidgetInspectorOverrideNotifier;
      final selection = WidgetInspectorService.instance.selection;
      final inspected = KeyedSubtree(
        key: entry.rootKey,
        child: ListenableBuilder(
          listenable: Listenable.merge([selecting, selection]),
          child: widget.inspectable
              ? EnableWidgetInspectorScope(child: content)
              : content,
          builder: (_, child) {
            if (!widget.inspectable) {
              return IgnorePointer(ignoring: selecting.value, child: child);
            }
            if (!selecting.value && !selection.active) return child!;
            return WidgetInspector(
              exitWidgetSelectionButtonBuilder: null,
              moveExitWidgetSelectionButtonBuilder: null,
              tapBehaviorButtonBuilder: null,
              child: child!,
            );
          },
        ),
      );
      return config.theme?.call().apply(context, inspected) ?? inspected;
    } catch (error) {
      return _error(error);
    }
  }

  Widget _error(Object error) => ColoredBox(
    color: const Color(0xffffeded),
    child: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Text(
          '${widget.entry.location}\n$error',
          style: const TextStyle(fontSize: 13, color: Color(0xff982525)),
        ),
      ),
    ),
  );
}
