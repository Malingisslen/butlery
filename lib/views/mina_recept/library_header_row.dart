/// Hem's recipe heading (HM-25): "Dina recept · N" with the chosen sorting
/// under it and "Välj" to the right, standing between the shelf and the
/// recipes. In selection mode "Klar" takes Välj's place (HM-32).
///
/// B-46 on Hem: Hem has no top bar, so the multi-select entry is here. The
/// row changes content, not height; the count and the actions are in
/// [MinaReceptSelectionBox] at the bottom.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/search_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/selection_app_bar.dart';
import 'package:butlery/widgets/common/menus/sort_menu_builder.dart';

class MinaReceptLibraryHeader extends StatelessWidget {
  const MinaReceptLibraryHeader({required this.viewModel, super.key});

  final RecipeListViewModel viewModel;

  static const rowKey = ValueKey('mina-recept-library-header');
  static const headingKey = ValueKey('mina-recept-library-heading');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final selecting = viewModel.isSelectionMode;
    final actions = selecting
        ? [buildMinaReceptSelectionCancel(context, viewModel)]
        : buildMinaReceptSelectEntry(
            context,
            viewModel,
            foregroundColor: cs.onSurface,
          );
    final sorted = SortMenuBuilder.chosenLabel(
      context: context,
      currentSort: viewModel.sortCriteria,
      sortAscending: viewModel.sortAscending,
    );

    return Padding(
      key: rowKey,
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space16,
        AppDimensions.layoutMargin,
        AppDimensions.space8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.hemLibraryHeading(viewModel.libraryTotal),
                    key: headingKey,
                    style: AppTextStyles.titleLargeBold.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                Text(
                  viewModel.sortCriteria == SortCriteria.random
                      ? l10n.hemSortedRandom
                      : l10n.hemSortedBy(sorted.toLowerCase()),
                  style: AppTextStyles.labelMedium.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          for (final action in actions)
            DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(
                  AppDimensions.radiusControl,
                ),
              ),
              child: action,
            ),
        ],
      ),
    );
  }
}
