import 'package:flutter/widgets.dart';

import 'package:butlery/models/recipe/recipe_ingredient.dart';

/// A row in the sectioned ingredient editor. The ingredient LINE values live
/// in the shared ingredients [FormFieldsManager] (also used by instructions
/// and tags); this sidecar tracks only WHERE component headings sit in the
/// visible order and their labels. The Nth [LineRow] in [rows] corresponds to
/// the Nth value in that manager.
sealed class IngredientRow {
  const IngredientRow();
}

/// A component heading ("Deg", "Fyllning"). [id] is stable for the lifetime of
/// the row so its ValueKey and [TextEditingController] survive reorders (a
/// controller detach mid-drag would drop the user's keystrokes).
class HeadingRow extends IngredientRow {
  final String id;
  const HeadingRow(this.id);
}

/// A placeholder for "the next ingredient line" — its text and controller are
/// owned by the ingredients FormFieldsManager, matched by order.
///
/// [unread] marks a line an import could not read, [struck] one that looks
/// crossed out on the photo. The flags live on the row (not on the text
/// controller) because rows move with reorder and removal while controllers are
/// rebuilt by the line manager.
class LineRow extends IngredientRow {
  final bool unread;
  final bool struck;
  const LineRow({this.unread = false, this.struck = false});
}

/// Owns the ordered heading/line row list and the heading text controllers for
/// the recipe form's sectioned ingredient editor, and the same for its steps
/// (BUT-2518: step headings follow the ingredient headings' rules).
///
/// Design note: sections are POSITIONAL — a line belongs to the nearest
/// heading above it. There is no per-line section field in the form; the
/// single derivation point is [sectionsForValues], called once at save. This
/// keeps the form's line storage (FormFieldsManager) unaware of sections.
class IngredientSectionState {
  final List<IngredientRow> _rows = [];
  final Map<String, TextEditingController> _headingControllers = {};
  int _headingCounter = 0;

  /// Product caps (PM): a recipe can't sprout unlimited headings, and a
  /// heading label is a short group name, not a sentence.
  static const int maxHeadings = 20;
  static const int maxHeadingLength = 60;

  List<IngredientRow> get rows => List.unmodifiable(_rows);

  int get headingCount => _rows.whereType<HeadingRow>().length;

  bool get canAddHeading => headingCount < maxHeadings;

  /// The controller backing heading [id]. Created lazily so seeding can set an
  /// initial label. Callers must not dispose it directly — [dispose] owns them.
  TextEditingController headingController(String id) =>
      _headingControllers.putIfAbsent(id, TextEditingController.new);

  /// Rebuilds the row list from a recipe's [structured] entries (index-aligned
  /// with the form's [lineCount] line values, which usually includes one
  /// trailing empty auto-add line). A heading row is inserted whenever the
  /// section changes between consecutive lines; contiguous same-section runs
  /// share one heading. Lines beyond [structured] (the trailing empty) become
  /// bare line rows under whatever heading preceded them.
  void seedFromStructured(List<RecipeIngredient> structured, int lineCount) =>
      seedFromSections([for (final e in structured) e.section], lineCount);

  /// [seedFromStructured] for lines whose headings are given directly, one per
  /// line (a step's heading in `RecipeCore.instructionSections`).
  void seedFromSections(List<String?> sections, int lineCount) {
    _clearControllers();
    _rows.clear();

    Object? current = _noSection;
    for (var i = 0; i < lineCount; i++) {
      final section = i < sections.length
          ? RecipeIngredient.normalizeSection(sections[i])
          : null;
      if (section != null && section != current) {
        final id = _newHeadingId();
        _headingControllers[id] = TextEditingController(text: section);
        _rows.add(HeadingRow(id));
      }
      // A null section after a real one resets the group so a later heading
      // re-emits; it does not itself add a heading row.
      if (section != current) current = section;
      _rows.add(const LineRow());
    }
    // A recipe with no lines still shows one line slot (matches the form's
    // "always one empty field" contract).
    if (_rows.whereType<LineRow>().isEmpty) _rows.add(const LineRow());
  }

  /// Number of lines still marked unread.
  int get unreadLineCount =>
      _rows.whereType<LineRow>().where((r) => r.unread).length;

  /// Marks the [lineIndex]-th line as unread. No-op when out of range.
  void markLineUnread(int lineIndex) => _mark(lineIndex, unread: true);

  /// Marks the [lineIndex]-th line as crossed out. No-op when out of range.
  void markLineStruck(int lineIndex) => _mark(lineIndex, struck: true);

  /// Clears every mark on the [lineIndex]-th line. Returns whether it changed.
  bool clearLineMarks(int lineIndex) =>
      _mark(lineIndex, unread: false, struck: false);

