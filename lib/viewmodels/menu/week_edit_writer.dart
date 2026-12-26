import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/menu/week_edit_applied.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

/// The writes behind "Vad vill du ändra?" and their Ångra. A dish that is an
/// evening of leftovers (BUT-2540) has no entry of its own in the week, so it
/// goes the evening's own way and is taken back by rewinding the week.
abstract final class WeekEditWriter {
  static Future<SwapApplied?> swap(
    WeeklyMenuPlanViewModel week,
    WeeklyMenuPlanEntry dish,
    Recipe to,
  ) async {
    if (_isEvening(week, dish)) {
      final rewind = await week.replaceLeftoverEvening(dish.day, to);
      return rewind == null
          ? null
          : SwapApplied(old: dish, to: to, rewind: rewind);
    }
    final ok = await week.replaceEntryRecipe(
      entryId: dish.id,
      recipeId: to.id,
      recipeTitle: to.title,
    );
    return ok ? SwapApplied(old: dish, to: to) : null;
  }

  static Future<RemoveApplied?> remove(
    WeeklyMenuPlanViewModel week,
    WeeklyMenuPlanEntry dish,
  ) async {
    if (_isEvening(week, dish)) {
      final rewind = await week.removeLeftoverEvening(dish.day);
      return rewind == null
          ? null
          : RemoveApplied(old: dish, boxes: const {}, rewind: rewind);
    }
    final boxes = week.boxesMadeFrom(dish);
    final ok = await week.removeEntry(dish.id);
    return ok ? RemoveApplied(old: dish, boxes: boxes) : null;
  }

  /// True when the week was written back.
  static Future<bool> undo(
    WeeklyMenuPlanViewModel week,
    WeekEditApplied applied,
  ) => switch (applied) {
    SwapApplied(:final rewind?) ||
    RemoveApplied(:final rewind?) => week.rewindWeek(rewind),
    SwapApplied(:final old) => week.replaceEntryRecipe(
      entryId: old.id,
      recipeId: old.recipeId,
      recipeTitle: old.recipeTitle,
      recipeImageUrl: old.recipeImageUrl,
      variants: old.variants,
    ),
    RemoveApplied(:final old, :final boxes) => week.restoreEntry(
      old,
      lunchboxes: boxes,
    ),
    CountApplied(:final day, :final slot, :final before) => week.setEaterCount(
      day,
      slot,
      before,
    ),
  };

  static bool _isEvening(
    WeeklyMenuPlanViewModel week,
    WeeklyMenuPlanEntry dish,
  ) => week.plan?.leftoverDishAt(dish.day)?.id == dish.id;
}
