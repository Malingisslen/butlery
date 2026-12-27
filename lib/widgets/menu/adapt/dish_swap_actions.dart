/// What the dish sheet does with a swap once it has closed: makes it, takes it
/// off, or saves the dish as a recipe of its own, each with its notice.
library;

import 'dart:async';

import 'package:collection/collection.dart' show ListEquality;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe/recipe_factory.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/cooking/dish_adaptations.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/tagging/swapped_dish.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/entry_swaps.dart';
import 'package:butlery/widgets/menu/calendar/undo_or_offer.dart';

/// Makes [swaps] on [entry] and gives [back] rows the recipe's food again.
Future<void> useDishSwaps(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  Recipe recipe, {
  required Map<int, String> swaps,
  required Set<int> back,
  Map<int, Set<String>>? portionFor,
}) async {
  if (swaps.isEmpty) {
    if (back.isNotEmpty) await removeDishSwaps(context, vm, entry, rows: back);
    return;
  }
  final outcome = await vm.swapRows(
    entryId: entry.id,
    recipe: recipe,
    swaps: swaps,
    back: back,
    portionFor: portionFor,
  );
  if (!context.mounted) return;
  switch (outcome) {
    case DishSwapOutcome.saved:
      break;
    case DishSwapOutcome.refused:
      SnackBarUtils.showWarning(context, context.l10n.adaptNoRoom);
      return;
    // The week says so itself.
    case DishSwapOutcome.failed:
      return;
  }
  final now = vm.plan?.entries.where((e) => e.id == entry.id).firstOrNull;
  final after = _variantsOf(vm, entry.id);
  final made = [
    if (now != null)
      for (final swap in ShownSwaps.all(recipe, shownVariants(vm, now, recipe)))
        if (swaps.containsKey(swap.index)) swap,
  ];
  _showUndo(
    context,
    vm,
    entry,
    message: made.length == 1
        ? swapText(context.l10n, made.single)
        : context.l10n.adaptSavedCount(
            swaps.length,
            _dayName(context, vm, entry),
          ),
    left: after,
    rows: {...swaps.keys, ...back},
  );
}

/// "Ta bort bytet", or only the swaps on [rows]. [only] takes those and no
/// other, also where another swap is on the same row; [keep] leaves those.
Future<void> removeDishSwaps(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry, {
  Set<int>? rows,
  List<EntryVariant>? only,
  List<EntryVariant> keep = const [],
}) async {
  final some =
      only ??
      (keep.isEmpty
          ? null
          : [
              for (final v in entry.variants)
                if (isDishSwap(v) && !keep.contains(v)) v,
            ]);
  final removed =
      rows ??
      {
        for (final v in some ?? entry.variants)
          if (isDishSwap(v)) v.ingredientIndex,
      };
  if (!await vm.removeSwaps(entry.id, rows: rows, only: some) ||
      !context.mounted) {
    return;
  }
  _showUndo(
    context,
    vm,
    entry,
    message: context.l10n.adaptRemoved,
    left: _variantsOf(vm, entry.id),
    rows: removed,
  );
}

List<EntryVariant> _variantsOf(WeeklyMenuPlanViewModel vm, String entryId) =>
    vm.plan?.entries.where((e) => e.id == entryId).firstOrNull?.variants ??
    const [];

/// Ångra puts [rows] back as [entry] had them.
void _showUndo(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry, {
  required String message,
  required List<EntryVariant> left,
  required Set<int> rows,
}) {
  SnackBarUtils.showUndo(
    context,
    message,
    onUndo: () => unawaited(
      undoOrOffer(
        context,
        vm,
        old: entry,
        asLeft: (plan) => plan.entries.any(
          (e) =>
              e.id == entry.id &&
              const ListEquality<EntryVariant>().equals(e.variants, left),
        ),
        apply: () => vm.restoreSwaps(
          entry.id,
          rows: rows,
          before: entry.variants,
        ),
      ),
    ),
  );
}

