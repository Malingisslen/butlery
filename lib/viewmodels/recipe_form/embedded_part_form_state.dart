import 'package:butlery/core/form/form_fields_manager.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/embedded_part_baker.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/viewmodels/recipe_form/missing_part_resolution.dart';

/// Why a part could not be baked in or changed. Nothing in the form changed.
enum PartEditFailure {
  /// No ingredient row was left ticked.
  nothingSelected,

  /// The ingredients or steps would pass [IngredientSectionState.maxHeadings].
  headingCap,

  /// The ingredients or steps would pass the form's line cap.
  lineCap,

  /// The part is no longer in the form.
  notFound,

  /// The original itself waits on a missing part, so its rows would read as
  /// checked in the dish.
  sourceHasMissingPart,

  /// The photographed page has an ingredient row the reader could not read,
  /// so the part would count as put in without all of its rows.
  sourceHasUnreadLine,
}

class _Bound {
  _Bound(this.part, this.stepHeadingId);
  EmbeddedPart part;
  String? stepHeadingId;
}

/// The baked-in parts of the dish in the recipe form (BUT-2518/2519 del 4).
///
/// The form's sections are positional, so a part is tied to its heading ROW
/// (by id), not to the heading's text: renaming the heading keeps the part,
/// removing the heading forgets it. A missing part has no rows in the dish
/// and is never tied to a row here; [missing] holds it until the user
/// resolves it, so only an explicit choice can drop its "ej kontrollerat".
class EmbeddedPartFormState {
  EmbeddedPartFormState({
    required this.ingredients,
    required this.steps,
    required this.ingredientSections,
    required this.stepSections,
    required this.maxIngredients,
    required this.maxSteps,
  });

  final FormFieldsManager ingredients;
  final FormFieldsManager steps;
  final IngredientSectionState ingredientSections;
  final IngredientSectionState stepSections;
  final int maxIngredients;
  final int maxSteps;

  final Map<String, _Bound> _bound = {};
  List<EmbeddedPart> _unbound = const [];

  /// The parts still waiting to be put in, and how each is being resolved.
  late final MissingParts missing = MissingParts(
    ingredients: ingredients,
    ingredientSections: ingredientSections,
    steps: steps,
    stepSections: stepSections,
    insertAtTop: (title, lines, stepLines, dishHeading) =>
        _insertAtTop(title, lines, stepLines, dishHeading),
  );

  /// Ties [parts] to the headings the form was just seeded with. Call after
  /// every reseed of the two section lists.
  void load(List<EmbeddedPart>? parts) {
    _bound.clear();
    final unbound = <EmbeddedPart>[];
    final usedIngredient = <String>{};
    final usedStep = <String>{};
    final waiting = <EmbeddedPart>[];
    for (final part in parts ?? const <EmbeddedPart>[]) {
      if (part.isMissing) {
        waiting.add(part);
        continue;
      }
      final ingredientId = _headingWithLabel(
        ingredientSections,
        part.heading,
        usedIngredient,
      );
      if (ingredientId == null) {
        unbound.add(part);
        continue;
      }
      usedIngredient.add(ingredientId);
      final stepId = _headingWithLabel(stepSections, part.heading, usedStep);
      if (stepId != null) usedStep.add(stepId);
      _bound[ingredientId] = _Bound(part, stepId);
    }
    _unbound = unbound;
    missing.load(waiting);
  }

  /// The part whose ingredient heading is [headingId], if any.
  EmbeddedPart? partAt(String headingId) => _bound[headingId]?.part;

  /// The step heading tied to the part at ingredient heading [headingId].
  String? stepHeadingOf(String headingId) => _bound[headingId]?.stepHeadingId;

  /// The originals already baked into the dish.
  Set<String> get bakedSourceIds => {
    for (final p in [..._unbound, for (final b in _bound.values) b.part])
      if (p.sourceRecipeId != null) p.sourceRecipeId!,
  };

