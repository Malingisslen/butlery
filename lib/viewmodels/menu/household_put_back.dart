import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/party_merge.dart';

/// "Lägg tillbaka" after a refused Ångra on a household week: the old dishes
/// laid on the week as it is now, never over what someone else put there.
typedef PutBack = ({
  WeeklyMenuPlan plan,
  List<Recipe> recipes,
  List<String> pending,
});

abstract final class HouseholdPutBack {
  /// Ångra after "Rensa veckan" on a household week: [cleared] laid back on
  /// [current], or null when a dish or box now stands at a meal one of them
  /// stood at. Only a change at those meals refuses it; any other change
  /// made since stays. [parties] are the cleared ones, and their needs join
  /// those of a party made on the same day since.
  static WeeklyMenuPlan? restoreOnTop(
    WeeklyMenuPlan current,
    List<WeeklyMenuPlanEntry> cleared, {
    WeekParties? parties,
  }) {
    if (cleared.any((e) => current.isOccupied(e.day, e.slot))) return null;
    final back = parties == null
        ? current
        : PartyMerge.onTop(current.copyWith(parties: parties), current);
    return back.copyWith(
      entries: withoutStrayCourses([
        ...back.entries,
        ...cleared,
      ], back.parties),
    );
  }

  /// [entries] on [plan]. A dish whose id stands elsewhere in the week was
  /// moved by someone, and one whose id stands at its meal with its recipe is
  /// back already: both are left alone. A dish whose meal is free goes back.
  /// A dish whose meal someone else filled, or changed to another recipe,
  /// goes to the tray once per recipe: `recipes` when this device holds the recipe, else its
  /// id in `pending`. [inTray] are the ids the tray holds already. [parties]
  /// come back first, or their courses would go back as ordinary dishes.
  static PutBack onTop(
    WeeklyMenuPlan plan,
    List<WeeklyMenuPlanEntry> entries, {
    required Set<String> inTray,
    required Recipe? Function(String id) recipeFor,
    WeekParties? parties,
  }) {
    var next = parties == null
        ? plan
        : PartyMerge.onTop(plan.copyWith(parties: parties), plan);
    final recipes = <Recipe>[], pending = <String>[];
    for (final e in entries) {
      final there = next.entries.where((x) => x.id == e.id).firstOrNull;
      final moved =
          there != null && (there.day != e.day || there.slot != e.slot);
      if (moved || there?.recipeId == e.recipeId) continue;
      if (there != null ||
          (!e.slot.isMulti && next.isOccupied(e.day, e.slot))) {
        if (!inTray.add(e.recipeId)) continue;
        final recipe = recipeFor(e.recipeId);
        recipe == null ? pending.add(e.recipeId) : recipes.add(recipe);
        continue;
      }
      next = next.copyWith(
        entries: [...next.entries, PartyEdits.fitted(next, e)],
      );
    }
    return (plan: next, recipes: recipes, pending: pending);
  }

  /// [week] without the [entries] an Ångra laid back, and without the parties
  /// that came with them: those in none of the weeks [standing].
  static WeeklyMenuPlan takenOff(
    WeeklyMenuPlan week,
    List<WeeklyMenuPlanEntry> entries, {
    required List<WeeklyMenuPlan> standing,
  }) {
    final laidBack = {for (final e in entries) e.id};
    return week.copyWith(
      entries: [...week.entries.where((e) => !laidBack.contains(e.id))],
      parties: week.partiesWhere(
        (day) => standing.any((w) => w.isPartyOn(day)),
      ),
      updatedAt: week.updatedAt,
    );
  }
}
