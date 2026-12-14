// lib/viewmodels/menu/week_entry_choices.dart

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

/// BUT-2483: the week view-model's hand on [EntryChoiceWriter]. What each
/// meal avoids comes from the allergen scope already in memory, so a week
/// shown before any scope has been read gets no choices and its dishes read
/// as the recipe is written.
class WeekEntryChoices {
  const WeekEntryChoices({
    required Recipe? Function(String recipeId) recipeFor,
    required MealAllergenScope? Function(WeeklyMenuPlan plan) scopeFor,
  }) : _recipeFor = recipeFor,
       _scopeFor = scopeFor;

  final Recipe? Function(String recipeId) _recipeFor;
  final MealAllergenScope? Function(WeeklyMenuPlan plan) _scopeFor;

  /// [next] as it is to be shown and saved, with choices on the dishes that
  /// are new since [previous] or have another recipe there, made against
  /// what each meal avoids and [wish], the allergens of a week's wish.
  WeeklyMenuPlan apply(
    WeeklyMenuPlan next,
    WeeklyMenuPlan? previous, {
    Set<String> wish = const {},
  }) {
    final scope = _scopeFor(next);
    if (scope == null) return next;
    return EntryChoiceWriter.apply(
      next,
      previous: previous,
      recipeFor: _recipeFor,
      avoidedAt: wish.isEmpty
          ? scope.prefsAt
          : (day, slot) {
              final meal = scope.prefsAt(day, slot);
              return meal.copyWith(
                trackedAllergens: {...meal.trackedAllergens, ...wish},
              );
            },
    );
  }

  /// BUT-2483 D2: [next] without each dish that is new since [previous] or
  /// has another recipe there, holds one of [recipeIds], and is not safe as
  /// cooked at its own meal for what that meal avoids and [wish]
  /// ([MealAllergenScope.entrySafeWith]). [recipeIds] are dishes a
  /// suggestion took only because a choice makes them free, so they stay
  /// only where that choice is saved on the dish; with no scope in memory,
  /// or the recipe not loaded, every one of them goes. [removed] lists the
  /// dishes taken out; [plan] is [next] itself when there are none.
  ({WeeklyMenuPlan plan, List<WeeklyMenuPlanEntry> removed}) keepChosen(
    WeeklyMenuPlan next,
    WeeklyMenuPlan? previous, {
    required Set<String> recipeIds,
    Set<String> wish = const {},
  }) {
    const none = <WeeklyMenuPlanEntry>[];
    if (recipeIds.isEmpty) return (plan: next, removed: none);
    final scope = _scopeFor(next);
    final recipeBefore = {
      for (final e in previous?.entries ?? none) e.id: e.recipeId,
    };
    final kept = <WeeklyMenuPlanEntry>[];
    final removed = <WeeklyMenuPlanEntry>[];
    for (final entry in next.entries) {
      final judged =
          recipeIds.contains(entry.recipeId) &&
          recipeBefore[entry.id] != entry.recipeId;
      final recipe = judged ? _recipeFor(entry.recipeId) : null;
      if (!judged ||
          (scope != null &&
              recipe != null &&
              scope.entrySafeWith(recipe, entry, wish))) {
        kept.add(entry);
      } else {
        removed.add(entry);
      }
    }
    if (removed.isEmpty) return (plan: next, removed: none);
    return (plan: next.copyWith(entries: kept), removed: removed);
  }

  /// See [EntryChoiceWriter.withoutChoice].
  WeeklyMenuPlan withoutChoice(
    WeeklyMenuPlan plan,
    String entryId,
    int ingredientIndex,
  ) => EntryChoiceWriter.withoutChoice(plan, entryId, ingredientIndex);

  /// See [EntryChoiceWriter.withChoice].
  WeeklyMenuPlan withChoice(
    WeeklyMenuPlan plan,
    String entryId,
    EntryVariant variant,
  ) => EntryChoiceWriter.withChoice(plan, entryId, variant);

  /// The first choice [entry] still carries, as the calendar words it, or
  /// null when it has none or its recipe is not loaded.
  EntryChoiceNote? noteFor(WeeklyMenuPlanEntry entry) {
    if (entry.variants.isEmpty) return null;
    final recipe = _recipeFor(entry.recipeId);
    if (recipe == null) return null;
    for (final variant in EntryChoices.current(recipe, entry.variants)) {
      final line = EntryChoices.lineAt(recipe, variant.ingredientIndex);
      if (line == null) continue;
      final original = line.alternatives.first.name;
      if (original == variant.chosen) continue;
      return EntryChoiceNote(variant: variant, original: original);
    }
    return null;
  }
}

/// A dish's choice as the row under it says it: [variant].chosen "i stället
/// för" [original]; taking it back writes the line as the recipe has it.
class EntryChoiceNote {
  const EntryChoiceNote({required this.variant, required this.original});

  final EntryVariant variant;
  final String original;
}
