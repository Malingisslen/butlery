import 'package:clock/clock.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/analytics/analytics_events.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/menu_generator.dart';

class SampleMenuSeeder {
  final AnalyticsService? _analytics;

  SampleMenuSeeder({required AnalyticsService? analytics})
    : _analytics = analytics;

  /// BUT-930: builds a sample weekly-menu plan from the just-seeded recipes
  /// and generates its shopping list, so a brand-new user opens the menu and
  /// shopping tabs to populated content rather than empty states.
  ///
  /// Best-effort and idempotent, mirroring the starter-recipe seeding:
  /// - If the menu/shopping services aren't registered (e.g. unit tests that
  ///   only wire the recipe service) the outer try/catch swallows the lookup
  ///   failure and onboarding still completes.
  /// - The plan is only seeded when the current week is empty — re-running
  ///   onboarding (or a partial retry) never double-stacks entries. The
  ///   shopping-list generator is itself idempotent per ISO week.
  ///
  /// Start each meal slot today. A sample can straddle two calendar weeks.
  /// Only use next week if we can read it and it is still empty. Shopping
  /// covers the saved days together, including across a year boundary.
  ///
  /// BUT-2299: the recipes go through the same allergen filter as a generated
  /// menu, fed by the allergens chosen in this onboarding (the diet is asked
  /// after the first menu, B-39).
  Future<bool> seed(
    List<String> seededRecipeIds,
    UserAllergenPreferences? prefs,
  ) async {
    if (seededRecipeIds.isEmpty) return false;
    try {
      final recipeService = ServiceLocator.get<UnifiedRecipeService>();
      final menuService = ServiceLocator.get<WeeklyMenuPlanService>();
      final shoppingGenerator = ServiceLocator.get<MenuShoppingListGenerator>();
      final now = clock.now();

      final read = await menuService.readWeek(now);
      if (read.readFailed) {
        // BUT-1939. `getWeek` returned an empty plan for a week it could not
        // read, so `isNotEmpty` was false and the idempotency guard below did
        // not fire. Refusing is safe — it gates no navigation.
        AppLogger.warning(
          'Sample menu: skipped, the week could not be read',
        );
        return false;
      }
      var plan = read.plan;
      // Idempotency: never overwrite or stack onto a plan the user already
      // has for this week (covers onboarding re-entry / partial retries).
      if (plan.isNotEmpty) return true;

      var recipes = [
        for (final id in seededRecipeIds) ?recipeService.getRecipeById(id),
      ];
      if (prefs != null) {
        recipes = MenuGenerator.filterByPrefs(recipes, prefs, allergens: true);
      }

      final firstDay = DayOfWeek.fromDateTime(now).index;
      final nextOffset = <MealSlot, int>{};
      final followingMonday = DateTime(
        now.year,
        now.month,
        now.day + DateTime.daysPerWeek - firstDay,
      );
      WeeklyMenuPlan? following;
      var checkedNext = false;
      var placed = 0;
      for (final recipe in recipes) {
        final slot = mapMealTypeToSlot(recipe.mealType);
        final offset = nextOffset[slot] ?? 0;
        if (offset >= DateTime.daysPerWeek) continue;
        if (!slot.isMulti) nextOffset[slot] = offset + 1;
        final day = firstDay + offset;
        final later = day >= DateTime.daysPerWeek;
        if (later && !checkedNext) {
          checkedNext = true;
          final next = await menuService.readWeek(followingMonday);
          final candidate = next.plan;
          if (!next.readFailed &&
              candidate.isEmpty &&
              candidate.userId == plan.userId &&
              candidate.householdId == plan.householdId &&
              candidate.weekStartDate == followingMonday) {
            following = candidate;
          }
        }
        final target = later ? following : plan;
        if (target == null) continue;
        final updated = menuService.addEntry(
          plan: target,
          day: DayOfWeek.values[day % DateTime.daysPerWeek],
          slot: slot,
          recipe: recipe,
        );
        if (later) {
          following = updated;
        } else {
          plan = updated;
        }
        placed++;
      }

      if (placed == 0) return false;
      await menuService.save(plan);
      if (following != null) {
        try {
          await menuService.save(following);
        } catch (_) {
          // Today's plan is already saved. Only buy for the saved dates.
          AppLogger.warning('Sample menu: following week could not be saved');
          placed -= following.entries.length;
          following = null;
        }
      }

      // BUT-1983: `generateForWeek` is wrapped in `executeServiceOperation`, so
      // anything that goes wrong inside it arrives as null rather than a throw.
      // `?? 0` turned every such failure into the number zero under the SUCCESS
      // event, where it was indistinguishable from a list that was simply
      // empty. The flag separates them.
      //
      // Still the success event, not the failure one: the menu itself was saved
      // a few lines up, so the seed genuinely half-succeeded and reporting it
      // as a clean failure would under-count the part that worked.
      final shoppingResult = following == null
          ? await shoppingGenerator.generateForWeek(now)
          : await shoppingGenerator.generateForWeek(
              now,
              alsoWeeks: [followingMonday],
            );
      final shoppingFailed = shoppingResult == null;
      final shoppingItems = shoppingResult?.itemCount ?? 0;

      _analytics?.logEvent(
        name: AnalyticsEvents.onboardingMenuSeeded,
        parameters: {
          'menuEntries': placed,
          'shoppingItems': shoppingItems,
          'shoppingFailed': shoppingFailed,
        },
      );
      AppLogger.info(
        shoppingFailed
            ? 'Seeded sample menu: $placed entries, shopping list FAILED'
            : 'Seeded sample menu: $placed entries, $shoppingItems shopping items',
      );
      return true;
    } catch (e) {
      AppLogger.warning('Failed to seed sample menu: $e');
      // Measured, not narrated. The seed stays silent to the user but must not
      // stay silent to us — this catch has
      // always swallowed, and since BUT-1962 made a refused save throw, a
      // permission failure lands here too rather than being lost a layer down.
      _analytics?.logEvent(name: AnalyticsEvents.onboardingMenuSeedFailed);
      return false;
    }
  }
}
