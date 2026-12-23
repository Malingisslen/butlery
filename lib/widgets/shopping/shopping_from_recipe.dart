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
import 'package:butlery/viewmodels/unified_shopping_viewmodel.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/titled_list_sheet.dart';

/// "Från ett recept" on an empty list: pick one recipe and put what the
/// pantry does not cover on the open list.
Future<void> addRecipeToEmptyShoppingList(
  BuildContext context,
  UnifiedShoppingViewModel viewModel,
) async {
  // Held while the sheet is open: this is the list the rows are for.
  final list = viewModel.activeList;
  if (list == null || !viewModel.canEditActiveList) {
    SnackBarUtils.showFailure(
      context,
      what: context.l10n.shoppingNoEditPermission,
    );
    return;
  }
  final recipes = [
    ...ServiceLocator.get<UnifiedRecipeService>().libraryRecipes,
  ]..sort(compareRecipeTitles);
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

  final ok = await ServiceLocator.get<UnifiedShoppingService>().addItemsBatchTo(
    list.id,
    toBuy,
    source: 'recipe',
  );
  if (!context.mounted) return;
  if (ok) {
    SnackBarUtils.showSuccess(
      context,
      context.l10n.shoppingItemsAddedToListSnack(
        toBuy.length,
        list.name,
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
    return TitledListSheet(
      title: l10n.shoppingFromRecipeTitle,
      emptyText: l10n.shoppingFromRecipeEmpty,
      rows: [
        for (final r in recipes)
          ButleryListRow(
            key: ValueKey('shopping-from-recipe-${r.id}'),
            label: r.title,
            onTap: () => Navigator.of(context).pop(r),
          ),
      ],
    );
  }
}
