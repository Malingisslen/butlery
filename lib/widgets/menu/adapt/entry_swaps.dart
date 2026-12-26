/// The swaps on a dish in the week, as the calendar, the list and the dish
/// sheet write them out.
library;

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/cooking/shown_swaps.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/adapt/adapt_labels.dart';

/// Whether new swaps may be offered. A swap already made is shown either way.
bool get dishSwapsOn =>
    ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
      FeatureFlags.enableDishSwaps,
    ) ??
    false;

/// A swap of the whole dish; one person's own is not shown here.
bool isDishSwap(EntryVariant v) =>
    v.kind == EntryVariantKind.swap && v.personId == null;

/// The swaps on [entry]'s recipe as it is written now; empty when the recipe
/// is not loaded here.
List<ShownSwap> entrySwaps(
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlanEntry entry,
) {
  if (!entry.variants.any(isDishSwap)) return const [];
  final recipe = vm.resolveForNavigation(entry.recipeId);
  return recipe == null ? const [] : ShownSwaps.of(recipe, entry.variants);
}

/// Whether the dish is cooked with a swap. A dish whose recipe is not loaded
/// is marked too: its swaps cannot be named, and silence would read as none.
bool entryHasSwap(WeeklyMenuPlanViewModel vm, WeeklyMenuPlanEntry entry) {
  if (!entry.variants.any(isDishSwap)) return false;
  final recipe = vm.resolveForNavigation(entry.recipeId);
  return recipe == null || ShownSwaps.of(recipe, entry.variants).isNotEmpty;
}

/// "Havregrädde i stället för grädde".
String swapText(AppLocalizations l10n, ShownSwap swap) =>
    capitalised(l10n.weeklyMenuChoiceNote(swap.name, lowered(swap.original)));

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