  /// The parts as a save would write them, without touching the form. A
  /// part whose heading was removed or emptied is gone; a written-in missing
  /// part is a plain heading.
  List<EmbeddedPart>? get current {
    final parts = <EmbeddedPart>[...missing.waiting, ..._unbound];
    for (final id in ingredientSections.headingIds) {
      final bound = _bound[id];
      if (bound == null) continue;
      final label = _label(ingredientSections, id);
      if (label != null) parts.add(bound.part.copyWith(heading: label));
    }
    return parts.isEmpty ? null : parts;
  }

  /// [current], after giving each part's step heading its ingredient
  /// heading's text, so a renamed part keeps one name in both lists.
  List<EmbeddedPart>? collectForSave() {
    for (final id in ingredientSections.headingIds) {
      final stepId = _bound[id]?.stepHeadingId;
      final label = _label(ingredientSections, id);
      if (stepId == null || label == null || !stepSections.hasHeading(stepId)) {
        continue;
      }
      final controller = stepSections.headingController(stepId);
      if (controller.text != label) controller.text = label;
    }
    return current;
  }

  /// Bakes [original] into the dish, first after any parts already at the
  /// top, under a heading with its name. Rows that stood ungrouped right
  /// after get a heading [dishHeading], or they would read as the part's.
  PartEditFailure? bakeIn(
    Recipe original, {
    required double scale,
    required String dishHeading,
    Set<int> excluded = const {},
  }) {
    if (original.hasMissingParts) return PartEditFailure.sourceHasMissingPart;
    final lines = EmbeddedPartBaker.ingredientLines(
      original,
      scale: scale,
      excluded: excluded,
    );
    if (lines.isEmpty) return PartEditFailure.nothingSelected;
    final stepLines = EmbeddedPartBaker.sourceSteps(original);
    final inserted = _insertAtTop(
      original.title,
      lines,
      stepLines,
      dishHeading,
    );
    if (inserted.failure != null) return inserted.failure;
    _bound[inserted.ingredientId!] = _Bound(
      EmbeddedPartBaker.partFor(
        original,
        heading: inserted.label,
        scale: scale,
      ),
      inserted.stepId,
    );
    return null;
  }

  /// Puts a section named [title] with [lines] and [stepLines] first after
  /// the parts already at the top of both lists, under a unique heading.
  ({
    PartEditFailure? failure,
    String label,
    String? ingredientId,
    String? stepId,
  })
  _insertAtTop(
    String title,
    List<String> lines,
    List<String> stepLines,
    String dishHeading,
  ) {
    final ingredientRow = _firstRowAfterParts(ingredientSections, false);
    final stepRow = _firstRowAfterParts(stepSections, true);
    final failure =
        _capFailure(
          ingredientSections,
          ingredients,
          ingredientRow,
          lines,
          maxIngredients,
        ) ??
        _capFailure(stepSections, steps, stepRow, stepLines, maxSteps);
    if (failure != null) {
      return (failure: failure, label: '', ingredientId: null, stepId: null);
    }
    final label = _uniqueLabel(_trim(title), {
      if (ingredientSections.isLineAt(ingredientRow) ||
          (stepLines.isNotEmpty && stepSections.isLineAt(stepRow)))
        _trim(dishHeading),
    });
    final ingredientId = _insertSection(
      ingredientSections,
      ingredients,
      ingredientRow,
      label,
      lines,
      dishHeading,
    );
    final stepId = stepLines.isEmpty
        ? null
        : _insertSection(
            stepSections,
            steps,
            stepRow,
            label,
            stepLines,
            dishHeading,
          );
    return (
      failure: null,
      label: label,
      ingredientId: ingredientId,
      stepId: stepId,
    );
  }

