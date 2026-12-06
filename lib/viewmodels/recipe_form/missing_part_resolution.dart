import 'package:butlery/core/form/form_fields_manager.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/page_reference_classifier.dart';
import 'package:butlery/services/import/parsers/unread_line_detector.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';
import 'package:butlery/viewmodels/recipe_form/embedded_part_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';

typedef InsertAtTop =
    ({
      PartEditFailure? failure,
      String label,
      String? ingredientId,
      String? stepId,
    })
    Function(
      String title,
      List<String> lines,
      List<String> stepLines,
      String dishHeading,
    );

/// The missing parts of the dish in the recipe form, and the ways the user
/// resolves one (BUT-2518/2519 del 5): bake a recipe in, buy it ready, write
/// it in, or photograph its page. Saying no, or "Senare", leaves the part missing, so the
/// dish keeps reading "ej kontrollerat".
class MissingParts {
  MissingParts({
    required this.ingredients,
    required this.ingredientSections,
    required this.steps,
    required this.stepSections,
    required InsertAtTop insertAtTop,
  }) : _insertAtTop = insertAtTop;

  final FormFieldsManager ingredients;
  final IngredientSectionState ingredientSections;
  final FormFieldsManager steps;
  final IngredientSectionState stepSections;
  final InsertAtTop _insertAtTop;

  List<EmbeddedPart> _parts = const [];

  /// Parts the user chose to write in or photograph, by the heading added
  /// for each.
  final Map<EmbeddedPart, String> _typed = {};

  /// The step heading added beside each of those headings.
  final Map<EmbeddedPart, String?> _typedSteps = {};

  /// The row [buyReady] added for a part no row named, so Ångra can take it
  /// out again.
  final Map<EmbeddedPart, ({int index, String text})> _added = {};

  void load(List<EmbeddedPart> parts) {
    _parts = List.unmodifiable(parts);
    _typed.clear();
    _typedSteps.clear();
    _added.clear();
  }

  /// The parts the user typed in or photographed that now hold a row, as
  /// they read right now. A save turns each into a plain heading, so ask
  /// before saving.
  List<TypedPartDraft> typedDrafts() {
    final drafts = <TypedPartDraft>[];
    for (final part in _parts) {
      if (!isFilledIn(part)) continue;
      final id = _typed[part]!;
      final stepId = _typedSteps[part];
      drafts.add(
        TypedPartDraft(
          heading: ingredientSections.headingController(id).text.trim(),
          ingredientLines: _rowsUnder(ingredientSections, ingredients, id),
          stepLines: stepId == null
              ? const []
              : _rowsUnder(stepSections, steps, stepId),
        ),
      );
    }
    return drafts;
  }

  static List<String> _rowsUnder(
    IngredientSectionState sections,
    FormFieldsManager rows,
    String headingId,
  ) {
    final range = sections.linesUnder(headingId);
    if (range == null) return const [];
    return [
      for (final v in rows.values.sublist(
        range.start,
        range.start + range.count,
      ))
        if (v.trim().isNotEmpty) v.trim(),
    ];
  }

  /// The parts still waiting to be put in, each one band in the editor. A
  /// save writes exactly these: a written-in part with a filled row is a
  /// plain heading and no longer a part.
  List<EmbeddedPart> get waiting => [
    for (final p in _parts)
      if (!isFilledIn(p)) p,
  ];

  /// Whether [part] got a heading through [writeIn] or [photographed].
  bool isWritingIn(EmbeddedPart part) => _typed.containsKey(part);

  /// Whether at least one ingredient row is filled under the heading
  /// [writeIn] or [photographed] added for [part], and the heading still has
  /// a name. Until then it stays missing.
  bool isFilledIn(EmbeddedPart part) {
    final id = _typed[part];
    final range = id == null ? null : ingredientSections.linesUnder(id);
    if (range == null) return false;
    if (ingredientSections.headingController(id!).text.trim().isEmpty) {
      return false;
    }
    return ingredients.values
        .sublist(range.start, range.start + range.count)
        .any((v) => v.trim().isNotEmpty);
  }

  /// "Jag köper den färdig": the part goes and the row that named it stays
  /// as an ordinary ingredient. When no row names it (the reference was a
  /// step, or the whole row was the reference), a row with the part's name
  /// goes in after the last filled row, so the dish never ends up with
  /// neither. Returns false when [part] is not waiting.
  bool buyReady(EmbeddedPartFormState parts, EmbeddedPart part) {
    if (!_parts.any((p) => identical(p, part))) return false;
    final named = _namingRows(parts, part).isNotEmpty;
    _drop(part);
    if (!named) _addRow(part);
    return true;
  }

  /// Ångra after [buyReady]: the part comes back, and a row [buyReady]
  /// added goes again.
  void restore(EmbeddedPart part) {
    if (_parts.any((p) => identical(p, part))) return;
    _parts = List.unmodifiable([..._parts, part]);
    final added = _added.remove(part);
    if (added == null) return;
    final values = ingredients.values;
    var row = added.index;
    if (row >= values.length || values[row] != added.text) {
      final same = [
        for (var i = 0; i < values.length; i++)
          if (values[i] == added.text) i,
      ];
      if (same.length != 1) return;
      row = same.single;
    }
    _removeRow(row);
  }

