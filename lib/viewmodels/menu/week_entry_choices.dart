// lib/viewmodels/menu/week_entry_choices.dart

import 'package:clock/clock.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/dish_portions.dart';
import 'package:butlery/services/menu/entry_choice_writer.dart';
import 'package:butlery/services/menu/entry_choices.dart';
import 'package:butlery/viewmodels/menu/household_choice_sources.dart';
import 'package:butlery/viewmodels/menu/meal_allergen_scope.dart';

/// BUT-2483: the week view-model's hand on [EntryChoiceWriter]. What each
/// meal avoids comes from the allergen scope already in memory, so a week
/// shown before any scope has been read gets no choices and its dishes read
/// as the recipe is written.
///
/// A household week (H-56/H-57) takes its choices only from the household's
/// sources in memory ([HouseholdChoiceSnapshot]), never from the scope or the
/// wish; with none read it gets no choices.
class WeekEntryChoices {
  const WeekEntryChoices({
    required Recipe? Function(String recipeId) recipeFor,
    required MealAllergenScope? Function(WeeklyMenuPlan plan) scopeFor,
    HouseholdChoiceSnapshot? Function(WeeklyMenuPlan plan)? householdFor,
    PortionHousehold? Function(WeeklyMenuPlan plan)? portionsFor,
  }) : _portionsFor = portionsFor,
       _recipeFor = recipeFor,
       _scopeFor = scopeFor,
       _householdFor = householdFor;

  final Recipe? Function(String recipeId) _recipeFor;
  final MealAllergenScope? Function(WeeklyMenuPlan plan) _scopeFor;
  final HouseholdChoiceSnapshot? Function(WeeklyMenuPlan plan)? _householdFor;
  final PortionHousehold? Function(WeeklyMenuPlan plan)? _portionsFor;

  /// [plan] without the swaps on one person's portion for a need nobody has
  /// any more, while that is freshly read.
  WeeklyMenuPlan _withoutGonePortions(WeeklyMenuPlan plan) {
    final portions = _portionsFor?.call(plan);
    final readAt = portions?.readAt;
    return readAt == null ||
            clock.now().difference(readAt) > HouseholdChoiceSources.ttl
        ? plan
        : EntryChoiceWriter.withoutGonePortions(plan, portions!.explains);
  }

  /// [next] as it is to be shown and saved, with choices on the dishes that
  /// are new since [previous] or have another recipe there, made against
  /// what each meal avoids and [wish], the allergens of a week's wish. On a
  /// household week, a choice neither a source nor a party's guests explain is
  /// taken away first, only while the sources are fresh
  /// ([HouseholdChoiceSnapshot.isFresh]).
  WeeklyMenuPlan apply(
    WeeklyMenuPlan next,
    WeeklyMenuPlan? previous, {
    Set<String> wish = const {},
  }) => _withChoices(_withoutGonePortions(next), previous, wish: wish);

  WeeklyMenuPlan _withChoices(
    WeeklyMenuPlan next,
    WeeklyMenuPlan? previous, {
    required Set<String> wish,
  }) {
    if (next.householdId != null) {
      final household = _householdFor?.call(next);
      if (household == null) return next;
      final avoided = household.avoided;
      return EntryChoiceWriter.apply(
        household.isFresh
            ? EntryChoiceWriter.withoutUnexplained(
                next,
                avoided: avoided,
                recipeFor: _recipeFor,
              )
            : next,
        previous: previous,
        recipeFor: _recipeFor,
        avoidedAt: (_, _) => avoided,
      );
    }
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
              scope.entrySafeWith(recipe, entry, wish, plan: next))) {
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

  /// The first choice [entry] still carries, as the calendar words it, with
  /// how many more it has, or null when it has none or its recipe is not
  /// loaded. On a household [plan] a choice shows only while a current source
  /// explains it, with who it is for. The count is of every other choice the
  /// recipe page tells the cook to follow, whoever it was made for.
  EntryChoiceNote? noteFor(WeeklyMenuPlanEntry entry, {WeeklyMenuPlan? plan}) {
    if (entry.variants.isEmpty) return null;
    final household = plan?.householdId == null
        ? null
        : _householdFor?.call(plan!);
    if (plan?.householdId != null && household == null) return null;
    final recipe = _recipeFor(entry.recipeId);
    if (recipe == null) return null;
    for (final variant in EntryChoices.current(recipe, entry.variants)) {
      final line = EntryChoices.lineAt(recipe, variant.ingredientIndex);
      if (line == null) continue;
      final original = line.alternatives.first.name;
      if (original == variant.chosen) continue;
      final who = household?.whoFor(variant.reasonKey);
      if (household != null && who == null) continue;
      return EntryChoiceNote(
        variant: variant,
        original: original,
        who: who,
        more: EntryChoices.picksToCook(
          recipe,
          entry.variants,
        ).keys.where((i) => i != variant.ingredientIndex).length,
      );
    }
    return null;
  }
}

/// A dish's choice as the row under it says it: [variant].chosen "i stället
/// för" [original], or on a household week [variant].chosen "åt" [who];
/// taking it back writes the line as the recipe has it.
class EntryChoiceNote {
  const EntryChoiceNote({
    required this.variant,
    required this.original,
    this.who,
    this.more = 0,
  });

  final EntryVariant variant;
  final String original;
  final HouseholdChoiceWho? who;

  /// How many other choices the dish needs just as much.
  final int more;
}
