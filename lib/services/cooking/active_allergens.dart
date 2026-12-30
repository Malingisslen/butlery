/// Active allergen union and household cooking-mode verdict (BUT-2785).
///
/// Pure functions, no IO and no ServiceLocator lookups: callers supply what is
/// already loaded in memory (own preferences, household diner profiles and
/// valid shares, and party guest needs).
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/week_parties.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

/// Unions the cook's own tracked allergens/diets, the household's (diner
/// profiles and valid shares), any caller-supplied extra set, and a party's
/// guest needs into one [UserAllergenPreferences] set.
UserAllergenPreferences mergeActiveAllergens({
  UserAllergenPreferences? own,
  UserAllergenPreferences? household,
  UserAllergenPreferences? extra,
  Set<String> guestNeeds = const {},
}) {
  final allergens = <String>{
    ...?own?.trackedAllergens,
    ...?household?.trackedAllergens,
    ...?extra?.trackedAllergens,
    ...guestNeeds.intersection(PartyNeeds.allergens),
  };
  final diets = <String>{
    ...?own?.trackedDietary,
    ...?household?.trackedDietary,
    ...?extra?.trackedDietary,
    ...guestNeeds.intersection(PartyNeeds.diets),
  };
  if (allergens.isEmpty && diets.isEmpty) return UserAllergenPreferences.none;
  return UserAllergenPreferences.none.copyWith(
    trackedAllergens: allergens,
    trackedDietary: diets,
  );
}

enum _CookingAllergenState { free, unchecked, contains }

/// What a recipe opened in cooking mode is to the household's tracked
/// allergens (own, diner profiles and valid shares), respecting the week's
/// active choices and swaps. Null when every tracked allergen is known free or
/// solved by the dish's active week choice/swap.
class HouseholdCookingVerdict {
  const HouseholdCookingVerdict._({
    required this.contains,
    required this.unchecked,
  });

  /// Tracked household allergens the dish as cooked still contains.
  final Set<String> contains;

  /// Tracked household allergens nobody could rule out on the dish as cooked.
  final Set<String> unchecked;

  /// Judges [recipe] as cooked with [variants] against [allergens].
  /// Returns null when [allergens] is empty or every key is known free (or
  /// freed by a stored choice/swap on the dish).
  static HouseholdCookingVerdict? of(
    Recipe recipe, {
    required Set<String> allergens,
    List<EntryVariant> variants = const [],
  }) {
    if (allergens.isEmpty) return null;

    // A swap on one person's portion produces separate pots; evaluate the main
    // pot and each portion variant so unaffected allergens stay free while
    // allergens present in the main pot still warn the cook.
    final portions = SwappedRows.portionsIn(recipe, variants);
    final cookedVariants = portions.isEmpty
        ? [variants]
        : [
            SwappedRows.restOf(variants),
            for (final own in portions)
              SwappedRows.withPortion(variants, [own]),
            SwappedRows.withPortion(variants, portions),
          ];

    final states = <String, _CookingAllergenState>{
      for (final key in allergens) key: _CookingAllergenState.free,
    };

    void raise(String key, _CookingAllergenState next) {
      if (next.index > states[key]!.index) states[key] = next;
    }

    for (final rows in cookedVariants) {
      final dish = SwappedDish.asCooked(recipe, rows);
      final verdict = AllergenVerdict.forEntry(
        dish.recipe,
        rows,
        allergens: allergens,
        diets: const {},
      );
      for (final MapEntry(:key, :value) in verdict.allergens.entries) {
        raise(key, switch (value.verdict) {
          ChoiceVerdict.contains => _CookingAllergenState.contains,
          ChoiceVerdict.unknown => _CookingAllergenState.unchecked,
          ChoiceVerdict.free || ChoiceVerdict.freeWithChoice =>
            dish.settled
                ? _CookingAllergenState.free
                : _CookingAllergenState.unchecked,
        });
      }
    }

    final contains = {
      for (final MapEntry(:key, :value) in states.entries)
        if (value == _CookingAllergenState.contains) key,
    };
    final unchecked = {
      for (final MapEntry(:key, :value) in states.entries)
        if (value == _CookingAllergenState.unchecked) key,
    };
    if (contains.isEmpty && unchecked.isEmpty) return null;
    return HouseholdCookingVerdict._(
      contains: Set.unmodifiable(contains),
      unchecked: Set.unmodifiable(unchecked),
    );
  }
}
