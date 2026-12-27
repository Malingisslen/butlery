// lib/widgets/common/dialogs/recipe_selection/menu_recipe_selection_dialog.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';
import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:provider/provider.dart';
import 'package:butlery/widgets/common/navigation/add_sheet.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/search_filter_widget.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/widgets/image/simple_image_widget.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';
import 'package:butlery/widgets/common/dialogs/dialog_actions_stack.dart';

/// Dialog for selecting recipes for menu categories
class MenuRecipeSelectionDialog extends StatefulWidget {
  final String categoryName;

  /// When set, the dialog offers "Få förslag": it closes and calls this, so
  /// the caller can open its suggestions for the place being filled.
  final VoidCallback? onSuggest;

  /// When set, the dialog offers "Matlåda" (BUT-2486): it closes and calls
  /// this, so the caller can open the lunchbox sheet for the lunch.
  final VoidCallback? onLunchbox;

  const MenuRecipeSelectionDialog({
    super.key,
    required this.categoryName,
    this.onSuggest,
    this.onLunchbox,
  });

  @override
  State<MenuRecipeSelectionDialog> createState() =>
      _MenuRecipeSelectionDialogState();
}

class _MenuRecipeSelectionDialogState extends State<MenuRecipeSelectionDialog> {
  final Set<String> _selectedRecipeIds = {};
  String _searchQuery = '';
  late final RecipeListViewModel _recipeListViewModel;

  @override
  void initState() {
    super.initState();
    _recipeListViewModel = ServiceLocator.get<RecipeListViewModel>();
  }

