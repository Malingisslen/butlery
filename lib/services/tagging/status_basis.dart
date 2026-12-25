import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/choice_display.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/correction_trust.dart';
import 'package:butlery/services/tagging/household_meaning_key.dart';

/// What a status rests on when it is not the app's own reading alone, so
/// "Om receptet" can say so under it (BUT-2483).
sealed class StatusBasis {
  const StatusBasis();

  /// Null when the app's reading, or another person's correction, decided the
  /// status of [key]. A correction by someone else has a line of its own.
  static StatusBasis? of(Recipe recipe, ChoiceKeyKind kind, String key) {
    AllergenVerdict read({required bool forOutsiders}) => switch (kind) {
      ChoiceKeyKind.allergen => AllergenVerdict.forAllergen(
        recipe,
        key,
        forOutsiders: forOutsiders,
      ),
      ChoiceKeyKind.diet => AllergenVerdict.forDietary(
        recipe,
        key,
        forOutsiders: forOutsiders,
      ),
    };
    final verdict = read(forOutsiders: false);
    if (verdict.overridden) {
      final mine = switch (kind) {
        ChoiceKeyKind.allergen => CorrectionTrust.madeByViewer(recipe, key),
        ChoiceKeyKind.diet => CorrectionTrust.viewerOwns(recipe),
      };
      return mine ? ChangedByViewer(verdict.trusted) : null;
    }
    if (verdict.trusted == read(forOutsiders: true).trusted) return null;
    final foods = answeredFoods(recipe);
    return foods.isEmpty ? null : FromHousehold(foods);
  }

  /// The names on [recipe] its household reading has an answer for.
  static List<String> answeredFoods(Recipe recipe) {
    final answers = recipe.tagResult?.household?.answers;
    if (answers == null) return const [];
    return {
      for (final line in recipe.core.ingredients)
        if (answers.containsKey(HouseholdMeaningKey.of(line)))
          ?HouseholdMeaningKey.nameIn(line),
    }.toList();
  }
}

/// The reader's own correction decided it; [app] is what the app says.
class ChangedByViewer extends StatusBasis {
  const ChangedByViewer(this.app);

  final TriState app;
}

/// The household's answers about [foods] settled what the app could not.
class FromHousehold extends StatusBasis {
  const FromHousehold(this.foods);

  final List<String> foods;
}
