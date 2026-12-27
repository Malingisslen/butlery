// lib/services/menu/party_needs_verdict.dart

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

enum PartyNeedState { free, unchecked, contains }

/// Whether a dish is what a party's guests need (BUT-2546).
///
/// Asked besides the household's own check and never folded into it. It reads
/// the needs from the week it is given, so it holds where the household's
/// scope is off or unread, and it does not follow the household's choice to
/// let unknown dishes through: a guest has not made that choice.
abstract final class PartyNeedsVerdict {
  /// [entry]'s dish as it is cooked in [plan], [recipe] being it as written.
  static Map<String, PartyNeedState> of(
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
    Recipe recipe,
  ) => judge(
    recipe,
    needs: needsAt(plan, entry.day, entry.meal),
    variants: entry.variants,
  );

  /// Every need of the box at [at] with what its dish is to it. A box without
  /// a dish, or whose recipe [recipeFor] cannot find, is not checked.
  static Map<String, PartyNeedState> ofBox(
    WeeklyMenuPlan plan,
    BoxSlot at,
    Lunchbox box,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final needs = needsAt(plan, at.day, at.slot);
    if (needs.isEmpty) return const {};
    final id = box.recipeIdIn(plan);
    final recipe = id == null ? null : recipeFor(id);
    if (recipe == null) {
      return {for (final need in needs) need: PartyNeedState.unchecked};
    }
    return judge(
      recipe,
      needs: needs,
      variants: box.variantsIn(plan),
      alreadyCooked: true,
    );
  }

  /// [marks] for the boxes standing on [plan]'s party days.
  static ({Set<BoxSlot> unsafe, Set<BoxSlot> unchecked}) boxMarks(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final unsafe = <BoxSlot>{};
    final unchecked = <BoxSlot>{};
    for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries) {
      switch (worst(ofBox(plan, at, box, recipeFor))) {
        case PartyNeedState.free:
          break;
        case PartyNeedState.unchecked:
          unchecked.add(at);
        case PartyNeedState.contains:
          unsafe.add(at);
      }
    }
    return (unsafe: unsafe, unchecked: unchecked);
  }

  /// Every key of [needs] with what [recipe] is to it. [alreadyCooked] is for
  /// food in a box: see [SwappedRows.read].
  static Map<String, PartyNeedState> judge(
    Recipe recipe, {
    required Set<String> needs,
    List<EntryVariant> variants = const [],
    bool alreadyCooked = false,
  }) {
    if (needs.isEmpty) return const {};
    // A swap on one person's portion makes two dishes, and which of them a
    // guest is served nobody has said.
    final portions = SwappedRows.portionsIn(recipe, variants);
    final cooked = portions.isEmpty
        ? [variants]
        : [
            SwappedRows.restOf(variants),
            for (final own in portions)
              SwappedRows.withPortion(variants, [own]),
            SwappedRows.withPortion(variants, portions),
          ];
    final states = {
      for (final need in needs)
        need: PartyNeeds.keys.contains(need)
            ? PartyNeedState.free
            : PartyNeedState.unchecked,
    };
    void atLeast(String need, PartyNeedState state) {
      if (state.index > states[need]!.index) states[need] = state;
    }

    for (final rows in cooked) {
      final dish = SwappedDish.asCooked(
        recipe,
        rows,
        alreadyCooked: alreadyCooked,
      );
      final verdict = AllergenVerdict.forEntry(
        dish.recipe,
        rows,
        allergens: needs.intersection(PartyNeeds.allergens),
        diets: needs.intersection(PartyNeeds.diets),
      );
      final read = {...verdict.allergens, ...verdict.diets};
      for (final MapEntry(key: need, :value) in read.entries) {
        atLeast(need, switch (value.verdict) {
          ChoiceVerdict.contains => PartyNeedState.contains,
          ChoiceVerdict.unknown => PartyNeedState.unchecked,
          ChoiceVerdict.free || ChoiceVerdict.freeWithChoice =>
            dish.settled ? PartyNeedState.free : PartyNeedState.unchecked,
        });
      }
    }
    return states;
  }

  /// The dishes on [plan]'s party days the guests cannot eat, and those nobody could
  /// check. A dish whose recipe [recipeFor] cannot find is not checked.
  static ({Set<String> unsafe, Set<String> unchecked}) marks(
    WeeklyMenuPlan plan,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    final unsafe = <String>{};
    final unchecked = <String>{};
    for (final entry in plan.entries) {
      if (needsAt(plan, entry.day, entry.meal).isEmpty) continue;
      final recipe = recipeFor(entry.recipeId);
      switch (recipe == null
          ? PartyNeedState.unchecked
          : worst(of(plan, entry, recipe))) {
        case PartyNeedState.free:
          break;
        case PartyNeedState.unchecked:
          unchecked.add(entry.id);
        case PartyNeedState.contains:
          unsafe.add(entry.id);
      }
    }
    return (unsafe: unsafe, unchecked: unchecked);
  }

  static PartyNeedState worst(Map<String, PartyNeedState> states) =>
      states.values.fold(
        PartyNeedState.free,
        (worst, state) => state.index > worst.index ? state : worst,
      );

  /// Whether the app may put [recipe] at [slot] on [day] of [plan] by itself:
  /// it is known to be free of all the guests avoid.
  static bool allows(
    WeeklyMenuPlan? plan,
    Recipe recipe,
    DayOfWeek day,
    MealSlot slot,
  ) =>
      plan == null ||
      worst(judge(recipe, needs: needsToPlace(plan, day, slot))) ==
          PartyNeedState.free;

  /// What a dish put at [meal] on [day] must be: [needsAt] and, for a middag,
  /// what is needed where the boxes made from it are eaten, since they become
  /// that dish.
  static Set<String> needsToPlace(
    WeeklyMenuPlan plan,
    DayOfWeek day,
    MealSlot meal,
  ) => {
    ...needsAt(plan, day, meal),
    if (meal == MealSlot.middag)
      for (final MapEntry(key: at, value: box) in plan.lunchboxes.entries)
        if (box.followsMiddag && box.fromDay == day)
          ...needsAt(plan, at.day, at.slot),
  };

  /// What the food at [meal] on [day] must be for the guests: the same at
  /// every meal of a party day, as the sheet that sets it says (V-250).
  static Set<String> needsAt(
    WeeklyMenuPlan plan,
    DayOfWeek day,
    MealSlot meal,
  ) => plan.needsOn(day);

  /// [people]'s allergens and diets with what the guests at [entry] need.
  static UserAllergenPreferences withGuests(
    UserAllergenPreferences people,
    WeeklyMenuPlan plan,
    WeeklyMenuPlanEntry entry,
  ) {
    final needs = needsAt(plan, entry.day, entry.meal);
    if (needs.isEmpty) return people;
    return people.copyWith(
      trackedAllergens: {
        ...people.trackedAllergens,
        ...needs.intersection(PartyNeeds.allergens),
      },
      trackedDietary: {
        ...people.trackedDietary,
        ...needs.intersection(PartyNeeds.diets),
      },
    );
  }
}
