import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/parsed_menu_request.dart';
import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/menu_draw.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/config/dietary_config.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/core/utils/season_utils.dart';

/// The dishes a suggested week may take with a swap (BUT-2488, rules 11, 14
/// and 21–23), each with the swaps it needs.
///
/// The draw is given the dish as cooked, so a wish, the price and the fresh
/// foods are read from what is eaten; [written] gives back the recipes. A
/// cooked copy never leaves the generator.
class SwapPool {
  const SwapPool._(this._recipes, this.swaps);

  static const empty = SwapPool._({}, {});

  final Map<String, Recipe> _recipes;
  final Map<String, SuggestedSwap> swaps;

  /// Trying a dish reads every row of it, so a large library is not tried
  /// whole.
  static const int maxTried = 40;
  static const int maxFound = 20;

  Set<String> get ids => swaps.keys.toSet();

  /// Tries the recipes of [removed] (what the household's filter took out) and
  /// of [available] that hold something [prefs] or the wish of [parsed]
  /// refuses. On a household's week only what is shared there may cause a swap
  /// or steer which food it is ([WeekAdmission.shared]); the dish must still fit
  /// everything, and is left out when that food does not.
  static Future<SwapPool> find({
    required WeekAdmission admission,
    required ParsedMenuRequest parsed,
    required UserAllergenPreferences prefs,
    required List<Recipe> removed,
    required List<Recipe> available,
    required Set<String> inWeekIds,
    required Future<List<PantryItem>> Function() pantry,
    required void Function() stopIfCancelled,
  }) async {
    final adaptations = ServiceLocator.tryGet<DishAdaptations>();
    if (adaptations == null || admission.swapRoom <= 0) return empty;
    final avoided = prefs.copyWith(
      trackedAllergens: {
        ...prefs.trackedAllergens,
        ...parsed.globalAllergenAvoid,
      },
      trackedDietary: {
        ...prefs.trackedDietary.difference(DietaryConfig.hiddenFromUsers),
        ...parsed.globalDietaryRequire,
      },
    );
    if (avoided.trackedAllergens.isEmpty && avoided.trackedDietary.isEmpty) {
      return empty;
    }
    final shared = admission.shared;
    final mayCause = shared == null
        ? null
        : {...shared.trackedAllergens, ...shared.trackedDietary};
    final meals = {
      for (final s in parsed.slotRequests) s.mealType,
      for (final p in parsed.dayPins) p.mealType,
    };
    final season = SeasonUtils.currentSeasonTag();
    final weights = <String, double>{};
    final candidates = [
      for (final r in {...removed, ...available})
        if (!inWeekIds.contains(r.id) &&
            meals.any((m) => fitsMealSlot(r.mealType, m)) &&
            _mayBeSwapped(r, avoided, mayCause))
          r,
    ]..shuffle();
    for (final r in candidates) {
      weights[r.id] = MenuDraw.weightOf(r, seasonTag: season);
    }
    candidates.sort((a, b) => weights[b.id]!.compareTo(weights[a.id]!));
    if (candidates.isEmpty) return empty;

    final atHome = await _pantryOrNone(pantry);
    final recipes = <String, Recipe>{};
    final swaps = <String, SuggestedSwap>{};
    for (final r in candidates.take(maxTried)) {
      stopIfCancelled();
      try {
        final portions = admission.portions;
        final swap =
            (portions == null
                ? null
                : await adaptations.automaticPortions(
                    r,
                    household: portions,
                    dishWide: {
                      ...parsed.globalAllergenAvoid,
                      ...parsed.globalDietaryRequire,
                    },
                    pantry: atHome,
                  )) ??
            await adaptations.automaticFor(
              r,
              avoided: avoided,
              pickedFor: shared,
              pantry: atHome,
            );
        if (swap == null || swap.variants.length > admission.swapRoom) continue;
        recipes[r.id] = r;
        swaps[r.id] = swap.inWeekOf(admission.householdId);
        if (swaps.length == maxFound) break;
      } catch (e) {
        AppLogger.warning('A swap could not be tried (${e.runtimeType})');
      }
    }
    return SwapPool._(recipes, swaps);
  }

  /// Whether [r] holds something in [avoided], and nothing outside [mayCause]
  /// when that is given. Not where a choice in the recipe frees it of any of
  /// them: a swap would take the choice's place, and on a household's week
  /// show what someone there has not shared.
  static bool _mayBeSwapped(
    Recipe r,
    UserAllergenPreferences avoided,
    Set<String>? mayCause,
  ) {
    final verdict = AllergenVerdict.forHousehold(
      r,
      allergens: avoided.trackedAllergens,
      diets: avoided.trackedDietary,
    );
    final held = <String>{};
    for (final byKey in [verdict.allergens, verdict.diets]) {
      for (final MapEntry(:key, :value) in byKey.entries) {
        if (value.verdict == ChoiceVerdict.freeWithChoice) return false;
        if (value.verdict == ChoiceVerdict.contains) held.add(key);
      }
    }
    return held.isNotEmpty && (mayCause?.containsAll(held) ?? true);
  }

  static Future<List<PantryItem>> _pantryOrNone(
    Future<List<PantryItem>> Function() read,
  ) async {
    try {
      return await read();
    } catch (e) {
      AppLogger.warning('Pantry not read for swaps (${e.runtimeType})');
      return const [];
    }
  }

  /// [available] with these dishes in it as they are cooked.
  List<Recipe> into(List<Recipe> available) => swaps.isEmpty
      ? available
      : [
          for (final r in available)
            if (!swaps.containsKey(r.id)) r,
          for (final MapEntry(:key, :value) in _recipes.entries)
            SwappedDish.asCooked(value, swaps[key]!.variants).recipe,
        ];

  /// [menu] with the recipes as they are written.
  Map<String, List<Recipe>> written(Map<String, List<Recipe>> menu) => {
    for (final MapEntry(:key, :value) in menu.entries)
      key: [for (final r in value) _recipes[r.id] ?? r],
  };

  /// These without the dishes the week has no room for beside the rest of
  /// [menu], or null when all of [menu] fits in [room]. [avoided] is what the
  /// week's choices are made against.
  SwapPool? fitting(
    Map<String, List<Recipe>> menu, {
    required int room,
    required UserAllergenPreferences avoided,
  }) {
    final dishes = {
      for (final list in menu.values)
        for (final r in list) r.id: r,
    }.values;
    var used = 0;
    for (final r in dishes) {
      if (swaps.containsKey(r.id)) continue;
      used += EntryChoiceWriter.choicesFor(
        r,
        allergens: avoided.trackedAllergens,
        diets: avoided.trackedDietary,
      ).length;
    }
    final kept = <String>{};
    var all = true;
    for (final r in dishes) {
      final rows = swaps[r.id]?.variants.length;
      if (rows == null) continue;
      if (used + rows > room) {
        all = false;
        continue;
      }
      used += rows;
      kept.add(r.id);
    }
    if (all) return null;
    return SwapPool._(
      {for (final id in kept) id: _recipes[id]!},
      {for (final id in kept) id: swaps[id]!},
    );
  }

  /// The swaps of the dishes in [menu].
  Map<String, SuggestedSwap> of(Map<String, List<Recipe>> menu) => {
    for (final list in menu.values)
      for (final r in list) r.id: ?swaps[r.id],
  };
}
