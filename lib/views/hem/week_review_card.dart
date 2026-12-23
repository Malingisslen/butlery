// lib/views/hem/week_review_card.dart
//
// "Hur gick veckan?" (hushållet del 8). The cross only hides the card on this
// phone and deducts nothing; the close button's name says the groceries still
// go on Thursday, so the card itself stays two lines and two buttons.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/menu/week_review/week_review_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

class WeekReviewCardView extends StatelessWidget {
  const WeekReviewCardView({
    required this.card,
    required this.busy,
    required this.failed,
    required this.onConfirm,
    required this.onChange,
    required this.onHide,
    super.key,
  });

  final WeekReviewCard card;
  final bool busy;

  /// The last answer could not be written.
  final bool failed;
  final VoidCallback onConfirm;
  final VoidCallback onChange;
  final VoidCallback onHide;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space12,
        AppDimensions.layoutMargin,
        0,
      ),
      child: ButleryCardSurface(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppDimensions.space16,
          AppDimensions.space12,
          AppDimensions.space4,
          AppDimensions.space12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: AppDimensions.space8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            l10n.hemWeekReviewTitle,
                            style: AppTextStyles.titleMedium.copyWith(
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppDimensions.space4),
                        Text(
                          l10n.hemWeekReviewLine(card.dinners.length),
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                ButleryCloseButton(
                  semanticLabel: l10n.a11yWeekReviewHide,
                  // A null onPressed would pop the route instead.
                  onPressed: busy ? () {} : onHide,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
            if (card.refusedBefore || failed) ...[
              const SizedBox(height: AppDimensions.space8),
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  end: AppDimensions.space12,
                ),
                child: InlineError(
                  what: failed
                      ? l10n.hemWeekReviewSaveFailed
                      : l10n.hemWeekReviewRefused,
                ),
              ),
            ],
            const SizedBox(height: AppDimensions.space12),
            Padding(
              padding: const EdgeInsetsDirectional.only(
                end: AppDimensions.space12,
              ),
              child: Row(
                children: [
                  HeroButton(
                    label: l10n.hemWeekReviewConfirm,
                    onPressed: busy ? null : onConfirm,
                    busy: busy,
                    minimumSize: const Size(
                      0,
                      AppDimensions.buttonVisualHeight,
                    ),
                  ),
                  const SizedBox(width: AppDimensions.space8),
                  ButleryTextButton(
                    label: l10n.hemWeekReviewChange,
                    onPressed: busy ? null : onChange,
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