  /// Rescales the part's ingredient rows to [scale] batches.
  PartEditFailure? changeScale(String headingId, double scale) {
    final bound = _bound[headingId];
    final range = ingredientSections.linesUnder(headingId);
    if (bound == null || range == null) return PartEditFailure.notFound;
    final lines = ingredients.values.sublist(
      range.start,
      range.start + range.count,
    );
    ingredients.replaceRange(
      range.start,
      range.count,
      EmbeddedPartBaker.rescale(
        lines,
        source: bound.part.sourceIngredients,
        from: bound.part.scale,
        to: scale,
      ),
    );
    bound.part = bound.part.copyWith(scale: scale);
    return null;
  }

  /// Whether [original] still has the content the part was baked from.
  bool isUpToDate(String headingId, Recipe original) =>
      _bound[headingId]?.part.sourceFingerprint ==
      EmbeddedPartBaker.fingerprintOf(original);

  /// Brings the original's changes into the part, three-way (see
  /// [EmbeddedPartBaker.merge]): rows the user removed stay removed.
  PartEditFailure? updateFromOriginal(
    String headingId,
    Recipe original, {
    required String dishHeading,
  }) {
    final bound = _bound[headingId];
    final range = ingredientSections.linesUnder(headingId);
    if (bound == null || range == null) return PartEditFailure.notFound;
    if (original.hasMissingParts) return PartEditFailure.sourceHasMissingPart;
    final part = bound.part;

    final theirs = EmbeddedPartBaker.sourceIngredients(original);
    final mergedIngredients = EmbeddedPartBaker.merge(
      base: part.sourceIngredients,
      theirs: theirs,
      mine: _nonEmpty(ingredients.values, range),
      toMine: (l) =>
          EmbeddedPartBaker.scaleLines([l], from: 1, to: part.scale).single,
    );
    final theirSteps = EmbeddedPartBaker.sourceSteps(original);
    final stepId = bound.stepHeadingId;
    final stepRange = stepId == null ? null : stepSections.linesUnder(stepId);
    final mergedSteps = EmbeddedPartBaker.merge(
      base: part.sourceInstructions,
      theirs: theirSteps,
      mine: stepRange == null ? const [] : _nonEmpty(steps.values, stepRange),
    );

    if (ingredients.values.length - range.count + mergedIngredients.length >
        maxIngredients) {
      return PartEditFailure.lineCap;
    }
    final newStepRow = stepRange == null && mergedSteps.isNotEmpty
        ? _firstRowAfterParts(stepSections, true)
        : null;
    if (newStepRow != null) {
      final failure = _capFailure(
        stepSections,
        steps,
        newStepRow,
        mergedSteps,
        maxSteps,
      );
      if (failure != null) return failure;
    } else if (stepRange != null &&
        steps.values.length - stepRange.count + mergedSteps.length > maxSteps) {
      return PartEditFailure.lineCap;
    }

    _replaceSection(
      ingredientSections,
      ingredients,
      headingId,
      mergedIngredients,
    );
    if (stepId != null && stepRange != null) {
      _replaceSection(stepSections, steps, stepId, mergedSteps);
    } else if (newStepRow != null) {
      bound.stepHeadingId = _insertSection(
        stepSections,
        steps,
        newStepRow,
        _label(ingredientSections, headingId) ?? part.heading,
        mergedSteps,
        dishHeading,
      );
    }
    bound.part = part.copyWith(
      sourceIngredients: theirs,
      sourceInstructions: theirSteps,
      sourceFingerprint: EmbeddedPartBaker.fingerprintOf(original),
    );
    _ensureTrailingBlank(ingredientSections, ingredients);
    _ensureTrailingBlank(stepSections, steps);
    return null;
  }

  /// Removes the part: its heading, rows and steps.
  void removePart(String headingId) {
    final bound = _bound.remove(headingId);
    if (bound == null) return;
    final range = ingredientSections.removeSection(headingId);
    if (range != null) ingredients.replaceRange(range.start, range.count, []);
    final stepId = bound.stepHeadingId;
    final stepRange = stepId == null
        ? null
        : stepSections.removeSection(stepId);
    if (stepRange != null) {
      steps.replaceRange(stepRange.start, stepRange.count, []);
    }
    _ensureTrailingBlank(ingredientSections, ingredients);
    _ensureTrailingBlank(stepSections, steps);
  }

