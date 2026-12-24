import 'package:flutter/widgets.dart';

import 'preview_entry.dart';

enum PreviewMode { selected, all }

final class PreviewController extends ChangeNotifier {
  PreviewController(List<PreviewEntry> entries) {
    updateEntries(entries);
  }

  List<PreviewEntry> _entries = const [];
  List<PreviewEntry> _filtered = const [];
  PreviewEntry? _selected;
  String _query = '';
  PreviewMode _mode = PreviewMode.selected;

  List<PreviewEntry> get entries => _entries;
  List<PreviewEntry> get filteredEntries => _filtered;
  PreviewEntry? get selected => _selected;
  PreviewMode get mode => _mode;
  String get query => _query;

  final _brightness = <String, Brightness>{};
  final _sizes = <String, Size>{};
  final _scales = <String, double>{};
  final _resets = <String, int>{};

  Brightness? brightnessFor(PreviewEntry entry) => _brightness[entry.id];
  Size? sizeFor(PreviewEntry entry) => _sizes[entry.id];
  double? scaleFor(PreviewEntry entry) => _scales[entry.id];
  int revisionOf(PreviewEntry entry) => _resets[entry.id] ?? 0;

  static Map<String, Map<String, List<PreviewEntry>>> groupEntries(
    List<PreviewEntry> entries,
  ) {
    final grouped = <String, Map<String, List<PreviewEntry>>>{};
    for (final entry in entries) {
      final files = grouped.putIfAbsent(entry.group, () => {});
      files.putIfAbsent(entry.path, () => []).add(entry);
    }
    return grouped;
  }

  void updateEntries(List<PreviewEntry> entries) {
    // Keep tree and canvas in the same reading order.
    final grouped = groupEntries(entries);
    _entries = List.unmodifiable(
      grouped.values.expand((files) => files.values.expand((items) => items)),
    );
    final ids = _entries.map((e) => e.id).toSet();
    for (final map in [_brightness, _sizes, _scales, _resets]) {
      map.removeWhere((id, _) => !ids.contains(id));
    }
    _filter();
  }

  void _filter() {
    final previous = _selected;
    final index = previous == null ? 0 : _filtered.indexOf(previous);
    _filtered = _query.isEmpty
        ? _entries
        : List.unmodifiable(
            _entries.where(
              (e) => '${e.group} ${e.title} ${e.path} ${e.symbol}'
                  .toLowerCase()
                  .contains(_query),
            ),
          );
    _selected =
        _filtered.where((e) => e.id == previous?.id).firstOrNull ??
        (_filtered.isEmpty
            ? null
            : _filtered[index.clamp(0, _filtered.length - 1)]);
    notifyListeners();
  }

  void search(String query) {
    _query = query.trim().toLowerCase();
    _filter();
  }

  void select(String id) {
    final match = _filtered.where((e) => e.id == id).firstOrNull;
    if (match == null || match == _selected) return;
    _selected = match;
    notifyListeners();
  }

  void setMode(PreviewMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
  }

  void _set<T>(Map<String, T> map, T? value) {
    final id = _selected?.id;
    if (id == null) return;
    if (value == null) {
      map.remove(id);
    } else {
      map[id] = value;
    }
    notifyListeners();
  }

  void setBrightness(Brightness? brightness) => _set(_brightness, brightness);
  void setSize(Size? size) => _set(_sizes, size);
  void setTextScale(double? scale) => _set(_scales, scale);

  void resetWidget() {
    final entry = _selected;
    if (entry != null) _set(_resets, revisionOf(entry) + 1);
  }

  void resetOverrides() {
    final id = _selected?.id;
    _brightness.remove(id);
    _sizes.remove(id);
    _scales.remove(id);
    notifyListeners();
  }
}
