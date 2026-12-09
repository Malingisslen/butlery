/// Filter-chip + sort-chip helpers extracted from `mina_recept_view.dart`
/// per BUT-441. Helpers:
///   - [getMinaReceptQuickFilterIds] — builds the active-filter ID set
///     used by the chip row.
///   - [handleMinaReceptQuickFilterToggle] — routes a chip tap to the
///     correct VM mutation (allergen / time / dietary / favorites /
///     pantry / ingredient-search navigation).
///   - [MinaReceptSortChip] — chip-styled popup-menu wrapper around
///     `SortMenuBuilder`.
///   - [MinaReceptFilterChip] and [minaReceptPanelFilterCount] — the chip
///     that opens the filter panel, with its active count.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/butlery_control_focus.dart';
import 'package:butlery/widgets/common/press_fill.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/menus/butlery_menu.dart';
import 'package:butlery/widgets/common/menus/sort_menu_builder.dart';
import 'package:butlery/widgets/common/search_filter/filter_models.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';

/// Set of currently-active quick-filter chip IDs (time / dietary /
/// favorites / pantry / allergen).
Set<String> getMinaReceptQuickFilterIds(RecipeListViewModel viewModel) {
  final ids = <String>{};
  if (viewModel.activeTimeFilters.contains(RecipeFilters.filterQuick)) {
    ids.add(RecipeFilters.filterQuick);
  }
  if (viewModel.activeDietaryFilters.contains(RecipeFilters.filterVegetarian)) {
    ids.add(RecipeFilters.filterVegetarian);
  }
  if (viewModel.favoritesOnly) {
    ids.add(RecipeFilters.filterFavorites);
  }
  if (viewModel.pantryOnly) {
    ids.add(RecipeFilters.filterPantry);
  }
  ids.addAll(viewModel.activeAllergenFilters);
  return ids;
}

/// Routes a quick-filter chip toggle to the correct VM mutation, or
/// navigates to ingredient search for that special chip.
void handleMinaReceptQuickFilterToggle(
  BuildContext context,
  RecipeListViewModel viewModel,
  String filterId,
) {
  if (RecipeFilters.allergenFilterIds.contains(filterId)) {
    viewModel.toggleAllergenFilter(filterId);
    return;
  }
  switch (filterId) {
    case RecipeFilters.filterQuick:
      viewModel.toggleTimeFilter(RecipeFilters.filterQuick);
      return;
    case RecipeFilters.filterVegetarian:
      viewModel.toggleDietaryFilter(RecipeFilters.filterVegetarian);
      return;
    case RecipeFilters.filterFavorites:
      viewModel.toggleFavoritesFilter();
      return;
    case RecipeFilters.filterPantry:
      viewModel.togglePantryFilter();
      return;
    case RecipeFilters.filterIngredientSearch:
      Navigator.pushNamed(context, Routes.ingredientSearch);
      return;
  }
}

/// Chip-styled sort button for the filter chips row.
/// Defers VM mutation to the next frame so the popup menu can fully tear
/// down before rebuild — avoids "PopupMenu disposed during build" asserts.
class MinaReceptSortChip extends StatelessWidget {
  const MinaReceptSortChip({super.key, required this.viewModel});

  final RecipeListViewModel viewModel;

  void _onSortChanged(BuildContext context, SortCriteria? criteria) {
    if (criteria == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      viewModel.updateSort(criteria);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // The shared grip: ring around the chip's 48 dp box, no saffron focus
    // tint.
    return ButleryControlFocus(
      borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
      child: ButleryMenu<SortCriteria>(
        semanticLabel: context.l10n.commonSort,
        onSelected: (criteria) => _onSortChanged(context, criteria),
        choices: SortMenuBuilder.buildChoices(
          context: context,
          currentSort: viewModel.sortCriteria,
          sortAscending: viewModel.sortAscending,
        ),
        child: ButleryControlFocus.box(
          child: ButleryOutlinedBox(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space16,
              vertical: AppDimensions.space8,
            ),
            color: cs.surfaceContainerHighest,
            borderColor: cs.outlineVariant,
            borderWidth: 1.5,
            radius: AppDimensions.radiusPill,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ButleryIcon(
                  ButleryIcons.arrowUpDown,
                  size: AppDimensions.iconSizeS,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: AppDimensions.space4),
                Text(
                  context.l10n.commonSort,
                  style: AppTextStyles.labelMedium.copyWith(
                    color: cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Number of active filters in the panel's lists.
int minaReceptPanelFilterCount(RecipeListViewModel viewModel) =>
    viewModel.activeTimeFilters.length +
    viewModel.activeMealTypeFilters.length +
    viewModel.activeRatingFilters.length +
    viewModel.activeAllergenFilters.length +
    viewModel.activeDietaryFilters.length +
    viewModel.activePersonalTagFilters.length +
    viewModel.excludedPersonalTagFilters.length;

/// "Filter" (with the number of active filters) at the start of the chips
/// row; opens and closes the filter panel.
class MinaReceptFilterChip extends StatelessWidget {
  const MinaReceptFilterChip({
    required this.count,
    required this.open,
    required this.onTap,
    super.key,
  });

  final int count;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = count == 0
        ? context.l10n.commonFilter
        : '${context.l10n.commonFilter} $count';
    return Semantics(
      button: true,
      expanded: open,
      label: label,
      child: ButleryControlFocus(
        borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
        child: ButleryControlFocus.box(
          child: PressFill(
            surface: PressSurface.base,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
              onTap: onTap,
              child: ButleryOutlinedBox(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space16,
                  vertical: AppDimensions.space8,
                ),
                color: count > 0 || open
                    ? cs.primary
                    : cs.surfaceContainerHighest,
                borderColor: count > 0 || open ? cs.primary : cs.outlineVariant,
                borderWidth: 1.5,
                radius: AppDimensions.radiusPill,
                child: ExcludeSemantics(
                  child: Text(
                    label,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: count > 0 || open ? cs.onPrimary : cs.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