String _dayName(
  BuildContext context,
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  final plan = vm.plan;
  return plan == null
      ? entry.day.displayLabel.toLowerCase()
      : DateFormat.EEEE(Localizations.localeOf(context).toString()).format(
          plan.weekStartDate.add(Duration(days: entry.day.index)),
        );
}

/// "Spara som eget recept": [recipe] with its swaps written in, as a new
/// recipe of the person's own. The original and the week's dish stay as they
/// are. [fromProfile] and what [recipe] may carry are as in
/// `saveOthersRecipeCopy`.
Future<void> saveSwappedRecipe(
  BuildContext context, {
  required Recipe recipe,
  required List<EntryVariant> variants,
  required Future<UserAllergenPreferences> Function() avoided,
  bool fromProfile = false,
}) async {
  final l10n = context.l10n;
  final bars = CapturedSnackBars.capture(context);
  final uid = ServiceLocator.get<PermissionService>().currentUserId;
  String? saved;
  if (uid != null) {
    try {
      final title = await swappedTitle(context, recipe, variants, avoided);
      final foreign = recipe.createdBy != uid;
      final result = await ServiceLocator.get<UnifiedRecipeService>().personal
          .addUnifiedRecipe(
            RecipeFactory.newPersonalFrom(
              swappedCopy(recipe, variants, title),
              ownerId: uid,
              id: const Uuid().v4(),
              // A menu's dish names a creator who may not have agreed to be
              // shown.
              copiedFromUserId: !foreign || recipe.isMenuDish
                  ? null
                  : recipe.createdBy,
              copiedFromPublicRecipeId: foreign && fromProfile
                  ? recipe.id
                  : null,
            ),
          );
      if (result.isSuccess) saved = title;
    } catch (e) {
      AppLogger.warning('Saving a swapped dish failed: ${e.runtimeType}');
    }
  }
  final message = saved == null
      ? l10n.adaptSaveFailed
      : l10n.adaptSavedAs(saved);
  if (!context.mounted) {
    bars.show(message);
  } else if (saved == null) {
    SnackBarUtils.showFailure(context, what: message);
  } else {
    SnackBarUtils.showSuccess(context, message);
  }
}

/// [recipe] with its swaps written in under [title], carrying none of the
/// original's own rating or tags. A swap on one person's portion is left out.
Recipe swappedCopy(Recipe recipe, List<EntryVariant> variants, String title) =>
    SwappedDish.asOwnRecipe(recipe, SwappedRows.restOf(variants)).copyWith(
      title: title,
      personalTagIds: const <String>[],
      personalTags: const <RecipePersonalTag>[],
      rating: null,
    );

/// "Lasagne, mjölkfri".
Future<String> swappedTitle(
  BuildContext context,
  Recipe recipe,
  List<EntryVariant> variants,
  Future<UserAllergenPreferences> Function() avoided,
) async {
  final l10n = context.l10n;
  return l10n.adaptOwnTitle(
    recipe.title,
    await _titleSuffix(
      context,
      recipe,
      SwappedRows.restOf(variants),
      avoided,
    ),
  );
}

/// "mjölkfri" only for what the dish is known to have become free of; a read
/// that fails names nothing.
Future<String> _titleSuffix(
  BuildContext context,
  Recipe recipe,
  List<EntryVariant> variants,
  Future<UserAllergenPreferences> Function() avoided,
) async {
  final l10n = context.l10n;
  try {
    final free = await ServiceLocator.get<DishAdaptations>().becameFreeOf(
      recipe,
      variants: variants,
      avoided: await avoided(),
    );
    return free.isEmpty ? l10n.adaptOwnVersion : freeNames(l10n, free);
  } catch (e) {
    AppLogger.warning('Naming a swapped dish failed: ${e.runtimeType}');
    return l10n.adaptOwnVersion;
  }
}
