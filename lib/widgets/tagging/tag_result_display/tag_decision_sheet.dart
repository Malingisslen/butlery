import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/tagging/tag_decision.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';

/// Why the app gave a status: its reason and the ingredients it rests on.
void showTagDecisionSheet(BuildContext context, TagDecision decision) {
  final cs = Theme.of(context).colorScheme;
  showButlerySheet<void>(
    context: context,
    builder: (context) => Padding(
      padding: const EdgeInsets.all(AppDimensions.space16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.tagDecisionWhyTitle,
            style: AppTextStyles.titleMedium,
          ),
          const SizedBox(height: AppDimensions.space12),
          Text(
            context.l10n.tagDecisionReason,
            style: AppTextStyles.labelMedium.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppDimensions.space4),
          Text(
            decision.reason,
            style: AppTextStyles.bodyMedium,
          ),
          if (decision.triggeringIngredients != null &&
              decision.triggeringIngredients!.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space12),
            Text(
              context.l10n.tagDecisionIngredients,
              style: AppTextStyles.labelMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppDimensions.space4),
            ...decision.triggeringIngredients!.map(
              (ingredient) => Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppDimensions.space12,
                  bottom: AppDimensions.space4,
                ),
                child: Row(
                  children: [
                    Text('·  ', style: AppTextStyles.bodyMedium),
                    Text(ingredient, style: AppTextStyles.bodyMedium),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: AppDimensions.space12),
        ],
      ),
    ),
  );
}
