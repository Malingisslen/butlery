/// Hem's multi-select actions as a box from the bottom (Malin 2026-12-06,
/// "välj flera = C"): "N valda" with Markera alla, four large actions and
/// the destructive one under them.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/mina_recept/selection_app_bar.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';

class MinaReceptSelectionBox extends StatelessWidget {
  const MinaReceptSelectionBox({required this.viewModel, super.key});

  final RecipeListViewModel viewModel;

  static const boxKey = ValueKey('mina-recept-selection-box');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final count = viewModel.selectedCount;
    final hasSelection = count > 0;
    final invited = recipeInvitationsOn()
        ? [
            for (final r in viewModel.selectedRecipes)
              if (r.invitation != null) r,
          ]
        : const <Recipe>[];
    final ownCount = count - invited.length;

    Widget action(Key key, IconData icon, String label, VoidCallback run) {
      return ActionButtons.actionButton(
        context,
        key: key,
        label: label,
        icon: icon,
        style: ActionButtonStyle.outlined,
        isExpanded: true,
        onPressed: hasSelection ? run : null,
      );
    }

    // Two buttons side by side; at large text they stack so no label is cut.
    final stacked = isLargeText(context);
    Widget pair(Widget a, Widget b) => stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              a,
              const SizedBox(height: AppDimensions.space8),
              b,
            ],
          )
        : Row(
            children: [
              Expanded(child: a),
              const SizedBox(width: AppDimensions.space8),
              Expanded(child: b),
            ],
          );

    return Material(
      key: boxKey,
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppDimensions.radiusCard),
        ),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: SafeArea(
        top: false,
        // Large text wraps the labels; the box then scrolls inside this cap
        // instead of squeezing the recipes out of the screen.
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppDimensions.space16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        l10n.bulkSelectedCount(count),
                        style: AppTextStyles.bodyBold.copyWith(
                          color: cs.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    ButleryTextButton(
                      key: const ValueKey('mina-recept-bulk-select-all'),
                      label: viewModel.allSelected
                          ? l10n.commonDeselectAll
                          : l10n.selectionSelectAllCount(
                              viewModel.matchingCount,
                            ),
                      onPressed: viewModel.allSelected
                          ? viewModel.deselectAll
                          : viewModel.selectAll,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.space8),
                pair(
                  action(
                    const ValueKey('mina-recept-bulk-add-to-menu'),
                    ButleryIcons.calendar,
                    l10n.menuWeek,
                    () => minaReceptBulkAddToMenu(context, viewModel),
                  ),
                  action(
                    const ValueKey('mina-recept-bulk-tag'),
                    ButleryIcons.tag,
                    l10n.bulkTagAction,
                    () => minaReceptBulkTag(context, viewModel),
                  ),
                ),
                const SizedBox(height: AppDimensions.space8),
                pair(
                  action(
                    const ValueKey('mina-recept-bulk-share'),
                    ButleryIcons.share2,
                    l10n.commonShare,
                    () => minaReceptBulkShare(context, viewModel),
                  ),
                  action(
                    const ValueKey('mina-recept-bulk-export'),
                    ButleryIcons.export,
                    l10n.commonExport,
                    () => minaReceptBulkExport(context, viewModel),
                  ),
                ),
                const SizedBox(height: AppDimensions.space12),
                if (invited.isNotEmpty) ...[
                  action(
                    const ValueKey('mina-recept-bulk-leave'),
                    ButleryIcons.logOut,
                    l10n.bulkLeaveCount(invited.length),
                    () async {
                      if (await confirmAndLeaveRecipes(context, invited)) {
                        viewModel.clearSelection();
                      }
                    },
                  ),
                  if (ownCount > 0)
                    const SizedBox(height: AppDimensions.space8),
                ],
                if (invited.isEmpty || ownCount > 0)
                  ActionButtons.dangerButton(
                    context,
                    key: const ValueKey('mina-recept-bulk-delete'),
                    label: l10n.bulkDeleteCount(ownCount),
                    isExpanded: true,
                    onPressed: hasSelection
                        ? () => minaReceptBulkDelete(context, viewModel)
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
