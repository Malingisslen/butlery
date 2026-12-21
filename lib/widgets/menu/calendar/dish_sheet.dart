/// The sheet a tap on a planned dish opens: the dish's own actions, then a
/// few dishes to swap it for, so a swap needs no second dialog.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/recipe_thumb.dart';

enum DishAction { recipe, whoEats, cook, swapBack, search, move, remove }

/// What the sheet closes with: an action, or a suggested dish to swap in.
class DishSheetResult {
  const DishSheetResult.action(DishAction this.action) : swapTo = null;
  const DishSheetResult.swap(Recipe this.swapTo) : action = null;

  final DishAction? action;
  final Recipe? swapTo;
}

class DishSheet extends StatefulWidget {
  const DishSheet({
    super.key,
    required this.title,
    required this.subtitle,
    this.showRecipe = true,
    required this.showWhoEats,
    this.cookValue,
    required this.loadSuggestions,
    this.allergenLine,
    this.swapBackTitle,
  });

  /// The allergen verdict for the dish, drawn under the heading; null says
  /// nothing.
  final Widget? allergenLine;

  /// The dish "Byt rätt" replaced; null hides "Byt tillbaka".
  final String? swapBackTitle;

  final String title;
  final String subtitle;
  final bool showRecipe;
  final bool showWhoEats;

  /// Who cooks, as the row's value ("Du", a name, "Ingen än"). Null hides the
  /// row: only an adult on a household week may set a cook.
  final String? cookValue;
  final Future<List<Recipe>> Function() loadSuggestions;

  @override
  State<DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<DishSheet> {
  List<Recipe>? _suggestions;

  @override
  void initState() {
    super.initState();
    widget
        .loadSuggestions()
        .then((list) {
          if (mounted) setState(() => _suggestions = list);
        })
        .catchError((Object _) {
          // No pool means no suggestions; the search row still works.
          if (mounted) setState(() => _suggestions = const []);
        });
  }

  void _close(DishSheetResult result) => Navigator.of(context).pop(result);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final suggestions = _suggestions;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppDimensions.space16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: AppTextStyles.titleSmall.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                  Text(
                    widget.subtitle,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  if (widget.allergenLine case final line?)
                    Padding(
                      key: const ValueKey('dish-sheet-allergen'),
                      padding: const EdgeInsets.only(top: AppDimensions.space4),
                      child: line,
                    ),
                ],
              ),
            ),
            if (widget.showRecipe)
              _row(
                ButleryIcons.utensils,
                l10n.weeklyMealActionsOpenRecipe,
                DishAction.recipe,
              ),
            if (widget.showWhoEats)
              _row(
                ButleryIcons.users,
                l10n.weeklyMealActionsWhoEats,
                DishAction.whoEats,
              ),
            if (widget.cookValue case final value?)
              _row(
                ButleryIcons.user,
                l10n.weeklyMealActionCook,
                DishAction.cook,
                value: value,
              ),
            if (widget.swapBackTitle case final title?)
              _row(
                ButleryIcons.swapHorizontal,
                l10n.weeklyMealActionsSwapBack(title),
                DishAction.swapBack,
              ),
            _row(
              ButleryIcons.arrowRight,
              l10n.weeklyMealActionsMove,
              DishAction.move,
            ),
            _row(
              ButleryIcons.trash2,
              l10n.weeklyMealActionsRemove,
              DishAction.remove,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space16,
                AppDimensions.space16,
                AppDimensions.space16,
                AppDimensions.space4,
              ),
              child: Text(
                l10n.weeklyMealSheetSwapHeading,
                style: AppTextStyles.labelLarge.copyWith(color: cs.onSurface),
              ),
            ),
            if (suggestions == null)
              const SizedBox(height: 48, child: Center(child: PlateLine()))
            else
              for (final recipe in suggestions)
                ButleryItemRow(
                  key: ValueKey('dish-sheet-swap-${recipe.id}'),
                  leading: RecipeThumb(imageUrl: recipe.primaryImageUrl),
                  title: recipe.title,
                  subtitle: recipe.timeMinutes == null
                      ? null
                      : l10n.weeklyMealSheetMinutes(recipe.timeMinutes!),
                  onTap: () => _close(DishSheetResult.swap(recipe)),
                ),
            _row(
              ButleryIcons.search,
              l10n.weeklyMealSheetSearchAll,
              DishAction.search,
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String label,
    DishAction action, {
    String? value,
  }) {
    final cs = Theme.of(context).colorScheme;
    return ButleryItemRow(
      key: ValueKey('dish-sheet-${action.name}'),
      leading: ButleryIcon(icon, color: cs.secondary),
      title: label,
      trailing: value == null
          ? null
          : Text(
              value,
              style: AppTextStyles.bodySmall.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
      onTap: () => _close(DishSheetResult.action(action)),
    );
  }
}
