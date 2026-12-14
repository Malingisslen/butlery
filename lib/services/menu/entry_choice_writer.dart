/// BUT-2483: the alternatives the app picks on a dish's choice lines ("smör
/// eller margarin") when the dish is put in a person's own week.
///
/// Pure functions, no IO: the recipes and what each meal avoids come in from
/// memory, so picking costs no read and no AI. Nothing here decides safety;
/// the calendar's verdict is always worked out from the recipe.
library;

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/services/tagging/allergen_verdict.dart';
import 'package:butlery/services/tagging/household_choice_verdict.dart';

abstract final class EntryChoiceWriter {
  /// [next] with automatic choices on each dish that is new since [previous]
  /// or has another recipe there, and carries no variants. A dish that stood
  /// in [previous] with the same recipe keeps its variants as they are, none
  /// included, so taking a choice away holds.
  ///
  /// [avoidedAt] is what the people eating a meal avoid. The week never
  /// holds more than [kMaxWeekVariants]: a dish past that gets none.
  /// Returns [next] itself when nothing was added, and always for a
  /// household week, which does not store variants.
  static WeeklyMenuPlan apply(
    WeeklyMenuPlan next, {
    required WeeklyMenuPlan? previous,
    required Recipe? Function(String recipeId) recipeFor,
    required UserAllergenPreferences Function(DayOfWeek day, MealSlot slot)
    avoidedAt,
  }) {
    if (next.householdId != null) return next;
    final recipeBefore = {
      for (final e in previous?.entries ?? const <WeeklyMenuPlanEntry>[])
        e.id: e.recipeId,
    };
    bool fresh(WeeklyMenuPlanEntry e) =>
        e.variants.isEmpty && recipeBefore[e.id] != e.recipeId;
    var room = kMaxWeekVariants;
    for (final e in next.entries) {
      if (!fresh(e)) room -= e.variants.length;
    }
    var added = false;
    final entries = <WeeklyMenuPlanEntry>[];
    for (final entry in next.entries) {
      final recipe = room > 0 && fresh(entry)
          ? recipeFor(entry.recipeId)
          : null;
      final avoided = recipe == null ? null : avoidedAt(entry.day, entry.slot);
      final picks = recipe == null || avoided == null
          ? const <EntryVariant>[]
          : choicesFor(
              recipe,
              allergens: avoided.trackedAllergens,
              diets: avoided.trackedDietary,
            ).take(room).toList();
      if (picks.isEmpty) {
        entries.add(entry);
        continue;
      }
      room -= picks.length;
      added = true;
      entries.add(entry.copyWith(variants: List.unmodifiable(picks)));
    }
    return added ? next.copyWith(entries: entries) : next;
  }

  /// The choices that make [recipe] "fritt med val" for someone avoiding
  /// [allergens] and [diets], one per line, in line order: the alternative
  /// [AllergenVerdict.forHousehold] picked, for the allergen it serves
  /// before any diet, the first key in sort order. Empty when no key reads
  /// [ChoiceVerdict.freeWithChoice].
  static List<EntryVariant> choicesFor(
    Recipe recipe, {
    required Set<String> allergens,
    required Set<String> diets,
  }) {
    if (allergens.isEmpty && diets.isEmpty) return const [];
    final verdict = AllergenVerdict.forHousehold(
      recipe,
      allergens: allergens,
      diets: diets,
    );
    final picks = <int, LineAlternative>{};
    final reasons = <int, String>{};
    void collect(Map<String, KeyChoiceVerdict> byKey) {
      for (final key in byKey.keys.toList()..sort()) {
        final answer = byKey[key]!;
        if (answer.verdict != ChoiceVerdict.freeWithChoice) continue;
        for (final MapEntry(key: index, value: pick) in answer.picks.entries) {
          picks[index] = pick;
          reasons.putIfAbsent(index, () => key);
        }
      }
    }

    collect(verdict.allergens);
    collect(verdict.diets);
    final variants = <EntryVariant>[];
    for (final index in picks.keys.toList()..sort()) {
      final line = EntryChoices.lineAt(recipe, index);
      if (line == null) continue;
      final variant = EntryVariant(
        ingredientIndex: index,
        lineHash: line.hash,
        chosen: picks[index]!.name,
        reasonKey: reasons[index],
        auto: true,
      );
      if (variant.isWithinBounds) variants.add(variant);
    }
    return variants;
  }

  /// [plan] with the choice on [entryId]'s line [ingredientIndex] taken
  /// away, so the dish reads as the recipe is written. Returns [plan] itself
  /// when that dish has no choice on that line.
  static WeeklyMenuPlan withoutChoice(
    WeeklyMenuPlan plan,
    String entryId,
    int ingredientIndex,
  ) {
    final at = plan.entries.indexWhere((e) => e.id == entryId);
    if (at < 0) return plan;
    final entry = plan.entries[at];
    final kept = [
      for (final v in entry.variants)
        if (v.ingredientIndex != ingredientIndex) v,
    ];
    if (kept.length == entry.variants.length) return plan;
    final entries = List<WeeklyMenuPlanEntry>.of(plan.entries);
    entries[at] = entry.copyWith(variants: List.unmodifiable(kept));
    return plan.copyWith(entries: entries);
  }

  /// [plan] with [variant] on [entryId], in place of any choice that dish has
  /// on the same line: the way back from [withoutChoice] (Ångra). Returns
  /// [plan] itself when the dish is gone or the variant is out of bounds.
  static WeeklyMenuPlan withChoice(
    WeeklyMenuPlan plan,
    String entryId,
    EntryVariant variant,
  ) {
    final at = plan.entries.indexWhere((e) => e.id == entryId);
    if (at < 0 || !variant.isWithinBounds) return plan;
    final entry = plan.entries[at];
    final kept = [
      for (final v in entry.variants)
        if (v.ingredientIndex != variant.ingredientIndex) v,
      variant,
    ]..sort((a, b) => a.ingredientIndex.compareTo(b.ingredientIndex));
    final elsewhere = plan.entries
        .where((e) => e.id != entryId)
        .fold<int>(0, (sum, e) => sum + e.variants.length);
    if (elsewhere + kept.length > kMaxWeekVariants) return plan;
    final entries = List<WeeklyMenuPlanEntry>.of(plan.entries);
    entries[at] = entry.copyWith(variants: List.unmodifiable(kept));
    return plan.copyWith(entries: entries);
  }
}
