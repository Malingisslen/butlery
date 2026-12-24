/// Recipe card widget extracted from `mina_recept_view.dart` per BUT-441.
/// Encapsulates the full per-recipe rendering: ContentCard wrap, selection
/// overlay, the actions menu, and the per-card a11y semantics. Stateless — all behavior driven by callbacks.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:butlery/core/utils/haptics.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/common_dialog_actions.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/views/mina_recept/invited_recipe_actions.dart';
import 'package:butlery/views/mina_recept/recipe_actions_sheet.dart';
import 'package:butlery/views/mina_recept/selection_app_bar.dart';
import 'package:butlery/views/recipe_detail/handlers/recipe_shopping_handler.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/swipe_hint_banner.dart';
import 'package:butlery/widgets/recipe/recipe_card.dart';
import 'package:butlery/widgets/tagging/choice_text.dart';

/// Renders one recipe card with selection / swipe behavior intact.
///
/// `onDelete` is invoked AFTER the user confirms the delete dialog — the
/// caller wires the actual delete + undo SnackBar (preserved in the parent
/// view so it can use that view's `mounted` and surrounding flow context).
class MinaReceptRecipeCard extends StatelessWidget {
  const MinaReceptRecipeCard({
    super.key,
    required this.viewModel,
    required this.recipe,
    required this.onDelete,
    this.index,
  });

  final RecipeListViewModel viewModel;
  final Recipe recipe;
  final void Function(Recipe recipe) onDelete;
  final int? index;

  bool get _invited => recipe.invitation != null;

  Future<void> _leave(BuildContext context) =>
      confirmAndLeaveRecipes(context, [recipe]);

  void _edit(BuildContext context) {
    Navigator.pushNamed(context, Routes.editRecipe, arguments: recipe);
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await CommonDialogActions.showRecipeDeleteConfirmation(
      context: context,
      recipeName: recipe.title,
    );
    if (confirmed == true) onDelete(recipe);
  }

  Future<void> _runOnThisRecipe(
    BuildContext context,
    Future<void> Function(BuildContext, RecipeListViewModel) action,
  ) async {
    // The bulk handlers act on the selection, so this recipe is the selection
    // while one runs.
    viewModel.enterSelectionMode(recipe.id);
    try {
      await action(context, viewModel);
    } finally {
      viewModel.clearSelection();
    }
  }

  Future<void> _onMenuChoice(
    BuildContext context,
    RecipeCardAction action,
  ) async {
    switch (action) {
      case RecipeCardAction.edit:
        _edit(context);
      case RecipeCardAction.weekMenu:
        await _runOnThisRecipe(context, minaReceptBulkAddToMenu);
      case RecipeCardAction.shoppingList:
        await RecipeShoppingHandler.generateShoppingListFromRecipe(
          context,
          // Without a portion count the amounts are added as written:
          // RecipePantryCheck scales such a recipe from 1.
          currentPortions: recipe.portions ?? 1,
          recipeOverride: recipe,
        );
      case RecipeCardAction.share:
        await _runOnThisRecipe(context, minaReceptBulkShare);
      case RecipeCardAction.select:
        viewModel.enterSelectionMode(recipe.id);
      case RecipeCardAction.delete:
        await _confirmDelete(context);
      case RecipeCardAction.copy:
        await copyInvitedRecipe(context, recipe);
      case RecipeCardAction.leave:
        await _leave(context);
    }
  }

  /// HM-34: the recipe's menu is a sheet from below.
  Widget _actionsMenu(BuildContext context) {
    return AppIconButton(
      key: ValueKey('recipe-actions-${recipe.id}'),
      // The set has only the upright dots; Hem draws them lying down.
      icon: ButleryIcons.moreVertical,
      quarterTurns: 1,
      semanticLabel: context.l10n.bulkMoreActions,
      onPressed: () => unawaited(_showActions(context)),
    );
  }

  Future<void> _showActions(BuildContext context) async {
    final picked = await showRecipeActionsSheet(
      context,
      title: recipe.title,
      invited: _invited,
    );
    if (picked == null || !context.mounted) return;
    await _onMenuChoice(context, picked);
  }

