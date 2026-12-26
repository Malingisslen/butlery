// lib/viewmodels/hem/hem_leftover_dinner.dart
//
// An evening of leftovers on Hem (BUT-2540): whether those eating it can eat
// the dish, and "Byt rätt" for such an evening.
library;

import 'package:butlery/core/di/leftover_dinners_from_locator.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/services/menu/leftover_dinner_follow.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/shopping/cooked_portions.dart';
import 'package:butlery/viewmodels/hem/hem_dish_swap.dart';
import 'package:butlery/viewmodels/hem/hem_leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/leftover_evening_view.dart';
import 'package:butlery/viewmodels/menu/leftover_evenings.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

/// Another dish cooked instead of [day]'s leftovers, with what Ångra needs.
class HemLeftoverSwap extends HemDishSwap {
  const HemLeftoverSwap({
    required super.weekOf,
    required super.entryId,
    required super.from,
    required super.to,
    required this.day,
    required this.before,
  });

  final DayOfWeek day;

  /// The week the swap was made in.
  final WeeklyMenuPlan before;
}

/// The answer of a [HemLeftoverDinner.replace]; [swap] only when saved.
typedef HemEveningWrite = ({HemDishWrite write, HemLeftoverSwap? swap});

class HemLeftoverDinner {
  HemLeftoverDinner({
    required Recipe? Function(String recipeId) recipeById,
    Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? allergenScope,
    int? Function(WeeklyMenuPlan week) householdSize = leftoverHouseholdSize,
    this.replace,
    this.undo,
  }) : _householdSize = householdSize,
       _recipeById = recipeById,
       _allergenScope = allergenScope;

  /// Reads the allergens as the calendar does and writes through [weeks].
  factory HemLeftoverDinner.over(
    WeeklyMenuPlanService weeks, {
    required Recipe? Function(String recipeId) recipeById,
    required UserProfile? Function() profile,
    LeftoverEvenings? evenings,
  }) => HemLeftoverDinner(
    recipeById: recipeById,
    allergenScope: MealAllergenScope.resolveFromLocator,
    replace: (shown, evening, to) => hemReplaceEvening(
      weeks,
      shown,
      evening,
      to,
      recipeById: recipeById,
      profile: profile,
      evenings: evenings,
    ),
    undo: (swap) => hemUndoEvening(weeks, swap),
  );

  final int? Function(WeeklyMenuPlan week) _householdSize;
  final Recipe? Function(String recipeId) _recipeById;
  final Future<MealAllergenScope> Function(WeeklyMenuPlan plan)? _allergenScope;

  final Future<HemEveningWrite> Function(
    WeeklyMenuPlan shown,
    LeftoverEveningView evening,
    Recipe to,
  )?
  replace;

  final Future<HemDishWrite> Function(HemLeftoverSwap swap)? undo;

  /// The scope last read, and the week it was read for.
  ({WeeklyMenuPlan plan, MealAllergenScope? scope})? _judged;
  int _reads = 0;

  /// [day]'s evening of [plan], its allergens read afresh. An unreadable
  /// answer leaves the evening unjudged.
  Future<LeftoverEveningView?> read(WeeklyMenuPlan plan, DayOfWeek day) async {
    final turn = ++_reads;
    MealAllergenScope? scope;
    try {
      scope = await _allergenScope?.call(plan);
    } catch (e) {
      AppLogger.warning('Hem leftovers not judged (${e.runtimeType})');
    }
    // A slow earlier read must not put the older allergens back.
    if (turn == _reads) _judged = (plan: plan, scope: scope);
    return seen(plan, day);
  }

  /// How many portions [entry] is cooked in when leftovers come from it.
  int? batchOf(
    WeeklyMenuPlan? plan,
    WeeklyMenuPlanEntry? entry,
    Recipe recipe,
  ) => plan == null || entry == null
      ? null
      : leftoverBatchPortions(
          plan,
          entry,
          recipe,
          householdSize: _householdSize(plan),
        );

