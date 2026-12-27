/// What a tap on a planned dish offers (meny-inkop step 5d): show the recipe,
/// say who eats, or move it to another day or meal, with Ångra after a move.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/cook_quick_pool.dart';
import 'package:butlery/services/menu/day_suggestion_picker.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/viewmodels/menu/adapt_dish_factory.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection_dialogs.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/menu/adapt/dish_swap_actions.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/cook_picker_sheet.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';
import 'package:butlery/widgets/menu/calendar/move_picker.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_row_meta.dart';
import 'package:butlery/widgets/menu/calendar/undo_or_offer.dart';
import 'package:butlery/widgets/menu/calendar/week_dish_link.dart';
import 'package:butlery/widgets/menu/calendar/week_wish_of.dart';
import 'package:butlery/widgets/menu/day_suggestion_sheet.dart';
import 'package:butlery/widgets/menu/manual_add_confirm.dart';

/// The rows for the dish at [day] / [slot]. Does nothing when the meal holds
/// no dish any more.
Future<void> showMealActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required DayOfWeek day,
  required MealSlot slot,
  required ValueChanged<WeeklyMenuPlanEntry> openRecipe,
  PresenceTapCallback? openPresence,
  @visibleForTesting Future<List<Recipe>> Function()? swapSuggestions,
  HouseholdWeekViewModel? household,
}) async {
  final at = vm.entriesAt(day, slot);
  if (at.isEmpty) return;
  return showEntryActions(
    context,
    vm: vm,
    entry: at.first,
    openRecipe: openRecipe,
    openPresence: openPresence,
    swapSuggestions: swapSuggestions,
    household: household,
  );
}

/// The same rows for one named dish, which an Övrigt place needs because it
/// holds several.
Future<void> showEntryActions(
  BuildContext context, {
  required WeeklyMenuPlanViewModel vm,
  required WeeklyMenuPlanEntry entry,
  required ValueChanged<WeeklyMenuPlanEntry> openRecipe,
  PresenceTapCallback? openPresence,
  @visibleForTesting Future<List<Recipe>> Function()? swapSuggestions,
  HouseholdWeekViewModel? household,
}) async {
  final (day, slot) = (entry.day, entry.meal);
  final title = vm.entryTitle(entry);
  final l10n = context.l10n;
  household?.markEntrySeen(entry);
  // A dish whose recipe this device cannot read has nothing to open, unless
  // it names its owner: then the household may have been given the recipe.
  final canOpen =
      household?.active != true ||
      vm.resolveForNavigation(entry.recipeId) != null ||
      (entry.recipeOwnerId?.isNotEmpty ?? false);
  final eaters = vm.eaterCountFor(day, slot);
  final dayLabel = toBeginningOfSentenceCase(day.displayLabel);
  final meal = mealName(context, slot);
  // An adult on a household week; a teen opens no dish sheet at all.
  final cookValue = household?.active == true && !household!.isTeen
      ? _cookValue(l10n, household, entry.cookId)
      : null;
  // Who may change the week's dish: everyone but a teen on a household week.
  final mayChange = !(household?.active == true && household!.isTeen);
  final swaps = entrySwaps(vm, entry);
  // A week that has passed shows its swaps and changes none.
  final plan = vm.plan;
  final open = plan != null && mayChangeDishes(plan, household);
  final on = open && dishSwapsOn;
  final found = vm.resolveForNavigation(entry.recipeId);
  final recipe = on || swaps.isNotEmpty ? found : null;
  final idle = idleSwaps(vm, entry, found);
  // Outside the builder, which runs again whenever the sheet is dragged. The
  // sheet disposes of it.
  final adapt = on && recipe != null
      ? newAdaptDishViewModel(
          recipe: recipe,
          variants: entry.variants,
          avoided: () => vm.avoidedAt(entry),
          meal: () => vm.portionMealAt(entry, recipe),
        )
      : null;
  final result = await showButlerySheet<DishSheetResult>(
    context: context,
    builder: (_) => DishSheet(
      title: title,
      subtitle: eaters == null
          ? l10n.weeklyMealSheetSubtitle(dayLabel, meal)
          : l10n.weeklyMealSheetSubtitleEaters(dayLabel, meal, eaters),
      showRecipe: canOpen,
      showWhoEats: openPresence != null,
      cookValue: cookValue,
      allergenLine: mealAllergenLine(context, vm, entry),
      swapBackTitle: _swapBackTitle(vm, entry),
      whoCanOpen: _whoCanOpen(l10n, vm, entry, household),
      swaps: swaps,
      idleSwaps: idle.shown,
      unnamedSwaps: found == null
          ? [for (final v in entry.variants.where(isDishSwap)) v.chosen]
          : const [],
      unnamedApart: found == null && entry.variants.any((v) => v.isPortionSwap),
      canChange: open,
      offerSaveOwn:
          mayChange &&
          dishSwapsOn &&
          recipe != null &&
          (swaps.isEmpty || swaps.any((s) => !s.onPortion)),
      adapt: adapt,
      loadSuggestions: swapSuggestions == null
          ? () => _swapSuggestions(vm, day, entry.slot, entry, household)
          : () async => SwapOffer(await swapSuggestions()),
    ),
  );
  if (!context.mounted || result == null) return;
  final swapTo = result.swapTo;
  if (swapTo != null) {
    await _swapDish(context, vm, entry, title, swapTo);
    return;
  }
  switch (result.action!) {
    case DishAction.recipe:
      openRecipe(entry);
    case DishAction.whoEats:
      openPresence?.call(day, slot);
    case DishAction.cook:
      await _pickCook(context, vm, household!, entry);
    case DishAction.swapBack:
      await swapBackWithUndo(context, vm, entry);
    case DishAction.search:
      await _replaceDish(context, vm, entry, title);
    case DishAction.move:
      await _moveDish(context, vm, entry, title);
    case DishAction.remove:
      await _removeDish(context, vm, entry, title);
    case DishAction.useSwaps:
      await useDishSwaps(
        context,
        vm,
        entry,
        recipe!,
        swaps: result.swaps,
        back: result.back,
        portionFor: result.portionFor,
      );
    case DishAction.removeSwaps:
      await removeDishSwaps(context, vm, entry, keep: idle.stored);
    case DishAction.removeIdleSwaps:
      await removeDishSwaps(context, vm, entry, only: idle.stored);
    case DishAction.saveOwn:
      await saveSwappedRecipe(
        context,
        recipe: recipe!,
        variants: entry.variants,
        avoided: () => vm.avoidedAt(entry),
      );
  }
}

