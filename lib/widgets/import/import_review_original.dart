import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/navigation/underline_tabs.dart';

/// The two views of an imported recipe in the review step.
enum ImportReviewTab { recipe, original }

/// "Recept" and "Original" over the review: the form, or the text the recipe
/// was read from. Shown only when there is a text to show.
class ImportReviewTabs extends StatelessWidget {
  const ImportReviewTabs({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  final ImportReviewTab selected;
  final ValueChanged<ImportReviewTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space12),
      child: UnderlineTabs<ImportReviewTab>(
        key: const ValueKey('importReviewTabs'),
        values: ImportReviewTab.values,
        labelOf: (tab) => switch (tab) {
          ImportReviewTab.recipe => l10n.importReviewTabRecipe,
          ImportReviewTab.original => l10n.importReviewTabOriginal,
        },
        selected: selected,
        onChanged: onChanged,
      ),
    );
  }
}

/// The text the recipe was read from, selectable so a line can be copied.
class ImportReviewOriginal extends StatelessWidget {
  const ImportReviewOriginal({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('importReviewOriginal'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppDimensions.space12),
          child: Text(
            context.l10n.importOriginalCaption,
            style: AppTextStyles.bodyMedium.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(AppDimensions.space12),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: SelectableText(
            text,
            style: AppTextStyles.bodyMedium.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}