  /// [shown] judged again from memory; null when it says the same. An edit of
  /// the recipe can change what the dish contains.
  LeftoverEveningView? changed(
    WeeklyMenuPlan? plan,
    LeftoverEveningView shown,
  ) {
    final now = seen(plan, shown.day);
    return now?.verdict == shown.verdict && identical(now?.recipe, shown.recipe)
        ? null
        : now;
  }

  /// [read] from memory, for when the library changes after the week is read.
  LeftoverEveningView? seen(WeeklyMenuPlan? plan, DayOfWeek day) {
    final judged = _judged;
    return LeftoverEveningView.judgedBy(
      judged != null && identical(judged.plan, plan) ? judged.scope : null,
      plan,
      day,
      recipeFor: _recipeById,
    );
  }
}

/// Cooks [to] on [evening]'s day instead of the leftovers, on the week read
/// fresh. Nothing is written when the evening is no longer the one [shown].
/// Throws when the save is refused.
Future<HemEveningWrite> hemReplaceEvening(
  WeeklyMenuPlanService service,
  WeeklyMenuPlan shown,
  LeftoverEveningView evening,
  Recipe to, {
  required Recipe? Function(String recipeId) recipeById,
  required UserProfile? Function() profile,
  LeftoverEvenings? evenings,
}) async {
  final read = await service.readWeek(shown.weekStartDate);
  if (read.readFailed) return (write: HemDishWrite.readFailed, swap: null);
  final before = read.plan;
  final day = evening.day;
  final dish = before.leftoverDishAt(day);
  if (dish == null ||
      dish.recipeId != evening.dish?.recipeId ||
      before.leftoverEvenings[day]!.fromDay != evening.fromDay) {
    return (write: HemDishWrite.changed, swap: null);
  }
  final cooked = service.addEntry(
    plan: before.withoutBox((day: day, slot: MealSlot.middag)),
    day: day,
    slot: MealSlot.middag,
    recipe: to,
  );
  final entry = cooked.entryAt(day, MealSlot.middag);
  if (entry == null) return (write: HemDishWrite.changed, swap: null);
  await service.save(
    await hemSettled(
      evenings,
      before: before,
      after: cooked,
      opened: const {},
      profile: profile,
      recipeById: recipeById,
    ),
  );
  return (
    write: HemDishWrite.saved,
    swap: HemLeftoverSwap(
      weekOf: before.weekStartDate,
      entryId: entry.id,
      from: HemDish(
        recipeId: dish.recipeId,
        title: evening.title ?? dish.recipeTitle,
        imageUrl: dish.recipeImageUrl,
      ),
      to: HemDish(
        recipeId: to.id,
        title: to.title,
        imageUrl: to.primaryImageUrl,
      ),
      day: day,
      before: before,
    ),
  );
}

/// The leftovers back on [swap]'s day. Only while its dish is still there and
/// the evening would stand as it did: the same middag behind it and the same
/// people eating. Throws when the save is refused.
Future<HemDishWrite> hemUndoEvening(
  WeeklyMenuPlanService service,
  HemLeftoverSwap swap,
) async {
  final read = await service.readWeek(swap.weekOf);
  if (read.readFailed) return HemDishWrite.readFailed;
  final week = read.plan;
  final there = week.entryAt(swap.day, MealSlot.middag);
  if (there?.id != swap.entryId || there?.recipeId != swap.to.recipeId) {
    return HemDishWrite.changed;
  }
  final box = swap.before.leftoverEvenings[swap.day]!;
  final back = LeftoverDinnerFollow.afterMerge(
    week.withBox((day: swap.day, slot: MealSlot.middag), box),
    mine: swap.before,
    theirs: week,
  );
  if (!back.leftoverEvenings.containsKey(swap.day)) return HemDishWrite.changed;
  await service.save(back);
  return HemDishWrite.saved;
}