  @override
  void dispose() {
    _recipeListViewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _recipeListViewModel,
      child: Consumer<RecipeListViewModel>(
        builder: (context, viewModel, child) {
          return AlertDialog(
            title: Text(
              context.l10n.dialogAddRecipesToCategory(widget.categoryName),
            ),
            contentPadding: EdgeInsets.zero,
            content: SizedBox(
              width: double.maxFinite,
              height: MediaQuery.of(context).size.height * 0.6,
              child: _buildContent(context, viewModel),
            ),
            actions: stackedDialogActions([
              const DialogCancelButton(),
              if (widget.onSuggest != null)
                ButleryTextButton(
                  key: const ValueKey('menu-selector-suggest'),
                  icon: ButleryIcons.shuffle,
                  label: context.l10n.menuSuggestGetButton,
                  onPressed: () {
                    final onSuggest = widget.onSuggest!;
                    Navigator.pop(context);
                    onSuggest();
                  },
                ),
              if (widget.onLunchbox != null)
                ButleryTextButton(
                  key: const ValueKey('menu-selector-lunchbox'),
                  icon: ButleryIcons.clipboard,
                  label: context.l10n.menuSelectorLunchbox,
                  onPressed: () {
                    final onLunchbox = widget.onLunchbox!;
                    Navigator.pop(context);
                    onLunchbox();
                  },
                ),
              if (_selectedRecipeIds.isNotEmpty)
                ActionButtons.primaryButton(
                  context,
                  label:
                      '${context.l10n.commonAdd} (${_selectedRecipeIds.length})',
                  icon: ButleryIcons.plus,
                  onPressed: () => _addSelectedRecipes(context, viewModel),
                ),
            ]),
          );
        },
      ),
    );
  }

  Widget _buildContent(BuildContext context, RecipeListViewModel viewModel) {
    if (viewModel.isLoading) {
      return StateWidget.loading(message: context.l10n.dialogLoadingRecipes);
    }

    if (viewModel.hasError) {
      return StateWidget.error(
        message: viewModel.error!,
        onAction: viewModel.refresh,
      );
    }

    if (viewModel.recipes.isEmpty) {
      return StateWidget.noRecipes(
        onAction: () {
          // The navigator outlives this dialog, so the sheet can open from it.
          final navigatorContext = Navigator.of(context).context;
          Navigator.pop(context);
          showButleryAddSheet(navigatorContext);
        },
      );
    }

    final filteredRecipes = RecipeSearchMatcher.filter(
      viewModel.allMatching,
      _searchQuery,
    );

    return Column(
      children: [
        SearchFilterWidget.searchOnly(
          searchQuery: _searchQuery,
          onSearchChanged: (query) {
            if (mounted) {
              setState(() {
                _searchQuery = query;
              });
            }
          },
          searchHint: context.l10n.dialogSearchRecipesToAdd,
          autofocus: true,
          padding: const EdgeInsets.all(AppDimensions.space12),
          showStats: true,
          resultCount: filteredRecipes.length,
        ),
        if (_selectedRecipeIds.isNotEmpty) _buildInfo(),
        const Divider(height: 1),
        SearchNoteRow(_searchQuery),
        Expanded(
          child: filteredRecipes.isEmpty && _searchQuery.isNotEmpty
              ? StateWidget.noSearchResults(
                  subtitle: searchUnclearText(context, _searchQuery),
                  onAction: () {
                    if (mounted) {
                      setState(() {
                        _searchQuery = '';
                      });
                    }
                  },
                )
              // A row's colour is painted on the nearest Material and clipped
              // to that, not to the list. On the dialog's own it would show
              // over the buttons below.
              : Material(
                  type: MaterialType.transparency,
                  child: ListView.separated(
                    itemCount: filteredRecipes.length,
                    separatorBuilder: (_, _) =>
                        const ButleryDivider(spacing: 1),
                    itemBuilder: (context, index) {
                      final unifiedRecipe = filteredRecipes[index];
                      final isSelected = _selectedRecipeIds.contains(
                        unifiedRecipe.id,
                      );

                      return MenuRecipeListItem(
                        key: ValueKey(unifiedRecipe.id),
                        recipe: unifiedRecipe,
                        isSelected: isSelected,
                        onSelectionChanged: (selected) {
                          if (mounted) {
                            setState(() {
                              if (selected) {
                                _selectedRecipeIds.add(unifiedRecipe.id);
                              } else {
                                _selectedRecipeIds.remove(unifiedRecipe.id);
                              }
                            });
                          }
                        },
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildInfo() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppDimensions.space12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space4,
              vertical: AppDimensions.badgePaddingY,
            ),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.zero,
            ),
            child: Text(
              context.l10n.dialogSelectedCount(_selectedRecipeIds.length),
              style: AppTextStyles.labelMedium.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          const Spacer(),
          ButleryTextButton(
            label: context.l10n.dialogClearSelection,
            onPressed: () {
              if (mounted) {
                setState(() {
                  _selectedRecipeIds.clear();
                });
              }
            },
          ),
        ],
      ),
    );
  }

  void _addSelectedRecipes(
    BuildContext context,
    RecipeListViewModel viewModel,
  ) {
    final selectedUnifiedRecipes = viewModel.allMatching
        .where((recipe) => _selectedRecipeIds.contains(recipe.id))
        .toList();

    Navigator.pop(context, selectedUnifiedRecipes);
  }
}

/// Recipe list item for menu category selection
class MenuRecipeListItem extends StatelessWidget {
  final Recipe recipe;
  final bool isSelected;
  final ValueChanged<bool> onSelectionChanged;

  const MenuRecipeListItem({
    super.key,
    required this.recipe,
    required this.isSelected,
    required this.onSelectionChanged,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: AppDimensions.listItemPadding,
      leading: recipe.imageUrls.isNotEmpty
          ? NetworkImageWidget(
              imageUrl: recipe.imageUrls.first,
              width: AppDimensions.iconSizeXl,
              height: AppDimensions.iconSizeXl,
              fit: BoxFit.contain,
              borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
              errorWidget: _buildPlaceholder(context),
            )
          : _buildPlaceholder(context),
      title: Text(
        recipe.title,
        style: AppTextStyles.titleMedium,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: _buildSubtitle(context),
      trailing: ButleryCheckbox(
        value: isSelected,
        onChanged: onSelectionChanged,
      ),
      onTap: () => onSelectionChanged(!isSelected),
    );
  }

  Widget _buildSubtitle(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          recipe.mealType,
          style: AppTextStyles.labelMedium.copyWith(
            color: cs.onSurface,
          ),
        ),
        if (recipe.description.isNotEmpty) ...[
          const SizedBox(height: AppDimensions.space4),
          Text(
            recipe.description,
            style: AppTextStyles.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        const SizedBox(height: AppDimensions.space4),
        Row(
          children: [
            if (recipe.timeMinutes != null) ...[
              ButleryIcon(
                ButleryIcons.clock,
                size: AppDimensions.iconSizeM,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: AppDimensions.space4),
              Text(
                context.l10n.recipeRowMinutes(recipe.timeMinutes!),
                style: AppTextStyles.labelSmall,
              ),
            ],
            if (recipe.portions != null) ...[
              if (recipe.timeMinutes != null) ...[
                const SizedBox(width: AppDimensions.space4),
                Text('·', style: AppTextStyles.bodySmall),
                const SizedBox(width: AppDimensions.space4),
              ],
              ButleryIcon(
                ButleryIcons.users,
                size: AppDimensions.iconSizeM,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: AppDimensions.space4),
              Text(
                context.l10n.hemMetaPortions(recipe.portions!),
                style: AppTextStyles.labelSmall,
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    return Container(
      width: AppDimensions.iconSizeXl,
      height: AppDimensions.iconSizeXl,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusControl),
      ),
      child: ButleryIcon(
        ButleryIcons.utensils,
        color: Theme.of(context).colorScheme.onSurface,
        size: AppDimensions.iconSizeM,
      ),
    );
  }
}
