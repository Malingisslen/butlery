import 'package:flutter/foundation.dart';

/// Multi-select state for a list's bulk operations: long-press to enter, tap to
/// toggle, leave when the last tick is taken off.
mixin SelectionModeMixin on ChangeNotifier {
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};

  bool get isSelectionMode => _isSelectionMode;
  Set<String> get selectedIds => Set.unmodifiable(_selectedIds);
  int get selectedCount => _selectedIds.length;
  bool isSelected(String id) => _selectedIds.contains(id);

  void enterSelectionMode(String firstId) {
    _isSelectionMode = true;
    _selectedIds.add(firstId);
    notifyListeners();
  }

  void toggleSelection(String id) {
    if (_selectedIds.contains(id)) {
      _selectedIds.remove(id);
      if (_selectedIds.isEmpty) _isSelectionMode = false;
    } else {
      _selectedIds.add(id);
    }
    notifyListeners();
  }

  void selectAll(Iterable<String> visibleIds) {
    _selectedIds.addAll(visibleIds);
    if (_selectedIds.isNotEmpty) _isSelectionMode = true;
    notifyListeners();
  }

  void clearSelection() {
    _selectedIds.clear();
    _isSelectionMode = false;
    notifyListeners();
  }

  /// "Välj" in the top bar: selection mode with nothing selected yet
  /// (B-46). The actions that need a selection stay
  /// off, their names readable, until something is ticked
  void startSelection() {
    _isSelectionMode = true;
    notifyListeners();
  }

  /// The "Markera alla" toggle's second half: untick everything and stay in
  /// selection mode. Only the user leaves the mode
  /// this is not the last tick being taken off a
  /// row.
  void deselectAll() {
    _selectedIds.clear();
    notifyListeners();
  }

  /// Ticks without entering selection mode, for the list that has always done so.
  @protected
  void tickAll(Iterable<String> ids) {
    _selectedIds.addAll(ids);
    notifyListeners();
  }
}
