import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/utils/text/ingredient_parser.dart';

/// What the recipe page says about "fritt med val" (BUT-2483), read for the
/// person's tracked allergens and diets.
///
/// Opened from a week ([weekVariants] not null), only the choices stored on
/// that dish count ([AllergenVerdict.forEntry]), so a dish whose choice was
/// taken back reads as the recipe does. Opened anywhere else, the recipe's
/// own choice lines are read for the tracked keys
/// ([AllergenVerdict.forHousehold]).
class RecipeChoiceReading {
  final Recipe _recipe;
  final HouseholdVerdict _verdict;
  final bool _fromWeek;

  RecipeChoiceReading._(this._recipe, this._verdict, this._fromWeek);

  /// Null when the person tracks nothing: then nothing reads as a choice.
  static RecipeChoiceReading? of(
    Recipe recipe, {
    required List<EntryVariant>? weekVariants,
    required Set<String>? allergens,
    required Set<String>? diets,
  }) {
    final a = allergens ?? const <String>{};
    final d = diets ?? const <String>{};
    if (a.isEmpty && d.isEmpty) return null;
    final verdict = weekVariants == null
        ? AllergenVerdict.forHousehold(recipe, allergens: a, diets: d)
        : AllergenVerdict.forEntry(
            recipe,
            weekVariants,
            allergens: a,
            diets: d,
          );
    return RecipeChoiceReading._(recipe, verdict, weekVariants != null);
  }

  ChoiceDisplay? choiceOf(ChoiceKeyKind kind, String key) {
    final answer = switch (kind) {
      ChoiceKeyKind.allergen => _verdict.allergens[key],
      ChoiceKeyKind.diet => _verdict.diets[key],
    };
    if (answer == null || answer.verdict != ChoiceVerdict.freeWithChoice) {
      return null;
    }
    final indexes = answer.picks.keys.toList()..sort();
    final rows = _recipe.core.ingredients;
    return ChoiceDisplay(
      picks: {for (final i in indexes) answer.picks[i]!.name}.toList(),
      lines: [
        for (final i in indexes)
          if (i < rows.length) IngredientParser.parseIngredient(rows[i]).name,
      ],
      checkPackage: answer.checkPackage,
    );
  }

  /// Allergens the page shows as "Blir … om du väljer …", so no ingredient row says
  /// the recipe contains them.
  late final Set<String> allergensFreeWithChoice = {
    for (final e in _verdict.allergens.entries)
      if (e.value.verdict == ChoiceVerdict.freeWithChoice) e.key,
  };

  /// The alternative the week chose on ingredient line [index], when a key
  /// the page shows as "Blir … om du väljer …" rests on it. Null outside a week.
  LineAlternative? weekPickAt(int index) {
    if (!_fromWeek) return null;
    for (final answer in [
      ..._verdict.allergens.values,
      ..._verdict.diets.values,
    ]) {
      if (answer.verdict != ChoiceVerdict.freeWithChoice) continue;
      if (answer.picks[index] case final pick?) return pick;
    }
    return null;
  }
}