  /// Forgets where the part came from; its heading and rows stay.
  void makePlain(String headingId) => _bound.remove(headingId);

  void clear() {
    _bound.clear();
    _unbound = const [];
    missing.load(const []);
  }

  int _firstRowAfterParts(IngredientSectionState sections, bool isSteps) {
    final partHeadings = {
      for (final entry in _bound.entries)
        if (isSteps) ?entry.value.stepHeadingId else entry.key,
    };
    var row = 0;
    while (true) {
      final id = sections.headingIdAtRow(row);
      if (id == null || !partHeadings.contains(id)) return row;
      row = sections.sectionEndRow(id);
    }
  }

  PartEditFailure? _capFailure(
    IngredientSectionState sections,
    FormFieldsManager values,
    int row,
    List<String> lines,
    int maxLines,
  ) {
    if (lines.isEmpty) return null;
    final newHeadings = sections.isLineAt(row) ? 2 : 1;
    if (sections.headingCount + newHeadings >
        IngredientSectionState.maxHeadings) {
      return PartEditFailure.headingCap;
    }
    if (values.values.length + lines.length > maxLines) {
      return PartEditFailure.lineCap;
    }
    return null;
  }

  String _insertSection(
    IngredientSectionState sections,
    FormFieldsManager values,
    int row,
    String label,
    List<String> lines,
    String dishHeading,
  ) {
    if (sections.isLineAt(row)) {
      sections.insertSection(row, _trim(dishHeading), 0);
    }
    final at = sections.lineIndexAtRow(row);
    final id = sections.insertSection(row, label, lines.length);
    values.replaceRange(at, 0, lines);
    return id;
  }

  void _replaceSection(
    IngredientSectionState sections,
    FormFieldsManager values,
    String headingId,
    List<String> lines,
  ) {
    final range = sections.resizeSection(headingId, lines.length);
    if (range != null) values.replaceRange(range.start, range.count, lines);
  }

  /// Keeps the form's empty last line, which typing in grows the list from.
  static void _ensureTrailingBlank(
    IngredientSectionState sections,
    FormFieldsManager values,
  ) {
    final v = values.values;
    if (v.isNotEmpty && v.last.trim().isEmpty) return;
    values.add('');
    sections.onLineAppended();
  }

  String _uniqueLabel(String base, [Set<String> alsoTaken = const {}]) {
    final taken = {
      ...alsoTaken,
      for (final s in [ingredientSections, stepSections])
        for (final id in s.headingIds) ?_label(s, id),
    };
    if (!taken.contains(base)) return base;
    for (var n = 2; ; n++) {
      final suffix = ' $n';
      final candidate =
          '${_trim(base, IngredientSectionState.maxHeadingLength - suffix.length)}$suffix';
      if (!taken.contains(candidate)) return candidate;
    }
  }

  static String? _label(IngredientSectionState sections, String id) =>
      RecipeIngredient.normalizeSection(sections.headingController(id).text);

  static String _trim(
    String text, [
    int max = IngredientSectionState.maxHeadingLength,
  ]) {
    final t = text.trim();
    return t.length <= max ? t : t.substring(0, max).trimRight();
  }

  static String? _headingWithLabel(
    IngredientSectionState sections,
    String label,
    Set<String> used,
  ) {
    final wanted = RecipeIngredient.normalizeSection(label);
    if (wanted == null) return null;
    for (final id in sections.headingIds) {
      if (!used.contains(id) && _label(sections, id) == wanted) return id;
    }
    return null;
  }

  static List<String> _nonEmpty(
    List<String> values,
    ({int start, int count}) range,
  ) => [
    for (final v in values.sublist(range.start, range.start + range.count))
      if (v.trim().isNotEmpty) v,
  ];
}