  @override
  Widget build(BuildContext context) {
    final isSelected = viewModel.selectedIds.contains(recipe.id);
    final isOpenOnRight =
        DetailPaneScope.maybeOf(context)?.isSelected(recipe.id) ?? false;
    final cs = Theme.of(context).colorScheme;

    // RecipeCard directly rather than through ContentCard, so the card can
    // draw its own selected state (surface.selected with a real border,
    // #flerbar) instead of a tinted layer on top.
    Widget card = RecipeCard(
      key: ValueKey(recipe.id),
      recipe: recipe,
      onHome: true,
      // The card on the right takes the same drawn state as a ticked one:
      // surface.selected with the ink/paper border.
      isSelected: isSelected || isOpenOnRight,
      style: viewModel.isGridView
          ? RecipeCardStyle.grid
          : RecipeCardStyle.detailed,
      matchPercent: viewModel.pantryOnly
          ? viewModel.pantryMatches[recipe.id]
          : null,
      pooledStats: viewModel.pooledStats[recipe.id],
      choiceNote: switch (viewModel.choicePicksFor(recipe.id)) {
        final picks? => choiceBecomes(
          context.l10n,
          viewModel.choiceKeysFor(recipe.id) ?? const [],
          picks,
        ),
        null => null,
      },
      onTap: viewModel.isSelectionMode
          ? (_) => viewModel.toggleSelection(recipe.id)
          : (_) async {
              await openDetail(
                context,
                Routes.recipeDetail,
                arguments: recipe,
                selectionKey: recipe.id,
              );
            },
      onLongPress: viewModel.isSelectionMode
          ? null
          : (_) => viewModel.enterSelectionMode(recipe.id),
      trailing: viewModel.isSelectionMode || viewModel.isGridView
          ? null
          : _actionsMenu(context),
    );

    if (viewModel.isSelectionMode) {
      final check = Semantics(
        selected: isSelected,
        label: isSelected
            ? context.l10n.a11yRecipeSelected(recipe.title)
            : context.l10n.a11yRecipeNotSelected(recipe.title),
        child: ButleryIcon(
          isSelected ? ButleryIcons.circleCheck : ButleryIcons.circle,
          // text.primary when chosen, border.control when not: ink on
          // light and paper on dark (#flerbar draws the ink check).
          color: isSelected ? cs.onSurface : cs.outline,
          size: AppDimensions.iconSizeM,
        ),
      );
      // A list row has its thumbnail at the left edge, so the check stands
      // beside it; a grid card carries it in the top corner, over the photo.
      card = viewModel.isGridView
          ? Stack(
              fit: StackFit.passthrough,
              children: [
                card,
                Positioned(
                  top: AppDimensions.space8,
                  right: AppDimensions.space8,
                  child: check,
                ),
              ],
            )
          : Row(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: AppDimensions.space12,
                  ),
                  child: check,
                ),
                Expanded(child: card),
              ],
            );
    }

    if (!viewModel.isSelectionMode && !viewModel.isGridView) {
      card = Semantics(
        customSemanticsActions: _invited
            ? {
                CustomSemanticsAction(label: context.l10n.recipeLeave): () =>
                    _leave(context),
              }
            : {
                CustomSemanticsAction(
                  label: context.l10n.a11ySwipeEditAction,
                ): () =>
                    _edit(context),
                CustomSemanticsAction(
                  label: context.l10n.a11ySwipeDeleteAction,
                ): () =>
                    _confirmDelete(context),
              },
        child: Dismissible(
          key: Key('recipe-${recipe.id}'),
          // There is nothing to edit on an invited recipe.
          direction: _invited
              ? DismissDirection.endToStart
              : DismissDirection.horizontal,
          confirmDismiss: (direction) async {
            AppHaptics.medium();
            SwipeHintBanner.markUsed(SwipeHintBanner.recipeSwipeSeenKey);
            if (direction == DismissDirection.endToStart) {
              await (_invited ? _leave(context) : _confirmDelete(context));
            } else if (direction == DismissDirection.startToEnd) {
              _edit(context);
            }
            return false;
          },
          // An endToStart-only Dismissible draws `background` for it.
          background: _invited
              ? _leaveBackground(cs)
              : _swipeBackground(
                  alignment: AlignmentDirectional.centerStart,
                  color: cs.primary,
                  icon: ButleryIcons.pencil,
                  iconColor: cs.onPrimary,
                ),
          secondaryBackground: _invited
              ? _leaveBackground(cs)
              : _swipeBackground(
                  alignment: AlignmentDirectional.centerEnd,
                  color: cs.error,
                  icon: ButleryIcons.trash2,
                  iconColor: cs.onError,
                ),
          child: SizedBox(width: double.infinity, child: card),
        ),
      );
    }

    if (viewModel.isGridView && !viewModel.isSelectionMode) {
      card = Stack(
        fit: StackFit.passthrough,
        children: [
          card,
          PositionedDirectional(
            top: AppDimensions.space4,
            end: AppDimensions.space4,
            child: Material(
              color: cs.surface,
              shape: const CircleBorder(),
              child: _actionsMenu(context),
            ),
          ),
        ],
      );
    }

    if (index != null) {
      card = Semantics(
        identifier: 'recipe-card-${recipe.id}',
        button: true,
        child: card,
      );
    }

    return card;
  }

  Widget _leaveBackground(ColorScheme cs) => _swipeBackground(
    alignment: AlignmentDirectional.centerEnd,
    color: cs.error,
    icon: ButleryIcons.logOut,
    iconColor: cs.onError,
  );

  /// Identical-shape `Dismissible` background panel — extracted so the
  /// edit / delete pair stays visibly symmetric and so any future drift
  /// (e.g. padding change) only happens in one place.
  Widget _swipeBackground({
    required AlignmentGeometry alignment,
    required Color color,
    required IconData icon,
    required Color iconColor,
  }) {
    return ExcludeSemantics(
      child: Container(
        alignment: alignment,
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space24,
        ),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppDimensions.radiusHemCard),
        ),
        child: ButleryIcon(
          icon,
          color: iconColor,
          size: AppDimensions.iconSize28,
        ),
      ),
    );
  }
}
