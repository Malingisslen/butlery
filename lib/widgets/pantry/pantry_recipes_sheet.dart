import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/shopping/recipe_pantry_check.dart';
import 'package:butlery/services/tagging/cookbook_ordering.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// A recipe the pantry covers at least one ingredient of, and how many
/// ingredients it would still need.
class PantryRecipeMatch {
  const PantryRecipeMatch(this.recipe, this.missing);

  final Recipe recipe;
  final int missing;
}

/// Recipes with something at home, those missing the fewest ingredients first;
/// ties keep the cookbook title order.
List<PantryRecipeMatch> matchRecipesToPantry(
  List<Recipe> recipes,
  List<PantryItem> pantry,
) {
  final sorted = [...recipes]..sort(compareRecipeTitles);
  final matches = <PantryRecipeMatch>[];
  for (final recipe in sorted) {
    final result = RecipePantryCheck.check(
      recipe,
      portions: recipe.portions ?? 1,
      pantry: pantry,
    );
    if (result.coveredAtHome.isEmpty && result.lessened.isEmpty) continue;
    matches.add(PantryRecipeMatch(recipe, result.toBuy.length));
  }
  // List.sort is not stable, so the title order is kept by the index.
  final indexed = matches.indexed.toList()
    ..sort((a, b) {
      final byMissing = a.$2.missing.compareTo(b.$2.missing);
      return byMissing != 0 ? byMissing : a.$1.compareTo(b.$1);
    });
  return [for (final (_, m) in indexed) m];
}

/// "Visa recept" in the pantry: what the user can cook with what is at home.
Future<void> showPantryRecipesSheet(
  BuildContext context,
  List<PantryItem> pantry,
) {
  final matches = matchRecipesToPantry(
    ServiceLocator.get<UnifiedRecipeService>().recipes,
    pantry,
  );
  return showButlerySheet<void>(
    context: context,
    builder: (_) => PantryRecipesSheet(matches: matches),
  );
}

class PantryRecipesSheet extends StatelessWidget {
  const PantryRecipesSheet({required this.matches, super.key});

  final List<PantryRecipeMatch> matches;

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
                l10n.pantryRecipesTitle,
                style: AppTextStyles.titleLarge,
              ),
            ),
            if (matches.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppDimensions.space16),
                child: Text(l10n.pantryRecipesEmpty),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final m in matches)
                      ButleryListRow(
                        key: ValueKey('pantry-recipe-${m.recipe.id}'),
                        label: m.recipe.title,
                        subtitle: m.missing == 0
                            ? l10n.pantryRecipeHaveAll
                            : l10n.pantryRecipeMissing(m.missing),
                        onTap: () {
                          final navigator = Navigator.of(context);
                          navigator.pop();
                          navigator.pushNamed(
                            Routes.recipeDetail,
                            arguments: m.recipe,
                          );
                        },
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