  bool _mark(int lineIndex, {bool? unread, bool? struck}) {
    final rowIndex = _rowIndexForLine(lineIndex);
    if (rowIndex == null) return false;
    final row = _rows[rowIndex] as LineRow;
    final marked = LineRow(
      unread: unread ?? row.unread,
      struck: struck ?? row.struck,
    );
    if (marked.unread == row.unread && marked.struck == row.struck) {
      return false;
    }
    _rows[rowIndex] = marked;
    return true;
  }

  /// Appends a heading at the end (after the last line). No-op past the cap.
  /// Returns the new heading id, or null if capped.
  String? addHeading() {
    if (!canAddHeading) return null;
    final id = _newHeadingId();
    _headingControllers[id] = TextEditingController();
    _rows.add(HeadingRow(id));
    return id;
  }

  /// Removes heading [id]; its lines fall under the previous heading (or become
  /// ungrouped). Immediate, no confirmation (accepted degradation — a heading
  /// carries no data of its own beyond its label).
  void removeHeading(String id) {
    _rows.removeWhere((r) => r is HeadingRow && r.id == id);
    _headingControllers.remove(id)?.dispose();
  }

  /// Heading ids in row order.
  List<String> get headingIds => [
    for (final r in _rows)
      if (r is HeadingRow) r.id,
  ];

  bool hasHeading(String id) => _headingRow(id) >= 0;

  /// The id of the heading at row [rowIndex], or null for a line or the end.
  String? headingIdAtRow(int rowIndex) {
    if (rowIndex < 0 || rowIndex >= _rows.length) return null;
    final row = _rows[rowIndex];
    return row is HeadingRow ? row.id : null;
  }

  /// Whether the row at [rowIndex] is a line (false past the end).
  bool isLineAt(int rowIndex) =>
      rowIndex >= 0 && rowIndex < _rows.length && _rows[rowIndex] is LineRow;

  /// Flat index of the first line at or after row [rowIndex].
  int lineIndexAtRow(int rowIndex) =>
      _lineIndexOfRow(rowIndex.clamp(0, _rows.length));

  /// The row just past heading [id]'s section: the next heading, or the end.
  /// -1 when there is no such heading.
  int sectionEndRow(String id) {
    final start = _headingRow(id);
    if (start < 0) return -1;
    var end = start + 1;
    while (end < _rows.length && _rows[end] is LineRow) {
      end++;
    }
    return end;
  }

  /// The flat line range under heading [id] (its lines up to the next
  /// heading), or null when there is no such heading.
  ({int start, int count})? linesUnder(String id) {
    final start = _headingRow(id);
    if (start < 0) return null;
    return (
      start: _lineIndexOfRow(start),
      count: sectionEndRow(id) - start - 1,
    );
  }

  /// Inserts a heading labelled [label] at row [rowIndex], followed by
  /// [lineCount] lines, and returns its id. The caller inserts the matching
  /// values at [lineIndexAtRow] of the same row and checks the heading cap.
  String insertSection(int rowIndex, String label, int lineCount) {
    final id = _newHeadingId();
    _headingControllers[id] = TextEditingController(text: label);
    _rows.insertAll(rowIndex.clamp(0, _rows.length), [
      HeadingRow(id),
      for (var i = 0; i < lineCount; i++) const LineRow(),
    ]);
    return id;
  }

  /// Removes heading [id] together with its lines and returns the flat range
  /// of the removed lines. The caller removes the same values.
  ({int start, int count})? removeSection(String id) {
    final range = linesUnder(id);
    if (range == null) return null;
    final start = _headingRow(id);
    _rows.removeRange(start, start + 1 + range.count);
    _headingControllers.remove(id)?.dispose();
    return range;
  }

  /// Replaces the lines under heading [id] with [count] new ones and returns
  /// the flat range they replaced.
  ({int start, int count})? resizeSection(String id, int count) {
    final range = linesUnder(id);
    if (range == null) return null;
    final first = _headingRow(id) + 1;
    _rows.replaceRange(first, first + range.count, [
      for (var i = 0; i < count; i++) const LineRow(),
    ]);
    return range;
  }

  int _headingRow(String id) =>
      _rows.indexWhere((r) => r is HeadingRow && r.id == id);

  /// Keeps the row list in sync when the FormFieldsManager appends a line
  /// (auto-add on typing). The new line always lands at the end.
  void onLineAppended() => _rows.add(const LineRow());

  /// Keeps the row list in sync when a line is inserted right after line
  /// [lineIndex] (undoing a step merge): the new line joins that line's group.
  void onLineInsertedAfter(int lineIndex) {
    final rowIndex = _rowIndexForLine(lineIndex);
    if (rowIndex == null) return;
    _rows.insert(rowIndex + 1, const LineRow());
  }

  /// The heading each line sits under, in line order, blank lines included.
  List<String?> sectionsForLines() {
    final sections = <String?>[];
    String? current;
    for (final row in _rows) {
      if (row is HeadingRow) {
        current = RecipeIngredient.normalizeSection(
          _headingControllers[row.id]?.text,
        );
      } else {
        sections.add(current);
      }
    }
    return sections;
  }

