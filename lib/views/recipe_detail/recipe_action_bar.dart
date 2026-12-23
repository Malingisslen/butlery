import 'package:flutter/material.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_cart_fab.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// "Börja laga" in saffron beside a dark cart button that adds the recipe's
/// ingredients to the shopping list. The same bar on your own recipe and on
/// someone else's.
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
    this.onSaveCopy,
    this.resumeStep,
    this.resumeTotal,
    this.onResume,
  });

  final bool isOthersRecipe;
  final VoidCallback onStartCooking;
  final VoidCallback onAddToShoppingList;

  /// "Lägg {n} varor i inköpslistan" or "Lägg i inköpslistan" (Q4-03); the
  /// name a screen reader hears for the cart button.
  final String addToShoppingListLabel;

  /// Q6-09: the pantry covers every ingredient, so the cart button is drawn
  /// inert and "Allt finns hemma" is written beside "Börja laga".
  final bool allAtHome;

  /// A recipe of your own without steps has nothing to cook yet, so the
  /// saffron action sends you to the editor instead of an empty cooking mode.
  final bool hasSteps;
  final VoidCallback? onWriteSteps;

  /// LA-10: on someone else's recipe without steps there is nothing to cook
  /// and nothing of theirs to edit, so the saffron action saves your own copy
  /// to write the steps in.
  final VoidCallback? onSaveCopy;

  /// The step the cook stopped at (1-based) out of [resumeTotal]. With
  /// [onResume] the bar offers to pick up there.
  final int? resumeStep;
  final int? resumeTotal;
  final VoidCallback? onResume;

  /// R-56: both buttons are this tall.
  static const double _height = 46;

  static const saveCopyKey = ValueKey('test-recipe-detail-footer-save-copy');
  static const allAtHomeKey = ValueKey('test-recipe-detail-all-at-home');
  static const allAtHomeTextKey = ValueKey(
    'test-recipe-detail-all-at-home-text',
  );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = context.l10n;

    final writeSteps = !hasSteps && !isOthersRecipe && onWriteSteps != null;
    final saveCopy = !hasSteps && isOthersRecipe && onSaveCopy != null;
    final startCooking = Semantics(
      identifier: writeSteps
          ? 'btn-write-steps'
          : saveCopy
          ? 'btn-save-copy'
          : 'btn-start-cooking',
      button: true,
      child: saveCopy
          ? HeroButton(
              key: saveCopyKey,
              label: l10n.cookingNoStepsSaveCopy,
              onPressed: onSaveCopy,
            )
          : writeSteps
          ? HeroButton(
              key: const ValueKey('test-recipe-detail-write-steps'),
              label: l10n.cookingNoStepsWrite,
              onPressed: onWriteSteps,
            )
          : HeroButton(
              key: const ValueKey('test-recipe-detail-start-cooking'),
              label: l10n.recipeStartCookingTooltip,
              icon: ButleryIcons.utensils,
              minimumSize: const Size(double.infinity, _height),
              onPressed: onStartCooking,
            ),
    );

    final cart = allAtHome
        ? ButleryCartFab(
            key: allAtHomeKey,
            square: true,
            semanticLabel: l10n.recipeAllAtHome,
            onPressed: null,
          )
        : ButleryCartFab(
            key: const ValueKey('test-recipe-detail-add-to-list'),
            semanticLabel: addToShoppingListLabel,
            onPressed: onAddToShoppingList,
            mark: CartMark.plus,
            square: true,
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (resumeStep != null && resumeTotal != null && onResume != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppDimensions.space8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.recipeResumeStep(resumeStep!, resumeTotal!),
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    ButleryTextButton(
                      key: const ValueKey('test-recipe-detail-resume'),
                      onPressed: onResume,
                      label: l10n.recipeResumeAction,
                    ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // The text takes a share of the row, not what is left over, so
                // a large text scale wraps the words instead of squeezing the
                // button's own label.
                Expanded(flex: allAtHome ? 5 : 1, child: startCooking),
                if (allAtHome) ...[
                  const SizedBox(width: AppDimensions.space8),
                  Expanded(
                    flex: 4,
                    // The cart button already carries this name for a screen
                    // reader; reading the text too would say it twice.
                    child: ExcludeSemantics(
                      child: Text(
                        l10n.recipeAllAtHome,
                        key: allAtHomeTextKey,
                        textAlign: TextAlign.end,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: AppDimensions.space8),
                cart,
              ],
            ),
          ],
        ),
      ),
    );
  }
}
