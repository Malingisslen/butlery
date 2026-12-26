// lib/views/hem/week_review_band.dart
//
// "Förra veckans varor drogs av", for three days. Ångra only on the phone
// that took the groceries; after Ångra the band says so and loses the button.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_close_button.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/layout/heading_actions_row.dart';
import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';

class WeekReviewBandView extends StatelessWidget {
  const WeekReviewBandView({
    required this.canUndo,
    required this.retryLater,
    required this.failed,
    required this.busy,
    required this.onUndo,
    required this.onClose,
    super.key,
  });

  final bool canUndo;

  /// Ångra came before the settling reached the server.
  final bool retryLater;

  /// Ångra could not be written.
  final bool failed;
  final bool busy;
  final VoidCallback onUndo;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final text = retryLater
        ? l10n.hemWeekReviewUndoLater
        : failed
        ? l10n.hemWeekReviewUndoFailed
        : l10n.hemWeekReviewBand;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppDimensions.layoutMargin,
        AppDimensions.space12,
        AppDimensions.layoutMargin,
        0,
      ),
      child: ButleryCardSurface(
        padding: const EdgeInsetsDirectional.only(
          start: AppDimensions.space16,
          end: AppDimensions.space4,
        ),
        child: HeadingActionsRow(
          heading: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space8),
            child: Text(
              text,
              style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
            ),
          ),
          actions: [
            if (canUndo)
              ButleryTextButton(
                label: l10n.hemWeekReviewUndo,
                busy: busy,
                onPressed: busy ? null : onUndo,
              ),
            ButleryCloseButton(
              semanticLabel: l10n.commonClose,
              onPressed: onClose,
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
