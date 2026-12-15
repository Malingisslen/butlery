import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';

/// "Börja laga" in saffron beside a dark cart button that adds the recipe's
/// ingredients to the shopping list. The same bar on your own recipe and on
/// someone else's; saving a copy lives at the top of the page.
class RecipeActionBar extends StatelessWidget {
  const RecipeActionBar({
    super.key,
    required this.isOthersRecipe,
    required this.onStartCooking,
    required this.onAddToShoppingList,
    required this.addToShoppingListLabel,
    this.allAtHome = false,
    this.hasSteps = true,
    this.onWriteSteps,
  });

  final bool isOthersRecipe;
  final VoidCallback onStartCooking;
  final VoidCallback onAddToShoppingList;

  /// "Lägg {n} varor i inköpslistan" or "Lägg i inköpslistan" (Q4-03); the
  /// name a screen reader hears for the cart button.
  final String addToShoppingListLabel;

  /// Q6-09 = C: the pantry covers every ingredient, so the cart button is
  /// drawn inert and named "Allt finns hemma".
  final bool allAtHome;

  /// A recipe of your own without steps has nothing to cook yet, so the
  /// saffron action sends you to the editor instead of an empty cooking mode.
  final bool hasSteps;
  final VoidCallback? onWriteSteps;

  static const allAtHomeKey = ValueKey('test-recipe-detail-all-at-home');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;

    final writeSteps = !hasSteps && !isOthersRecipe && onWriteSteps != null;
    final startCooking = Semantics(
      identifier: writeSteps ? 'btn-write-steps' : 'btn-start-cooking',
      button: true,
      child: writeSteps
          ? HeroButton(
              key: const ValueKey('test-recipe-detail-write-steps'),
              label: l10n.cookingNoStepsWrite,
              onPressed: onWriteSteps,
            )
          : HeroButton(
              key: const ValueKey('test-recipe-detail-start-cooking'),
              label: l10n.recipeStartCookingTooltip,
              onPressed: onStartCooking,
            ),
    );

    final cart = allAtHome
        ? ButleryCartFab(
            key: allAtHomeKey,
            semanticLabel: l10n.recipeAllAtHome,
            onPressed: null,
          )
        : ButleryCartFab(
            key: const ValueKey('test-recipe-detail-add-to-list'),
            semanticLabel: addToShoppingListLabel,
            onPressed: onAddToShoppingList,
            mark: CartMark.plus,
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space12,
          vertical: AppDimensions.space8,
        ),
        child: Row(
          children: [
            Expanded(child: startCooking),
            const SizedBox(width: AppDimensions.space8),
            cart,
          ],
        ),
      ),
    );
  }
}
