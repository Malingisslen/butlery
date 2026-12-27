import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/import/parsers/ingredient_row_judge.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/parsing/allergen_food_names.dart';

/// Group names that name a food inside them ("Pajdeg", "Ostsås",
/// "Köttbullar", "Till kycklingen", "Laxen"): the part of a dish the rows
/// below make, not a food of its own.
final _groupName = RegExp(
  r'^(?:till|för|i|på)\s|'
  r'(?:deg|degen|fyllning|sås|kräm|glasyr|topping|botten|röra|marinad|smet|'
  r'dressing|garnering|dekoration|strössel|blandning|mix|sallad|gryta|soppa|'
  r'gratäng|paj|kaka|bullar|biffar|burgare|järpar|spett|salsa|mos|puré|'
  r'krydd(?:or|a|ning)|sockerlag|'
  r'(?<!glut)en|et|erna|arna|orna)(?:\s+\d)?$',
  caseSensitive: false,
);

/// What may follow a food in a row's word for the row to be that same food:
/// "Kyckling" is "kycklingfilé", while "mjöl" is not "mjölk".
final _cutOrForm = RegExp(
  r'^(?:s?(?:filé|bröstfilé|lårfilé)(?:er|erna)?|bröst|lår|kött|sida|färs|'
  r'bitar|klyftor|skivor|en|er|ar)$',
);

final _notALetter = RegExp('[^a-zåäöéèü]+');

/// [extracted] with a row for every food the AI used as a group heading only.
///
/// A row with no amount ("Smör") can be read as a heading, and allergens are
/// read from the rows, never the headings. A heading that names a food none
/// of the rows is becomes a row, and its group is dissolved. Doubt gives a row
/// too many. [isNeeded] can say that a heading adds nothing to the rows.
List<ExtractedIngredient> withFoodHeadingsAsRows(
  List<ExtractedIngredient> extracted, {
  bool Function(String heading)? isNeeded,
}) {
  final words = {
    for (final i in extracted) ...i.name.toLowerCase().split(_notALetter),
  };
  bool hasRow(String food) => food
      .toLowerCase()
      .split(_notALetter)
      .where((w) => w.isNotEmpty)
      .every(
        (f) => words.any(
          (w) =>
              w == f ||
              w.startsWith(f) && _cutOrForm.hasMatch(w.substring(f.length)),
        ),
      );
  final lost = {
    for (final i in extracted)
      if (RecipeIngredient.normalizeSection(i.section) case final heading?)
        if (_isFood(heading) &&
            !hasRow(heading) &&
            (isNeeded?.call(heading) ?? true))
          heading,
  };
  if (lost.isEmpty) return extracted;
  final added = <String>{};
  return [
    for (final i in extracted)
      if (RecipeIngredient.normalizeSection(i.section) case final heading?
          when lost.contains(heading)) ...[
        if (added.add(heading)) ExtractedIngredient(name: heading),
        ExtractedIngredient(
          amount: i.amount,
          unit: i.unit,
          name: i.name,
          preparation: i.preparation,
        ),
      ] else
        i,
  ];
}

bool _isFood(String heading) =>
    heading.toLowerCase() != 'kanelsmör' &&
    (LineRoles.of('$heading:').kind == LineRoleKind.ingredient ||
        allergenFoodNames.contains(heading.toLowerCase()) ||
        IngredientRowJudge.namesFood(heading) &&
            !RecipeSectionDetector.isSectionHeader(heading) &&
            !_groupName.hasMatch(heading));
