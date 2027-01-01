import 'package:collection/collection.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/viewmodels/recipe_form/ingredient_section_state.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:butlery/viewmodels/recipe_form/related_from_import.dart';

/// What a form that started from a recipe held when it opened, to tell the
/// user's own edits from what the import or the copy brought (BUT-2808).
///
/// Built on the draft's own list of fields, so a field added to the form counts
/// here too.
class OpenedFormContents {
  OpenedFormContents(this._state, this._images, this._related) {
    _opened = _now();
  }

  final RecipeFormState _state;
  final List<String> Function() _images;
  final RelatedFromImport _related;
  late final Map<String, Object?> _opened;

  bool get isEdited =>
      _related.hasChosen ||
      !const DeepCollectionEquality().equals(_opened, _now());

  // Blank rows are left out, since the form adds them by itself.
  Map<String, Object?> _now() => {
    ..._state.serializeFormData(),
    // Follows the portions and the rows, which are both compared.
    'amountsPortions': null,
    'sourceUrl': _state.sourceUrl.orEmpty(),
    // Photos still uploading too, which the draft does not hold.
    'imageUrls': _images(),
    'ingredients': _filled(_state.ingredients),
    'instructions': _filled(_state.instructions),
    'tags': _filled(_state.tags),
    'ingredientSections': _headings(
      _state.ingredientSectionState,
      _state.ingredients,
    ),
    'instructionSections': _headings(
      _state.instructionSectionState,
      _state.instructions,
    ),
  };

  static List<String> _filled(List<String> rows) => [
    for (final row in rows)
      if (row.trim().isNotEmpty) row,
  ];

  /// The heading over each filled row, and every heading with a name, since one
  /// may have been typed before its rows.
  static List<Object?> _headings(
    IngredientSectionState sections,
    List<String> rows,
  ) => [
    sections.sectionsForValues(rows),
    _filled([
      for (final id in sections.headingIds)
        sections.headingController(id).text.trim(),
    ]),
  ];
}