  void _drop(EmbeddedPart part) {
    _parts = List.unmodifiable([
      for (final p in _parts)
        if (!identical(p, part)) p,
    ]);
    _typed.remove(part);
    _typedSteps.remove(part);
  }

  void _addRow(EmbeddedPart part) {
    final text = part.heading.trim();
    final values = ingredients.values;
    final last = values.lastIndexWhere((v) => v.trim().isNotEmpty);
    if (last < 0 && values.isNotEmpty) {
      ingredients.updateValue(0, text);
      _added[part] = (index: 0, text: text);
      return;
    }
    if (last < 0) {
      ingredients.add(text);
      ingredientSections.onLineAppended();
    } else {
      ingredients.replaceRange(last + 1, 0, [text]);
      ingredientSections.onLineInsertedAfter(last);
    }
    _added[part] = (index: last + 1, text: text);
  }

  void _removeRow(int row) {
    ingredients.removeAt(row);
    ingredientSections.onLineRemoved(row);
  }

  /// "Skriv in själv": an empty section named after the part, first after
  /// the baked-in parts. The part stays missing until a row is filled in.
  PartEditFailure? writeIn(EmbeddedPart part, {required String dishHeading}) {
    final existing = _typed[part];
    if (existing != null && ingredientSections.hasHeading(existing)) {
      return null;
    }
    final inserted = _insertAtTop(
      part.heading,
      const ['', ''],
      const [''],
      dishHeading,
    );
    if (inserted.failure != null) return inserted.failure;
    _typed[part] = inserted.ingredientId!;
    _typedSteps[part] = inserted.stepId;
    return null;
  }

  /// "Fota sidan": the photographed [recipe]'s rows and steps go in under a
  /// heading named after [part], where [writeIn] puts one, and the row that
  /// named the part goes as on [bakeIn]. The heading is a written-in one, so
  /// the part counts as put in only while a row under it is filled: a page
  /// with steps and no ingredients gets two empty rows, keeps the row that
  /// named the part, and leaves the part missing. Nothing changes on failure.
  PartEditFailure? photographed(
    EmbeddedPartFormState parts,
    EmbeddedPart part,
    Recipe recipe, {
    required String dishHeading,
  }) {
    if (!_parts.any((p) => identical(p, part)) || isFilledIn(part)) {
      return PartEditFailure.notFound;
    }
    if (recipe.hasMissingParts) return PartEditFailure.sourceHasMissingPart;
    if (recipe.ingredients.any(UnreadLineDetector.isUnread)) {
      return PartEditFailure.sourceHasUnreadLine;
    }
    final lines = EmbeddedPartBaker.ingredientLines(recipe, scale: 1);
    final inserted = _insertAtTop(
      part.heading,
      lines.isEmpty ? const ['', ''] : lines,
      EmbeddedPartBaker.sourceSteps(recipe),
      dishHeading,
    );
    if (inserted.failure != null) return inserted.failure;
    final earlier = _typed[part];
    final earlierSteps = _typedSteps[part];
    _typed[part] = inserted.ingredientId!;
    _typedSteps[part] = inserted.stepId;
    _dropBlankSection(
      earlier,
      earlierSteps,
      into: inserted.ingredientId!,
      intoSteps: inserted.stepId,
    );
    if (lines.isEmpty) return null;
    final row = _replacedRow(parts, part);
    if (row != null) _removeRow(row);
    return null;
  }

  /// Takes out the section an earlier [writeIn] added for the part when
  /// nothing was typed in it, and gives its name to the section that
  /// replaces it, so the part keeps one heading. A section with text in it
  /// stays as a plain heading.
  void _dropBlankSection(
    String? id,
    String? stepId, {
    required String into,
    String? intoSteps,
  }) {
    if (id == null || !ingredientSections.hasHeading(id)) return;
    final hasSteps = stepId != null && stepSections.hasHeading(stepId);
    if (_rowsUnder(ingredientSections, ingredients, id).isNotEmpty ||
        (hasSteps && _rowsUnder(stepSections, steps, stepId).isNotEmpty)) {
      return;
    }
    final names = [
      ingredientSections.headingController(id).text.trim(),
      if (hasSteps) stepSections.headingController(stepId).text.trim(),
    ].where((n) => n.isNotEmpty);
    final name = names.isEmpty ? null : names.first;
    _removeSection(ingredientSections, ingredients, id);
    if (hasSteps) _removeSection(stepSections, steps, stepId);
    if (name == null) return;
    ingredientSections.headingController(into).text = name;
    if (intoSteps != null) {
      stepSections.headingController(intoSteps).text = name;
    }
  }

