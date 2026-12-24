// lib/widgets/recipe/recipe_tags_row.dart
//
// The "Taggar" row of "Om receptet": the recipe page names the recipe's tags here
// (Malin 2026-12-20).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/tagging/tag_display_utils.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/surfaces/butlery_outlined_box.dart';
import 'package:butlery/widgets/tagging/uncertain_tags_line.dart';

/// The recipe's effective tags as pills, own additions first and picked out
/// by a heavier border, and the way to change them.
class RecipeTagsRow extends StatelessWidget {
  const RecipeTagsRow({required this.recipe, this.onManageTags, super.key});

  final Recipe recipe;

  /// Opens "Hantera taggar", for whoever may change them. With it the heading
  /// is drawn even when the recipe has no tags yet.
  final VoidCallback? onManageTags;

  /// The tags the row shows; empty means the row is left out.
  static List<String> topTags(Recipe recipe) {
    final auto = recipe.tagResult?.tags ?? <String>{};
    final added = recipe.tagOverrides?.addedTags ?? <String>{};
    final removed = recipe.tagOverrides?.removedTags ?? <String>{};
    return TagDisplayUtils.getTopTags(
      auto.union(added).difference(removed),
      added,
      limit: 5,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tags = topTags(recipe);
    final manage = onManageTags;
    if (tags.isEmpty && manage == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final added = recipe.tagOverrides?.addedTags ?? <String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (manage == null)
          _heading(context)
        else
          // The button goes to a line of its own when the text is large.
          SizedBox(
            width: double.infinity,
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.start,
              children: [
                _heading(context),
                ButleryTextButton(
                  label: context.l10n.tagManageTags,
                  tone: ButleryTextButtonTone.link,
                  onPressed: manage,
                ),
              ],
            ),
          ),
        const SizedBox(height: AppDimensions.space4),
        Wrap(
          spacing: AppDimensions.space4,
          runSpacing: AppDimensions.space4,
          children: tags.map((tag) {
            final isUserAdded = added.contains(tag);
            return ButleryOutlinedBox(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space12,
                vertical: AppDimensions.space4,
              ),
              color: cs.surface,
              radius: AppDimensions.radiusPill,
              borderColor: isUserAdded ? cs.onSurface : cs.outlineVariant,
              borderWidth: isUserAdded
                  ? AppDimensions.borderWidthOutlinedEdge
                  : AppDimensions.borderWidthStandard,
              child: Text(
                TagDisplayUtils.getDisplayName(tag),
                style: AppTextStyles.labelMedium.copyWith(
                  color: cs.onSurface,
                ),
              ),
            );
          }).toList(),
        ),
        if (UncertainTagsLine.appliesTo(recipe.tagResult)) ...[
          const SizedBox(height: AppDimensions.space8),
          UncertainTagsLine(tagResult: recipe.tagResult!),
        ],
      ],
    );
  }

  Widget _heading(BuildContext context) => Semantics(
    header: true,
    child: Text(context.l10n.recipeTags, style: AppTextStyles.titleMedium),
  );
}
