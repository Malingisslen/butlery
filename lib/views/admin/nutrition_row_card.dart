import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/tagging/nutrition_review.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/indicators/status_pill.dart';

/// One row of the nutrition list with its comparisons and the three actions.
class NutritionRowCard extends StatelessWidget {
  const NutritionRowCard({
    super.key,
    required this.row,
    required this.lv,
    required this.queued,
    required this.onApprove,
    required this.onWrong,
    required this.onEdit,
  });

  final NutritionReviewRow row;
  final NutritionLvRef? lv;
  final bool queued;
  final VoidCallback onApprove;
  final VoidCallback onWrong;
  final VoidCallback onEdit;

  static String _source(AppLocalizations l10n, NutritionComparison c) {
    final dev = '${c.deviation > 0 ? '+' : ''}${c.deviation}';
    return c.source == 'mvt'
        ? l10n.adminNutritionCompareMvt(c.theirs, c.ours, dev)
        : l10n.adminNutritionCompareUsda(c.theirs, c.ours, dev);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final muted = AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16,
        vertical: AppDimensions.space12,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppDimensions.space8,
            runSpacing: AppDimensions.space4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(row.name, style: AppTextStyles.titleSmall),
              if (row.isFlagged)
                StatusPill(label: l10n.adminNutritionVerdictFlag),
              if (row.verdict == NutritionRowVerdict.mixed)
                StatusPill(label: l10n.adminNutritionVerdictDisagree),
              if (queued)
                StatusPill(
                  key: ValueKey('nutrition-queued-${row.id}'),
                  label: l10n.adminNutritionQueuedMark,
                ),
            ],
          ),
          Text(l10n.adminNutritionRowFood(row.food, row.state), style: muted),
          Text(
            '${l10n.adminNutritionRowWeight(row.gPerDl)} · '
            '${l10n.adminNutritionRowUnits(row.units)}',
            style: muted,
          ),
          if (row.uses > 0)
            Text(l10n.adminNutritionRowUses(row.uses), style: muted),
          for (final c in row.comparisons)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space4),
              child: Text(
                _source(l10n, c),
                style: AppTextStyles.bodySmall.copyWith(
                  color: c.flagged ? cs.error : null,
                ),
              ),
            ),
          if (lv != null)
            Padding(
              padding: const EdgeInsets.only(top: AppDimensions.space4),
              child: Text(
                l10n.adminNutritionCompareLv(
                  lv!.grams.toString(),
                  lv!.unit,
                  lv!.name,
                ),
                style: AppTextStyles.bodySmall,
              ),
            ),
          Wrap(
            spacing: AppDimensions.space4,
            children: [
              ButleryTextButton(
                key: ValueKey('nutrition-approve-${row.id}'),
                label: l10n.adminNutritionApprove,
                onPressed: queued ? null : onApprove,
              ),
              ButleryTextButton(
                key: ValueKey('nutrition-wrong-${row.id}'),
                label: l10n.adminNutritionWrong,
                tone: ButleryTextButtonTone.danger,
                onPressed: queued ? null : onWrong,
              ),
              ButleryTextButton(
                key: ValueKey('nutrition-edit-${row.id}'),
                label: l10n.adminNutritionEdit,
                onPressed: queued ? null : onEdit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
