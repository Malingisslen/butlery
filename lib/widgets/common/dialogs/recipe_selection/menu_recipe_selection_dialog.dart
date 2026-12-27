// lib/widgets/common/dialogs/recipe_selection/menu_recipe_selection_dialog.dart

import 'package:flutter/material.dart';
import 'package:butlery/widgets/common/dialogs/recipe_selection/recipe_share_list_item.dart';
import 'package:butlery/widgets/recipe/recipe_picker_body.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';
import 'package:butlery/widgets/common/search_note_row.dart';
import 'package:butlery/widgets/common/search_unclear_text.dart';
import 'package:butlery/widgets/common/dialogs/dialog_cancel_button.dart';
import 'package:provider/provider.dart';
import 'package:butlery/widgets/common/navigation/add_sheet.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/viewmodels/recipe_list_viewmodel.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/search_filter_widget.dart';
import 'package:butlery/widgets/common/state_widget.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/search/recipe_search_matcher.dart';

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
          return ButleryDialog(
            title: context.l10n.dialogAddRecipesToCategory(widget.categoryName),
            scrollable: isPickerScreenLow(context),
            content: SizedBox(
              width: double.maxFinite,
              height: MediaQuery.of(context).size.height * 0.6,
              child: _buildContent(context, viewModel),
            ),
            actions: [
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
                ButleryDialogPrimary(
                  label:
                      '${context.l10n.commonAdd} (${_selectedRecipeIds.length})',
                  icon: ButleryIcons.plus,
                  onPressed: () => _addSelectedRecipes(context, viewModel),
                ),
            ],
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

    return RecipePickerBody(
      header: [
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
          padding: const EdgeInsets.symmetric(vertical: AppDimensions.space12),
          showStats: true,
          resultCount: filteredRecipes.length,
        ),
        if (_selectedRecipeIds.isNotEmpty) _buildInfo(),
        const Divider(height: 1),
        SearchNoteRow(_searchQuery),
      ],
      list: filteredRecipes.isEmpty && _searchQuery.isNotEmpty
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
          : ButleryPickListCard(
              itemCount: filteredRecipes.length,
              itemBuilder: (context, index) {
                final unifiedRecipe = filteredRecipes[index];
                final isSelected = _selectedRecipeIds.contains(
                  unifiedRecipe.id,
                );

                return RecipeShareListItem(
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
    );
  }

  Widget _buildInfo() {
    return SizedBox(
      width: double.infinity,
      // Wraps when the count and the button do not share a line.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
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