/// A recipe the person is invited to stands in the household's week by name
/// only (BUT-2660): the owner can open it, when they live here, and nobody else.
String? _whoCanOpen(
  AppLocalizations l10n,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  HouseholdWeekViewModel? household,
) {
  final ownerId = vm.invitedOwnerIdOf(entry);
  if (ownerId == null) return null;
  for (final m in household?.roster ?? const <HouseholdRosterMember>[]) {
    if (m.isUser && m.memberId == ownerId && m.displayName.trim().isNotEmpty) {
      return l10n.weeklyMealSheetYouAndOwnerCanOpen(m.displayName.trim());
    }
  }
  return l10n.weeklyMealSheetOnlyYouCanOpen;
}

/// The dish "Byt tillbaka" would restore; null when the entry replaced none or
/// that recipe is not loaded (the swap back needs it for the allergen check).
String? _swapBackTitle(WeeklyMenuPlanViewModel vm, WeeklyMenuPlanEntry entry) {
  final id = entry.previousRecipeId;
  if (id == null || vm.resolveForNavigation(id) == null) return null;
  return previousTitleOf(vm, entry);
}

String _cookValue(
  AppLocalizations l10n,
  HouseholdWeekViewModel household,
  String? cookId,
) {
  if (cookId == null) return l10n.weeklyMealCookNobody;
  if (cookId == household.currentUserId) return l10n.weeklyMealCookYou;
  return household.nameOf(cookId) ?? l10n.weeklyMealCookNobody;
}

Future<void> _pickCook(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  HouseholdWeekViewModel household,
  WeeklyMenuPlanEntry entry,
) async {
  final plan = vm.plan;
  final locale = Localizations.localeOf(context).toString();
  final dayName = plan == null
      ? entry.day.displayLabel.toLowerCase()
      : DateFormat.EEEE(locale).format(
          plan.weekStartDate.add(Duration(days: entry.day.index)),
        );
  final pick = await showButlerySheet<CookPick>(
    context: context,
    builder: (_) => CookPickerSheet(
      dayName: dayName,
      roster: household.roster,
      currentUserId: household.currentUserId,
      currentCookId: entry.cookId,
    ),
  );
  if (pick == null) return;
  await vm.setEntryCook(entry.id, pick.cookId);
}

/// One middag for [day] from the same pool and rules as a dish's swaps; null
/// when the pool has none.
Future<Recipe?> suggestDinner(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  HouseholdWeekViewModel? household,
) async => (await _swapSuggestions(
  vm,
  day,
  MealSlot.middag,
  null,
  household,
)).dishes.firstOrNull;

/// Three dishes from the allergen-safe pool, picked by the same rules as the
/// empty-cell suggestions, all within the week's wish; quick ones when a child
/// cooks the dish.
Future<SwapOffer> _swapSuggestions(
  WeeklyMenuPlanViewModel vm,
  DayOfWeek day,
  MealSlot slot,
  WeeklyMenuPlanEntry? entry,
  HouseholdWeekViewModel? household,
) async {
  // A party's starter is stored as övrigt but eaten at the middag.
  final meal = entry?.meal ?? slot;
  final wish = await weekWishOf(vm.plan);
  final (:pool, :hidden) = await DaySuggestionSheet.readPoolWithHidden();
  const wanted = 3;
  final dishes = DaySuggestionPicker.pick(
    pool: cookQuickPool(
      pool: [
        for (final r in pool)
          if (wish.fits(r, meal) &&
              PartyNeedsVerdict.allows(vm.plan, r, day, meal))
            r,
      ],
      cookId: household?.active == true ? entry?.cookId : null,
      roster: household?.roster ?? const [],
    ),
    plan: vm.plan,
    day: day,
    slot: slot,
    now: clock.now(),
    count: wanted,
    preference: await dayPreferenceOf(
      vm.plan,
      wish,
      pool: pool,
      replacing: entry?.id,
    ),
  );
  return SwapOffer(
    dishes,
    shortfall: dishes.length >= wanted
        ? null
        : DishShortfall.count(
            hidden: hidden,
            pool: pool,
            meal: slot.name,
            fitsWish: (r) => wish.fits(r, meal),
            inWeekIds: {...?vm.plan?.entries.map((e) => e.recipeId)},
            // The dish being swapped is no answer to why there are few others.
            offered: {for (final r in dishes) r.id, ?entry?.recipeId},
          ),
  );
}

