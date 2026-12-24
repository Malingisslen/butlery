import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/recipe/original_row_matcher.dart';

enum DifferenceKind { missing, different }

enum DifferenceField { title, description, portions, time, ingredient, step }

/// One thing the original has that the owner's recipe lacks or says otherwise.
class OriginalDifference {
  const OriginalDifference._({
    required this.kind,
    required this.field,
    required this.original,
    this.mine,
    this.originalIndex,
    this.mineIndex,
  });

  final DifferenceKind kind;
  final DifferenceField field;

  /// The original's text, or the number for portions and minutes.
  final String original;

  /// The owner's own, null when [kind] is [DifferenceKind.missing].
  final String? mine;

  final int? originalIndex;
  final int? mineIndex;
}

/// One row of the owner's recipe with the original's rows put in where they
/// belong.
class ComparedRow {
  const ComparedRow({
    required this.text,
    this.section,
    this.mineIndex,
    this.difference,
  });

  /// The owner's own text, or the original's when the owner lacks the row.
  final String text;
  final String? section;
  final int? mineIndex;

  /// Null when both recipes say the same or only the owner has the row.
  final OriginalDifference? difference;
}

/// What the original says that the owner's recipe does not, and the recipe
/// that follows when some of it is taken over.
///
/// Rows only the owner has are never listed, so they can never be removed
/// from here, and neither can pictures, tags, rating or notes be touched.
class OriginalDiff {
  OriginalDiff._(
    this._mine,
    this._original,
    this._ingredients,
    this._steps,
    this.differences,
  );

  factory OriginalDiff.between(Recipe mine, Recipe original) {
    final ingredients = OriginalRowMatcher.match(
      mine: _ingredientRows(mine),
      original: _ingredientRows(original),
      names: true,
    );
    final steps = OriginalRowMatcher.match(
      mine: _stepRows(mine),
      original: _stepRows(original),
      names: false,
    );
    return OriginalDiff._(mine, original, ingredients, steps, [
      ..._fields(mine, original),
      ..._rows(
        DifferenceField.ingredient,
        ingredients,
        mine.ingredients,
        original.ingredients,
      ),
      ..._rows(
        DifferenceField.step,
        steps,
        mine.instructions,
        original.instructions,
      ),
    ]);
  }

  final Recipe _mine;
  final Recipe _original;
  final RowMatches _ingredients;
  final RowMatches _steps;
  final List<OriginalDifference> differences;

  bool get isEmpty => differences.isEmpty;

  List<OriginalDifference> get fieldDifferences => [
    for (final d in differences)
      if (d.originalIndex == null) d,
  ];

  List<ComparedRow> get ingredientRows => _compared(
    DifferenceField.ingredient,
    _ingredientRows(_mine),
    _ingredientRows(_original),
    _ingredients,
  );

  List<ComparedRow> get stepRows => _compared(
    DifferenceField.step,
    _stepRows(_mine),
    _stepRows(_original),
    _steps,
  );

  List<ComparedRow> _compared(
    DifferenceField field,
    List<OriginalRow> mine,
    List<OriginalRow> original,
    RowMatches matches,
  ) {
    final byRow = {
      for (final d in differences)
        if (d.field == field) d.originalIndex!: d,
    };
    return [
      for (final row in OriginalRowMatcher.merge(
        mine: mine,
        original: original,
        matches: matches,
        chosen: byRow.keys.toSet(),
      ))
        ComparedRow(
          text: row.mineIndex == null
              ? original[row.originalIndex!].text
              : mine[row.mineIndex!].text,
          section: row.section,
          mineIndex: row.mineIndex,
          difference: row.originalIndex == null
              ? null
              : byRow[row.originalIndex],
        ),
    ];
  }

  /// The owner's recipe with [chosen] taken from the original.
  Recipe apply(Set<OriginalDifference> chosen) {
    Set<int> rowsOf(DifferenceField field) => {
      for (final d in chosen)
        if (d.field == field) d.originalIndex!,
    };
    bool takes(DifferenceField field) => chosen.any((d) => d.field == field);

    var result = _mine;
    if (takes(DifferenceField.title)) {
      result = result.copyWith(title: _original.title);
    }
    if (takes(DifferenceField.description)) {
      result = result.copyWith(description: _original.description);
    }
    if (takes(DifferenceField.portions)) {
      result = result.copyWith(
        portions: _original.core.portions,
        yieldText: _original.core.yieldText,
      );
    }
    if (takes(DifferenceField.time)) {
      result = result.copyWith(timeMinutes: _original.core.timeMinutes);
    }
    final ingredients = rowsOf(DifferenceField.ingredient);
    if (ingredients.isNotEmpty) {
      final merged = OriginalRowMatcher.merge(
        mine: _ingredientRows(_mine),
        original: _ingredientRows(_original),
        matches: _ingredients,
        chosen: ingredients,
      );
      final mineEntries = _mine.structuredIngredients;
      final originalEntries = _original.structuredIngredients;
      final entries = [
        for (final row in merged)
          row.originalIndex == null
              ? mineEntries[row.mineIndex!]
              : originalEntries[row.originalIndex!].copyWithSection(
                  row.section,
                ),
      ];
      result = result.copyWith(
        ingredients: [for (final entry in entries) entry.raw],
        structuredIngredients: entries,
      );
    }
    final steps = rowsOf(DifferenceField.step);
    if (steps.isNotEmpty) {
      final merged = OriginalRowMatcher.merge(
        mine: _stepRows(_mine),
        original: _stepRows(_original),
        matches: _steps,
        chosen: steps,
      );
      final sections = [for (final row in merged) row.section.orEmpty()];
      result = result.copyWith(
        instructions: [
          for (final row in merged)
            row.originalIndex == null
                ? _mine.instructions[row.mineIndex!]
                : _original.instructions[row.originalIndex!],
        ],
        instructionSections: sections.every((s) => s.isEmpty) ? null : sections,
      );
    }
    return result;
  }

