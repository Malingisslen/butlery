import 'package:butlery/models/menu/week_admission.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';

/// The swaps a suggestion was made with, on their way into the week
/// (BUT-2488).
class SuggestedSwapFill {
  /// Of [made], those for the week of [householdId] (null for a person's
  /// own), and none unless swaps are [on].
  SuggestedSwapFill(
    Map<String, SuggestedSwap> made, {
    required String? householdId,
    required bool on,
    this.portions,
  }) : _swaps = {
         for (final MapEntry(:key, :value) in made.entries)
           if (on &&
               value.householdId == householdId &&
               (!value.onPortion || (portions?.on ?? false)))
             key: value,
       },
       _made = made.keys.toSet();

  final Map<String, SuggestedSwap> _swaps;
  final Set<String> _made;

  /// Who may get a swap on their own portion in this week.
  final PortionHousehold? portions;

  Set<String> get ids => _swaps.keys.toSet();

  /// [menu] without the dishes whose swap this week cannot take.
  Map<String, List<Recipe>> usable(Map<String, List<Recipe>> menu) {
    final lost = _made.difference(ids);
    if (lost.isEmpty) return menu;
    return {
      for (final MapEntry(:key, :value) in menu.entries)
        key: [
          for (final r in value)
            if (!lost.contains(r.id)) r,
        ],
    };
  }

  /// Waits until each dish of [menu] with a swap can be judged at once, which
  /// [keepFree] does inside the save.
  Future<void> ready(Map<String, List<Recipe>> menu) async {
    if (_swaps.isEmpty) return;
    for (final r in menu.values.expand((l) => l)) {
      final swap = _swaps[r.id];
      if (swap == null) continue;
      await SwappedDish.whenRead(r, swap.variants);
      if (!swap.onPortion) continue;
      for (final eater in portions?.eaters ?? const <PortionEater>[]) {
        await SwappedDish.whenRead(
          r,
          SwappedRows.withPortion(swap.variants, [
            for (final v in swap.variants)
              if (eater.avoids(v.reasonKey)) v,
          ]),
        );
      }
    }
  }

  /// [menu] as it is cooked, for placing it: a meal is judged on what is
  /// eaten there. Never to be saved.
  Map<String, List<Recipe>> cooked(Map<String, List<Recipe>> menu) =>
      _swaps.isEmpty
      ? menu
      : {
          for (final MapEntry(:key, :value) in menu.entries)
            key: [
              for (final r in value)
                if (_swaps[r.id] case final swap?)
                  SwappedDish.asCooked(r, swap.variants).recipe
                else
                  r,
            ],
        };

  /// [plan] with the swaps on its dishes in [newIds], as far as the week has
  /// room; [keepFree] takes out a dish left without its swap.
  WeeklyMenuPlan place(WeeklyMenuPlan plan, Set<String> newIds) {
    if (_swaps.isEmpty) return plan;
    var room = EntryChoiceWriter.maxVariantsOn(plan);
    for (final e in plan.entries) {
      room -= e.variants.length;
    }
    return plan.copyWith(
      entries: [
        for (final e in plan.entries)
          if (_swaps[e.recipeId]?.variants case final variants?
              when newIds.contains(e.id) &&
                  e.variants.isEmpty &&
                  variants.length <= room)
            () {
              room -= variants.length;
              return e.copyWith(variants: variants);
            }()
          else
            e,
      ],
    );
  }

  /// [plan] without the dishes in [newIds] that were taken with a swap and,
  /// as they now stand there, are not surely free of all they were taken as
  /// free of. Stricter than the calendar's marks: what a person lets through
  /// unchecked is not for the app to pick a swap on.
  ({WeeklyMenuPlan plan, List<WeeklyMenuPlanEntry> removed}) keepFree(
    WeeklyMenuPlan plan,
    Set<String> newIds,
    Recipe? Function(String recipeId) recipeFor,
  ) {
    bool stays(WeeklyMenuPlanEntry e) {
      final swap = _swaps[e.recipeId];
      if (swap == null || !newIds.contains(e.id)) return true;
      final recipe = recipeFor(e.recipeId);
      if (recipe == null || e.variants.isEmpty) return false;
      if (swap.onPortion) {
        return DishPortionRules.portionsFit(
          plan,
          e,
          recipe,
          portions!,
          swap.freeOf,
        );
      }
      return DishAdaptations.judgeCooked(
            SwappedDish.asCooked(recipe, e.variants),
            e.variants,
            swap.freeOf,
          ) ==
          AdaptedVerdict.free;
    }

    final removed = [
      for (final e in plan.entries)
        if (!stays(e)) e,
    ];
    return removed.isEmpty
        ? (plan: plan, removed: removed)
        : (
            plan: plan.copyWith(
              entries: [
                for (final e in plan.entries)
                  if (stays(e)) e,
              ],
            ),
            removed: removed,
          );
  }
}
