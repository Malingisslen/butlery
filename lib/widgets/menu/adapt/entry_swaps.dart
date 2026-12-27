/// The swaps on a dish in the week, as the calendar, the list and the dish
/// sheet write them out.
library;

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/tagging/swapped_rows.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';
import 'package:butlery/widgets/menu/adapt/portion_labels.dart';

/// Whether new swaps may be offered. A swap already made is shown either way.
bool get dishSwapsOn =>
    ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
      FeatureFlags.enableDishSwaps,
    ) ??
    false;

/// A swap of the whole dish or of one person's portion; a swap stored for a
/// person by id is not shown.
bool isDishSwap(EntryVariant v) =>
    (v.kind == EntryVariantKind.swap ||
        v.kind == EntryVariantKind.portionSwap) &&
    v.personId == null;

/// [entry]'s variants as its meal cooks them, so a swap on one portion says
/// whose it is.
List<EntryVariant> shownVariants(
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  Recipe recipe,
) => entry.variants.any((v) => v.isPortionSwap)
    ? vm.variantsToShow(entry, recipe: recipe)
    : entry.variants;

/// The swaps on one person's portion that are stored on [entry] but not made at
/// its meal: the household keeps to one dish for all, the person is away, or
/// too few portions are cooked. Empty while the household is not read, since
/// [shownVariants] then has them all, and where [recipe] is not loaded.
({List<EntryVariant> stored, List<ShownSwap> shown}) idleSwaps(
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
  Recipe? recipe,
) {
  final portions = recipe == null
      ? const <EntryVariant>[]
      : SwappedRows.portionsIn(recipe, entry.variants);
  if (recipe == null || portions.isEmpty) {
    return (stored: const [], shown: const []);
  }
  final made = {
    for (final v in shownVariants(vm, entry, recipe))
      if (v.isPortionSwap) (v.ingredientIndex, v.chosen),
  };
  final idle = [
    for (final v in portions)
      if (!made.contains((v.ingredientIndex, v.chosen))) v,
  ];
  return (stored: idle, shown: ShownSwaps.onPortions(recipe, idle));
}

/// The swaps on [entry]'s recipe as it is written now; empty when the recipe
/// is not loaded here.
List<ShownSwap> entrySwaps(
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  if (!entry.variants.any(isDishSwap)) return const [];
  final recipe = vm.resolveForNavigation(entry.recipeId);
  return recipe == null
      ? const []
      : ShownSwaps.all(recipe, shownVariants(vm, entry, recipe));
}

/// Whether the dish is cooked with a swap. A dish whose recipe is not loaded
/// is marked too: its swaps cannot be named, and silence would read as none.
bool entryHasSwap(WeeklyMenuPlanViewModel vm, WeeklyMenuPlanEntry entry) {
  if (!entry.variants.any(isDishSwap)) return false;
  final recipe = vm.resolveForNavigation(entry.recipeId);
  return recipe == null ||
      ShownSwaps.all(recipe, shownVariants(vm, entry, recipe)).isNotEmpty;
}

/// "Havregrädde i stället för grädde", or "Halloumi åt Elsa" for one portion.
String swapText(AppLocalizations l10n, ShownSwap swap) => capitalised(
  swap.onPortion
      ? l10n.weeklyMenuChoiceFor(swap.name, shareWho(l10n, swap.share))
      : l10n.weeklyMenuChoiceNote(swap.name, lowered(swap.original)),
);

/// [swapText] under a step, where the food it replaces is said too: "Halloumi
/// i stället för kyckling åt Elsa".
String swapStepText(AppLocalizations l10n, ShownSwap swap) => swap.onPortion
    ? capitalised(
        l10n.weeklyMenuChoiceFor(
          l10n.weeklyMenuChoiceNote(swap.name, lowered(swap.original)),
          shareWho(l10n, swap.share),
        ),
      )
    : swapText(l10n, swap);

/// [swaps] on one line, the first in words and the rest as a count; null when
/// there are none.
String? swapsLine(AppLocalizations l10n, List<ShownSwap> swaps) =>
    switch (swaps) {
      [] => null,
      [final only] => swapText(l10n, only),
      [final first, ...] => l10n.adaptListMore(
        swapText(l10n, first),
        swaps.length - 1,
      ),
    };
