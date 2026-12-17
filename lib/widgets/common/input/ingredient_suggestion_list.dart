import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// Autocomplete suggestion list for ingredient search.
/// Shared by the pantry add sheet and the ingredient search chip input.
class IngredientSuggestionList extends StatelessWidget {
  const IngredientSuggestionList({
    required this.results,
    required this.onTap,
    super.key,
  });

  final List<IngredientData> results;
  final void Function(IngredientData) onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: AppDimensions.space4),
      constraints: const BoxConstraints(
        maxHeight: AppDimensions.suggestionListMaxHeight,
      ),
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border.all(color: cs.outlineVariant),
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: results.length,
        itemBuilder: (context, index) {
          final ingredient = results[index];
          return Semantics(
            label: context.l10n.a11yAddIngredient,
            button: true,
            child: Material(
              type: MaterialType.transparency,
              child: PressFill(
                surface: PressSurface.base,
                child: InkWell(
                  key: ValueKey(ingredient.id),
                  onTap: () => onTap(ingredient),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space16,
                      vertical: AppDimensions.space8,
                    ),
                    child: Text(
                      ingredient.swedish,
                      style: AppTextStyles.bodyMedium,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
