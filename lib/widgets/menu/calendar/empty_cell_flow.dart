/// What a tap on an empty lunch or dinner place does: the sheet with a wish
/// field and three suggestions, then the full recipe search when asked for.
/// Övrigt and a week not yet loaded keep the plain recipe search.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/services/menu/meal_slot_mapper.dart';
import 'package:butlery/services/menu/parser/code_lexicon_provider.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/menu/week_wish.dart';
import 'package:butlery/services/search/typed_wish.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/party/party_entry.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/calendar/free_place_sheet.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';
import 'package:butlery/widgets/menu/day_suggestion_sheet.dart';

/// [place] puts the picked dishes on the place after the usual allergen
/// confirmation; [openLunchbox] opens the lunchbox editor. A party (BUT-2546)
/// passes [forParty], and for its dessert also [title], [only] and the
/// [pickSlot] the suggestions are drawn for.
Future<void> showEmptyCellFlow(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required Future<void> Function(List<Recipe> picked) place,
  required Future<void> Function() openLunchbox,
  @visibleForTesting Future<List<Recipe>> Function()? readPool,
  bool forParty = false,
  String? title,
  bool Function(Recipe recipe)? only,
  MealSlot? pickSlot,
}) async {
  final plan = vm.plan;
  final meal = title ?? mealName(context, slot);
  Future<void> search() async {
    final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
      context,
      categoryName: meal,
      onLunchbox: slot == MealSlot.lunch ? openLunchbox : null,
    );
    if (picked == null || picked.isEmpty || !context.mounted) return;
    await place(picked);
  }

  if (slot.isMulti || plan == null) return search();

  // What the person types here wins over the week's diet and time, never over
  // what the week was to be without.
  var wish = WeekWish.none;
  var lexicon = CodeLexiconProvider.lexicon;
  var preference = DayPreference.none;
  Future<List<Recipe>> loadPool() async {
    wish = await weekWishOf(plan);
    lexicon = await _wishLexicon();
    final pool = await (readPool ?? DaySuggestionSheet.readPool)();
    preference = await dayPreferenceOf(plan, wish, pool: pool);
    return [
      for (final r in pool)
        if (wish.keepsOut(r) &&
            PartyNeedsVerdict.allows(plan, r, day, slot) &&
            (only?.call(r) ?? true))
          r,
    ];
  }

  List<Recipe> choose(Iterable<Recipe> pool, int count) =>
      DaySuggestionPicker.pick(
        pool: pool.toList(),
        plan: plan,
        day: day,
        slot: pickSlot ?? slot,
        now: clock.now(),
        count: count,
        preference: preference,
      );
  // Among the dishes the person's own words allow, the ones that also follow
  // the week's diet and time come first.
  List<Recipe> picks(List<Recipe> pool, {bool typed = false}) {
    final first = choose(pool.where((r) => wish.fits(r, slot)), 3);
    if (!typed || first.length == 3) return first;
    return [
      ...first,
      ...choose(pool.where((r) => !first.contains(r)), 3 - first.length),
    ];
  }

  // The pool holds only what is safe, so a dish in it was left out for another
  // reason, and the text must not call it unsafe.
  final l10n = context.l10n;
  String whyNone(List<Recipe> pool) {
    final inWeek = {for (final e in plan.entries) e.recipeId};
    final safe = pool.where(
      (r) => fitsMealSlot(r.mealType, (pickSlot ?? slot).name),
    );
    if (safe.isEmpty) return l10n.partyNoSafeSuggestions;
    return safe.every((r) => inWeek.contains(r.id))
        ? l10n.partySafeAllInWeek
        : l10n.partySafeOffWish;
  }

  final result = await showButlerySheet<EmptyCellResult>(
    context: context,
    builder: (_) => FreePlaceSheet(
      title: title ?? context.l10n.weeklyMealEmptyTitle(meal),
      emptyText: forParty ? whyNone : null,
      failedText: forParty ? context.l10n.partySuggestionsFailed : null,
      subtitle: context.l10n.weeklyMealSheetSubtitle(
        toBeginningOfSentenceCase(day.displayLabel),
        meal,
      ),
      showLunchbox: slot == MealSlot.lunch,
      loadPool: loadPool,
      picks: picks,
      readWish: (text) => TypedWish.read(text, lexicon),
    ),
  );
  if (!context.mounted || result == null) return;
  final pick = result.pick;
  if (pick != null) {
    await place([pick]);
    if (!context.mounted) return;
    _offerUndo(context, vm, day, slot, pick);
    return;
  }
  switch (result.action!) {
    case EmptyCellAction.lunchbox:
      await openLunchbox();
    case EmptyCellAction.search:
      await search();
  }
}

/// The words the week's own wish is read with; the built-in ones when the
/// rest cannot be loaded.
Future<Lexicon> _wishLexicon() async {
  try {
    return await ServiceLocator.get<LexiconProvider>().load();
  } catch (e) {
    AppLogger.warning('Empty place: lexicon unreadable (${e.runtimeType})');
    return CodeLexiconProvider.lexicon;
  }
}

/// Only offered when the dish really landed, since a declined allergen
/// confirmation or a refused write leaves the place empty.
void _offerUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  Recipe recipe,
) {
  final placed = vm
      .entriesAt(day, slot)
      .where((e) => e.recipeId == recipe.id)
      .firstOrNull;
  if (placed == null) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealEmptyPlacedUndo(
      recipe.title,
      day.displayLabel,
      mealName(context, slot),
    ),
    onUndo: () => unawaited(vm.removeEntry(placed.id)),
  );
}

/// Puts what the recipe search returned on the tapped place.
Future<void> placePicked(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  List<Recipe> picked,
) async {
  // Only the recipes that will actually be placed are checked, in one
  // dialog, before the first assign.
  final toAdd = slot.isMulti ? picked : [picked.first];
  if (!await confirmManualAdd(
        context,
        toAdd,
        guestNeeds: guestNeedsAt(vm, day, slot),
      ) ||
      !context.mounted) {
    return;
  }
  // For lunch/middag take the first; for övrigt accept all and queue them.
  if (slot.isMulti) {
    for (final recipe in toAdd) {
      // Stop at the first refusal: each further write clears the error the
      // user needs to read.
      if (!await vm.assignRecipe(day: day, slot: slot, recipe: recipe)) break;
    }
  } else {
    await vm.assignRecipe(day: day, slot: slot, recipe: picked.first);
  }
}
