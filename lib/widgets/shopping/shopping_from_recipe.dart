import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/services/pantry/pantry_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/cookbook_ordering.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/unified/unified_shopping_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// "Från ett recept" on an empty list: pick one recipe and put what the
/// pantry does not cover on the open list.
Future<void> addRecipeToEmptyShoppingList(
  BuildContext context,
  UnifiedShoppingViewModel viewModel,
) async {
  if (!viewModel.canEditActiveList) {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.shoppingNoEditPermission,
    );
    return;
  }
  final recipes = [...ServiceLocator.get<UnifiedRecipeService>().recipes]
    ..sort(compareRecipeTitles);
  final recipe = await showButlerySheet<Recipe>(
    context: context,
    builder: (_) => _RecipePickerSheet(recipes: recipes),
  );
  if (recipe == null || !context.mounted) return;

  final pantry = await _readPantry();
  final toBuy = RecipePantryCheck.check(
    recipe,
    // A recipe with no stated servings adds its own amounts, as the recipe
    // screen does.
    portions: recipe.portions ?? 1,
    pantry: pantry,
  ).toBuy;
  if (!context.mounted) return;
  if (toBuy.isEmpty) {
    SnackBarUtils.showInfo(context, context.l10n.shoppingNoIngredientsToAdd);
    return;
  }

  final ok = await ServiceLocator.get<UnifiedShoppingService>().addItemsBatch(
    toBuy,
    source: 'recipe',
  );
  if (!context.mounted) return;
  if (ok) {
    SnackBarUtils.showSuccess(
      context,
      context.l10n.shoppingItemsAddedToListSnack(
        toBuy.length,
        viewModel.activeList?.name ?? context.l10n.shoppingYourList,
      ),
    );
  } else {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.shoppingCouldNotAddIngredients,
    );
  }
}

/// A pantry that cannot be read leaves nothing off the list: adding a row the
/// user already has is the lesser harm.
Future<List<PantryItem>> _readPantry() async {
  final userId = ServiceLocator.get<PermissionService>().currentUserId;
  if (userId == null) return const [];
  try {
    return await ServiceLocator.get<PantryService>().getAll(userId);
  } on Object {
    return const [];
  }
}

class _RecipePickerSheet extends StatelessWidget {
  const _RecipePickerSheet({required this.recipes});

  final List<Recipe> recipes;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Text(
                l10n.shoppingFromRecipeTitle,
                style: AppTextStyles.titleLarge,
              ),
            ),
            if (recipes.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Text(l10n.shoppingFromRecipeEmpty),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in recipes)
                      ButleryListRow(
                        key: ValueKey('shopping-from-recipe-${r.id}'),
                        label: r.title,
                        onTap: () => Navigator.of(context).pop(r),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
