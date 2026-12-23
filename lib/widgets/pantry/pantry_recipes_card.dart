import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/cookbook_ordering.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/recipe_thumb.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

/// A recipe the pantry has something for: how many ingredients it would still
/// need, and which of the soon expiring items it uses.
class PantryRecipeMatch {
  const PantryRecipeMatch(this.recipe, this.missing, [this.uses = const []]);

  final Recipe recipe;
  final int missing;
  final List<PantryItem> uses;
}

String _nameKey(PantryItem item) => item.ingredientName.trim().toLowerCase();

/// How many different foods in [expiring] a recipe can still use: two rows of
/// the same food are one, and food past its date is none.
int cookableCount(List<PantryItem> expiring) => {
  for (final item in expiring)
    if (item.expiryStatus != PantryExpiryStatus.expired) _nameKey(item),
}.length;

/// With nothing in [expiring] that is still within its date: recipes with something at home, those missing
/// the fewest ingredients first. Otherwise the recipes that use something in
/// [expiring], those using the most of it first, then the fewest missing. Food
/// past its date is never a reason to cook. Ties keep the cookbook title order.
List<PantryRecipeMatch> matchRecipesToPantry(
  List<Recipe> recipes,
  List<PantryItem> pantry, {
  List<PantryItem> expiring = const [],
}) {
  final sorted = [...recipes]..sort(compareRecipeTitles);
  final soon = [
    for (final item in expiring)
      if (item.expiryStatus != PantryExpiryStatus.expired) item,
  ];
  final used = soon.isEmpty ? null : RecipePantryCheck.usedOf(soon);
  final matches = <PantryRecipeMatch>[];
  for (final recipe in sorted) {
    final uses = {
      for (final item in used?.call(recipe) ?? const <PantryItem>[])
        _nameKey(item): item,
    }.values.toList();
    if (used != null && uses.isEmpty) continue;
    final result = RecipePantryCheck.check(
      recipe,
      portions: recipe.portions ?? 1,
      pantry: pantry,
    );
    if (used == null &&
        result.coveredAtHome.isEmpty &&
        result.lessened.isEmpty) {
      continue;
    }
    matches.add(PantryRecipeMatch(recipe, result.toBuy.length, uses));
  }
  // List.sort is not stable, so the title order is kept by the index.
  final indexed = matches.indexed.toList()
    ..sort((a, b) {
      final byUses = b.$2.uses.length.compareTo(a.$2.uses.length);
      if (byUses != 0) return byUses;
      final byMissing = a.$2.missing.compareTo(b.$2.missing);
      return byMissing != 0 ? byMissing : a.$1.compareTo(b.$1);
    });
  return [for (final (_, m) in indexed) m];
}

/// The recipes "Visa recept" opens under its box: rows in one card (V-165).
class PantryRecipesCard extends StatefulWidget {
  const PantryRecipesCard({
    required this.matches,
    this.expiringCount = 0,
    super.key,
  });

  final List<PantryRecipeMatch> matches;

  /// How many items the recipes were matched against; zero when nothing is
  /// about to expire.
  final int expiringCount;

  /// Rows shown before "Visa alla", so the shelves below stay within reach.
  static const int firstRows = 10;

  @override
  State<PantryRecipesCard> createState() => _PantryRecipesCardState();
}

class _PantryRecipesCardState extends State<PantryRecipesCard> {
  bool _all = false;

  String _subtitle(AppLocalizations l10n, PantryRecipeMatch match) {
    final uses = match.uses;
    if (uses.isEmpty) {
      return match.missing == 0
          ? l10n.pantryRecipeHaveAll
          : l10n.pantryRecipeMissing(match.missing);
    }
    if (uses.length > 1 && uses.length == widget.expiringCount) {
      return uses.length == 2
          ? l10n.pantryRecipeUsesBoth
          : l10n.pantryRecipeUsesAll(uses.length);
    }
    final names = [for (final item in uses) item.ingredientName.toLowerCase()];
    final joined = names.length == 1
        ? names.single
        : l10n.pantryRecipeItemsJoin(
            names.sublist(0, names.length - 1).join(', '),
            names.last,
          );
    return l10n.pantryRecipeUses(joined);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final matches = widget.matches;
    if (matches.isEmpty) {
      return ButleryCardSurface(
        padding: const EdgeInsets.all(AppDimensions.space16),
        child: Text(
          widget.expiringCount > 0
              ? l10n.pantryRecipesEmptyExpiring
              : l10n.pantryRecipesEmpty,
          style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurfaceVariant),
        ),
      );
    }
    final shown = _all ? matches : matches.take(PantryRecipesCard.firstRows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ButleryRowGroup(
          onCard: true,
          rows: [
            for (final match in shown)
              ButleryItemRow(
                key: ValueKey('pantry-recipe-${match.recipe.id}'),
                leading: RecipeThumb(imageUrl: match.recipe.primaryImageUrl),
                title: match.recipe.title,
                subtitle: _subtitle(l10n, match),
                showChevron: true,
                onTap: () => Navigator.of(
                  context,
                ).pushNamed(Routes.recipeDetail, arguments: match.recipe),
              ),
          ],
        ),
        if (!_all && matches.length > PantryRecipesCard.firstRows)
          ButleryTextButton(
            key: const ValueKey('pantry-recipes-show-all'),
            label: l10n.pantryRecipesShowAll(matches.length),
            onPressed: () => setState(() => _all = true),
          ),
      ],
    );
  }
}