  static Iterable<OriginalDifference> _fields(
    Recipe mine,
    Recipe original,
  ) sync* {
    final title = original.title.trim();
    if (title.isNotEmpty && rowKey(title) != rowKey(mine.title)) {
      yield OriginalDifference._(
        kind: mine.title.trim().isEmpty
            ? DifferenceKind.missing
            : DifferenceKind.different,
        field: DifferenceField.title,
        original: title,
        mine: mine.title.trim().isEmpty ? null : mine.title,
      );
    }
    // The owner's own description is a text of their own, often rewritten, so
    // it is offered only where there is none.
    final description = original.description.trim();
    if (description.isNotEmpty && mine.description.trim().isEmpty) {
      yield OriginalDifference._(
        kind: DifferenceKind.missing,
        field: DifferenceField.description,
        original: description,
      );
    }
    final portions = _number(
      DifferenceField.portions,
      mine.core.portions,
      original.core.portions,
    );
    if (portions != null) yield portions;
    final time = _number(
      DifferenceField.time,
      mine.core.timeMinutes,
      original.core.timeMinutes,
    );
    if (time != null) yield time;
  }

  static OriginalDifference? _number(
    DifferenceField field,
    int? mine,
    int? original,
  ) {
    if (original == null || original <= 0 || original == mine) return null;
    final hasMine = mine != null && mine > 0;
    return OriginalDifference._(
      kind: hasMine ? DifferenceKind.different : DifferenceKind.missing,
      field: field,
      original: '$original',
      mine: hasMine ? '$mine' : null,
    );
  }

  static Iterable<OriginalDifference> _rows(
    DifferenceField field,
    RowMatches matches,
    List<String> mine,
    List<String> original,
  ) sync* {
    for (var i = 0; i < original.length; i++) {
      if (matches.same.containsKey(i) || matches.covered.contains(i)) continue;
      final j = matches.different[i];
      yield OriginalDifference._(
        kind: j == null ? DifferenceKind.missing : DifferenceKind.different,
        field: field,
        original: original[i],
        mine: j == null ? null : mine[j],
        originalIndex: i,
        mineIndex: j,
      );
    }
  }

  static List<OriginalRow> _ingredientRows(Recipe recipe) => [
    for (final entry in recipe.structuredIngredients)
      OriginalRow(
        text: entry.raw,
        name: entry.name,
        section: entry.section,
        locked: _inPart(recipe, entry.section),
      ),
  ];

  static List<OriginalRow> _stepRows(Recipe recipe) {
    final sections = recipe.core.alignedInstructionSections;
    return [
      for (var i = 0; i < recipe.instructions.length; i++)
        OriginalRow(
          text: recipe.instructions[i],
          name: recipe.instructions[i],
          section: RecipeIngredient.normalizeSection(sections?[i]),
          locked: _inPart(recipe, sections?[i]),
        ),
    ];
  }

  /// A recipe the owner baked in comes from somewhere else than this original.
  static bool _inPart(Recipe recipe, String? section) =>
      section != null &&
      section.trim().isNotEmpty &&
      recipe.core.embeddedPartFor(section) != null;
}

/// The fields "Uppdatera" can change, as they were at one moment, so that
/// Ångra puts back exactly those and nothing saved since.
class RecipeContent {
  RecipeContent.of(this._recipe);

  final Recipe _recipe;

  /// Everything but the registry id of a line, which a save works out anew.
  bool matches(Recipe other) {
    final a = _recipe.core;
    final b = other.core;
    return a.title == b.title &&
        a.description == b.description &&
        a.portions == b.portions &&
        a.yieldText == b.yieldText &&
        a.timeMinutes == b.timeMinutes &&
        _sameList(a.ingredients, b.ingredients) &&
        _sameList(a.instructions, b.instructions) &&
        _sameList(_ingredientSections(_recipe), _ingredientSections(other)) &&
        _sameList(_stepSections(_recipe), _stepSections(other));
  }

  Recipe restoreOn(Recipe current) => current.copyWith(
    title: _recipe.title,
    description: _recipe.description,
    portions: _recipe.core.portions,
    yieldText: _recipe.core.yieldText,
    timeMinutes: _recipe.core.timeMinutes,
    ingredients: _recipe.ingredients,
    structuredIngredients: _recipe.core.structuredIngredients,
    instructions: _recipe.instructions,
    instructionSections: _recipe.core.instructionSections,
  );

  static List<String> _ingredientSections(Recipe r) => [
    for (final entry in r.structuredIngredients) entry.section.orEmpty(),
  ];

  static List<String> _stepSections(Recipe r) =>
      r.core.alignedInstructionSections ??
      List.filled(r.instructions.length, '');

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