  static void _removeSection(
    IngredientSectionState sections,
    FormFieldsManager rows,
    String id,
  ) {
    final range = sections.removeSection(id);
    if (range != null) rows.replaceRange(range.start, range.count, const []);
  }

  /// Bakes [original] in for [part] and takes away the row that named it, so
  /// the shopping list does not count it twice, when that row holds nothing
  /// else ([replacedLine]). Nothing changes on failure.
  PartEditFailure? bakeIn(
    EmbeddedPartFormState parts,
    EmbeddedPart part,
    Recipe original, {
    required double scale,
    required Set<int> excluded,
    required String dishHeading,
  }) {
    final failure = parts.bakeIn(
      original,
      scale: scale,
      excluded: excluded,
      dishHeading: dishHeading,
    );
    if (failure != null) return failure;
    // Before _drop, which forgets a written-in section for the part.
    final row = _replacedRow(parts, part);
    _drop(part);
    if (row != null) _removeRow(row);
    return null;
  }

  /// The one ingredient row that names [part] as a whole word ("1 sats
  /// vaniljkräm", never "rostad lök" for "Ost"), found by its text and never
  /// by position, outside the baked-in parts' sections. Two such rows give
  /// none: a row left in is counted twice on the shopping list, a wrong row
  /// taken out is an ingredient lost.
  int? referringRow(EmbeddedPartFormState parts, EmbeddedPart part) {
    final rows = _namingRows(parts, part);
    return rows.length == 1 ? rows.single : null;
  }

  List<int> _namingRows(EmbeddedPartFormState parts, EmbeddedPart part) {
    final name = part.heading.trim();
    if (name.isEmpty) return const [];
    final word = _wholeWord(name);
    final inParts = <int>{
      for (final id in ingredientSections.headingIds)
        if (parts.partAt(id) != null || _typed.containsValue(id))
          if (ingredientSections.linesUnder(id) case final r?)
            for (var i = r.start; i < r.start + r.count; i++) i,
    };
    final values = ingredients.values;
    return [
      for (var i = 0; i < values.length; i++)
        if (!inParts.contains(i) && word.hasMatch(values[i])) i,
    ];
  }

  /// The text of [referringRow].
  String? referringLine(EmbeddedPartFormState parts, EmbeddedPart part) {
    final row = referringRow(parts, part);
    return row == null ? null : ingredients.values[row].trim();
  }

  /// The text of the row [bakeIn] takes out, for the sheet's note: the
  /// [referringRow] when it holds only an amount and the part's name
  /// ("1 sats vaniljkräm"). A row that holds more stays.
  String? replacedLine(EmbeddedPartFormState parts, EmbeddedPart part) {
    final row = _replacedRow(parts, part);
    return row == null ? null : ingredients.values[row].trim();
  }

  int? _replacedRow(EmbeddedPartFormState parts, EmbeddedPart part) {
    final row = referringRow(parts, part);
    if (row == null) return null;
    final rest = ingredients.values[row]
        .replaceAll(_wholeWord(part.heading.trim()), ' ')
        .trim()
        .replaceFirst(PageReferenceClassifier.leadingAmount, '')
        .replaceAll(RegExp(r'[\s,.;:!?()"–-]'), '');
    return rest.isEmpty ? row : null;
  }

  static RegExp _wholeWord(String text) {
    const l = PageReferenceClassifier.letters;
    return RegExp(
      '(?<![$l])${RegExp.escape(text)}(?![$l])',
      caseSensitive: false,
    );
  }

  static final _leaveOut = RegExp(
    r'(?<![A-Za-zåäöÅÄÖ])(?:uteslut|utan|hoppa\s+över)\s+([^.;:!?()]+)',
    caseSensitive: false,
  );

  /// "uteslut selleri, vitlök och timjan" in [texts] picks the rows of
  /// [original] that name those foods, so the bake-in sheet starts with them
  /// left out. Returns the row indexes and the phrase that decided them.
  static ({Set<int> excluded, String? phrase}) leftOut(
    Recipe original,
    Iterable<String> texts,
  ) {
    final lines = original.core.ingredients;
    final excluded = <int>{};
    String? phrase;
    for (final text in texts) {
      for (final m in _leaveOut.allMatches(text)) {
        final foods = m[1]!
            .split(RegExp(r',|\s+och\s+|\s+samt\s+', caseSensitive: false))
            .map((f) => f.trim())
            .where((f) => f.length >= 3)
            .map(_wholeWord)
            .toList();
        var hit = false;
        for (var i = 0; i < lines.length; i++) {
          if (foods.any((food) => food.hasMatch(lines[i]))) {
            excluded.add(i);
            hit = true;
          }
        }
        if (hit) phrase ??= m[0]!.trim();
      }
    }
    return (excluded: excluded, phrase: phrase);
  }
}

/// What the user typed in for a missing part: enough to save it as a recipe
/// of its own.
class TypedPartDraft {
  const TypedPartDraft({
    required this.heading,
    required this.ingredientLines,
    required this.stepLines,
  });

  final String heading;
  final List<String> ingredientLines;
  final List<String> stepLines;
}