Future<void> _swapDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
  Recipe recipe,
) async {
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  await _applyReplacement(context, vm, entry, title, recipe);
}

Future<void> _replaceDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
) async {
  final picked = await RecipeSelectionDialogs.showMenuRecipeSelector(
    context,
    categoryName: mealName(context, entry.slot),
  );
  if (!context.mounted || picked == null || picked.isEmpty) return;
  final recipe = picked.first;
  if (recipe.id == entry.recipeId) return;
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  await _applyReplacement(context, vm, entry, title, recipe);
}

/// "Byt tillbaka" from the week list: [entry] gets back the recipe it held
/// before its last swap, through the same allergen confirmation and Ångra as
/// any hand swap. Does nothing when that recipe is not loaded.
Future<void> swapBackWithUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) async {
  final id = entry.previousRecipeId;
  final recipe = id == null ? null : vm.resolveForNavigation(id);
  if (recipe == null) return;
  final title = vm.entryTitle(entry);
  if (!await confirmManualAdd(context, [recipe]) || !context.mounted) return;
  await _applyReplacement(context, vm, entry, title, recipe);
}

Future<void> _applyReplacement(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
  Recipe recipe,
) async {
  final replaced = await vm.replaceEntryRecipe(
    entryId: entry.id,
    recipeId: recipe.id,
    recipeTitle: recipe.title,
  );
  if (!replaced || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealReplacedUndo(title, recipe.title),
    onUndo: () => unawaited(
      undoOrOffer(
        context,
        vm,
        old: entry,
        asLeft: (plan) => plan.entries.any(
          (e) => e.id == entry.id && e.recipeId == recipe.id,
        ),
        apply: () => vm.replaceEntryRecipe(
          entryId: entry.id,
          recipeId: entry.recipeId,
          recipeTitle: entry.recipeTitle,
          recipeImageUrl: entry.recipeImageUrl,
          variants: entry.variants,
        ),
      ),
    ),
  );
}

Future<void> _removeDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
) async {
  // Read before the removal, which takes the boxes out or re-sources them.
  final boxes = vm.boxesMadeFrom(entry);
  if (!await vm.removeEntry(entry.id) || !context.mounted) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMealRemovedUndo(title),
    onUndo: () => unawaited(
      undoOrOffer(
        context,
        vm,
        old: entry,
        asLeft: (plan) => plan.entries.every((e) => e.id != entry.id),
        apply: () => vm.restoreEntry(entry, lunchboxes: boxes),
      ),
    ),
  );
}

Future<void> _moveDish(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  String title,
) async {
  final target = await showButlerySheet<BoxSlot>(
    context: context,
    builder: (_) =>
        MovePickerSheet(title: title, from: (day: entry.day, slot: entry.slot)),
  );
  if (!context.mounted || target == null) return;
  await moveDishWithUndo(
    context,
    vm,
    entry: entry,
    title: title,
    toDay: target.day,
    toSlot: target.slot,
  );
}

Future<void> clearWeekWithUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  // Everyone in the household loses the week at once, so it is asked first.
  if (vm.plan?.householdId != null) {
    final l10n = context.l10n;
    final ok = await ConfirmationDialogs.showDestructiveConfirmationDialog(
      context,
      title: l10n.menuClear,
      message: l10n.householdClearWeekConfirm,
      confirmText: l10n.commonClear,
      cancelText: l10n.commonCancel,
    );
    if (!ok || !context.mounted) return;
  }
  final cleared = await vm.clearWeek();
  if (!context.mounted || !cleared) return;
  SnackBarUtils.showUndo(
    context,
    context.l10n.weeklyMenuClearedUndo,
    onUndo: () => unawaited(_undoClear(context, vm)),
  );
}

Future<void> _undoClear(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
) async {
  final restored = await vm.undoClearWeek();
  // A refused Ångra is a notice, not `vm.error`: that would replace the whole
  // calendar with an error state over a week that is fine.
  if (restored || vm.error != null || !context.mounted) return;
  if (vm.plan?.householdId == null) return;
  final refused = vm.takeRefusedUndo();
  offerPutBack(context, vm, refused.entries, parties: refused.parties);
}
