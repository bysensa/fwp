import 'package:material_ui/material_ui.dart';

const mono = TextStyle(fontFamily: 'monospace', fontSize: 12);
const label = TextStyle(
  fontSize: 10.5,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.25,
);

ThemeData workspaceTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff008571),
        brightness: brightness,
      ).copyWith(
        primary: Color(dark ? 0xff67e8cc : 0xff007665),
        primaryContainer: Color(dark ? 0xff133e39 : 0xffdcf6ef),
        surface: Color(dark ? 0xff191e24 : 0xffffffff),
        surfaceContainerLow: Color(dark ? 0xff14191e : 0xfff5f7f9),
        surfaceContainer: Color(dark ? 0xff252d34 : 0xffeef1f4),
        outlineVariant: Color(dark ? 0xff313a43 : 0xffe0e5e9),
        onSurface: Color(dark ? 0xffe9eef2 : 0xff18252e),
        onSurfaceVariant: Color(dark ? 0xffa4b3bd : 0xff5d6c78),
      );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: NoSplash.splashFactory,
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 450),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(7)),
      enabledBorder: OutlineInputBorder(
        borderSide: BorderSide(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(7),
      ),
    ),
    iconTheme: IconThemeData(size: 18, color: scheme.onSurfaceVariant),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: scheme.onSurfaceVariant,
        minimumSize: const Size.square(32),
        iconSize: 18,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.all(6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
  );
}

/// Compact segmented controls shared by the toolbar and the inspector.
class Segments extends StatelessWidget {
  const Segments(this.names, this.index, this.onChanged, {super.key});
  final List<String> names;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, name) in names.indexed)
            Semantics(
              selected: i == index,
              button: true,
              child: Material(
                borderRadius: BorderRadius.circular(6),
                color: i == index ? colors.surface : Colors.transparent,
                elevation: i == index ? 1 : 0,
                shadowColor: const Color(0x44182932),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => onChanged(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 6,
                    ),
                    child: Text(
                      name,
                      style: TextStyle(
                        color: i == index
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                        fontWeight: i == index
                            ? FontWeight.w600
                            : FontWeight.w500,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