  /// Keeps the row list in sync when the FormFieldsManager removes the line at
  /// flat index [lineIndex]. Removes that line's row marker; a heading left
  /// with no following lines is harmless (produces nothing at save).
  void onLineRemoved(int lineIndex) {
    final rowIndex = _rowIndexForLine(lineIndex);
    if (rowIndex != null) _rows.removeAt(rowIndex);
    // Keep at least one line slot, mirroring seedFromStructured. The UI already
    // blocks removing the last line (the delete button is hidden at length <= 1)
    // and the FormFieldsManager does NOT self-heal an empty list — so this is
    // the sole guard that keeps the sidecar non-empty for any non-UI caller.
    if (_rows.whereType<LineRow>().isEmpty) _rows.add(const LineRow());
  }

  /// Moves the row at [fromRow] to [toRow] (ReorderableListView semantics: when
  /// dragging down, [toRow] is the index AFTER removal). Returns the equivalent
  /// (fromLine, toLine) move to apply to the FormFieldsManager when a LINE was
  /// dragged, or null when a heading was dragged (no line move needed).
  ({int from, int to})? moveRow(int fromRow, int toRow) {
    var adjustedTo = toRow;
    if (adjustedTo > fromRow) adjustedTo--;
    return _moveRowFinal(fromRow, adjustedTo);
  }

  /// The WCAG non-drag reassignment (criterion 12): moves the line whose row is
  /// [fromRow] under heading [headingId] — placed immediately after that
  /// heading — or to the ungrouped top when [headingId] is null. Returns the
  /// equivalent flat line move, or null if nothing moved. Drag-only would be
  /// inaccessible, so this backs a "Flytta till rubrik" menu action.
  ({int from, int to})? moveLineToSection(int fromRow, String? headingId) {
    if (fromRow < 0 || fromRow >= _rows.length || _rows[fromRow] is! LineRow) {
      return null;
    }
    final int finalTo;
    if (headingId == null) {
      finalTo = 0; // ungroup → before every heading
    } else {
      final headingRow = _rows.indexWhere(
        (r) => r is HeadingRow && r.id == headingId,
      );
      if (headingRow < 0) return null;
      // After removing fromRow, a heading above it shifts down by one.
      finalTo = fromRow > headingRow ? headingRow + 1 : headingRow;
    }
    return _moveRowFinal(fromRow, finalTo);
  }

  /// Moves the row at [fromRow] to the FINAL index [toRow] (post-removal, no
  /// ReorderableListView adjustment). Returns the equivalent flat line move, or
  /// null for a heading move / a same-line-index move (section-only change).
  ({int from, int to})? _moveRowFinal(int fromRow, int toRow) {
    if (fromRow < 0 || fromRow >= _rows.length) return null;
    if (toRow < 0 || toRow >= _rows.length) return null;
    if (toRow == fromRow) return null;

    final moved = _rows[fromRow];
    // Line index BEFORE the move = number of line rows strictly before it.
    final fromLine = moved is LineRow ? _lineIndexOfRow(fromRow) : -1;

    _rows.removeAt(fromRow);
    _rows.insert(toRow, moved);

    if (moved is! LineRow) return null;
    final toLine = _lineIndexOfRow(toRow);
    if (fromLine == toLine) return null;
    return (from: fromLine, to: toLine);
  }

  /// The single section-derivation point, called once at save. Walks the rows
  /// in order tracking the current heading label, and for every NON-EMPTY line
  /// value (in flat order) records that heading. The result is index-aligned
  /// with the caller's filtered non-empty values — the same filter
  /// `RecipeFormState.createRecipe` applies — so sections and values stay in
  /// lockstep. Blank heading labels normalize to null (no phantom group).
  List<String?> sectionsForValues(List<String> values) {
    final perLine = sectionsForLines();
    return [
      // Only count values that survive createRecipe's non-empty filter.
      for (var i = 0; i < perLine.length && i < values.length; i++)
        if (values[i].trim().isNotEmpty) perLine[i],
    ];
  }

  void dispose() {
    _clearControllers();
    _rows.clear();
  }

  // --- internals ---

  static const Object _noSection = Object();

  String _newHeadingId() => 'hdr_${_headingCounter++}';

  void _clearControllers() {
    for (final c in _headingControllers.values) {
      c.dispose();
    }
    _headingControllers.clear();
  }

  /// Flat line index of the line row at [rowIndex] = count of line rows before
  /// it. Assumes _rows[rowIndex] is a LineRow.
  int _lineIndexOfRow(int rowIndex) {
    var count = 0;
    for (var i = 0; i < rowIndex; i++) {
      if (_rows[i] is LineRow) count++;
    }
    return count;
  }

  /// Row index of the [lineIndex]-th line row, or null if out of range.
  int? _rowIndexForLine(int lineIndex) {
    var count = 0;
    for (var i = 0; i < _rows.length; i++) {
      if (_rows[i] is LineRow) {
        if (count == lineIndex) return i;
        count++;
      }
    }
    return null;
  }
}
