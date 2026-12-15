import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/butlery_divider.dart';

/// The rows above an imported recipe's form: where it came from and how many
/// fields still need a look. The fields themselves carry the marking.
class ImportReviewSummary extends StatelessWidget {
  final String? sourceHost;
  final int ingredientCount;
  final int stepCount;
  final int fieldsToCheck;

  const ImportReviewSummary({
    super.key,
    required this.sourceHost,
    required this.ingredientCount,
    required this.stepCount,
    required this.fieldsToCheck,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final line = BorderSide(color: colorScheme.outlineVariant);
    final base = AppTextStyles.bodyMedium.copyWith(
      color: colorScheme.onSurface,
    );
    final bold = AppTextStyles.bodyBold.copyWith(color: colorScheme.onSurface);

    final counts =
        '${l10n.importReviewIngredientCount(ingredientCount)} · '
        '${l10n.importReviewStepCount(stepCount)}';

    return Container(
      key: const ValueKey('importReviewSummary'),
      margin: const EdgeInsets.only(bottom: AppDimensions.space12),
      decoration: BoxDecoration(
        border: Border(top: line, bottom: line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(
              vertical: AppDimensions.space12,
            ),
            child: Text.rich(
              TextSpan(
                style: base,
                children: [
                  if (sourceHost != null) ...[
                    TextSpan(text: '${l10n.importReviewFrom} '),
                    TextSpan(text: sourceHost, style: bold),
                    const TextSpan(text: ' · '),
                  ],
                  TextSpan(text: counts),
                ],
              ),
            ),
          ),
          if (fieldsToCheck > 0) ...[
            const ButleryDivider(spacing: 1),
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space12,
              ),
              child: Text.rich(
                key: const ValueKey('importReviewFieldsToCheck'),
                TextSpan(
                  style: base,
                  children: [
                    TextSpan(
                      text: l10n.importReviewFieldsToCheck(fieldsToCheck),
                      style: bold,
                    ),
                    TextSpan(text: ', ${l10n.importReviewMarkedBelow}'),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
