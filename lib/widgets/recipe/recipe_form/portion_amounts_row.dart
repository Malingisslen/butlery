/// The row under "Portioner": the amounts are only restated on a press.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/recipe_form/portion_amounts.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

class PortionAmountsRow extends StatelessWidget {
  const PortionAmountsRow({
    required this.status,
    required this.amountsPortions,
    required this.portions,
    required this.onRecalculate,
    required this.onUndo,
    super.key,
  });

  final PortionAmountsStatus status;
  final int amountsPortions;
  final int portions;
  final VoidCallback onRecalculate;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final offers = status == PortionAmountsStatus.offer;
    // A Wrap, so the action moves under the sentence when there is no room.
    final content = SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              offers
                  ? l10n.recipeAmountsAreFor(amountsPortions)
                  : l10n.recipeAmountsRecalculated(portions),
              style: AppTextStyles.bodySmall.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          ButleryTextButton(
            label: offers
                ? l10n.recipeAmountsRecalculate(portions)
                : l10n.commonUndo,
            tone: ButleryTextButtonTone.neutral,
            dense: true,
            onPressed: offers ? onRecalculate : onUndo,
          ),
        ],
      ),
    );
    if (!offers) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.modeColors.surfaceCard,
        borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
      ),
      child: Padding(
        // Narrow sides: the button brings its own padding, and the card has
        // to hold one line on a 360 dp phone.
        padding: const EdgeInsets.fromLTRB(
          AppDimensions.space8,
          AppDimensions.space4,
          0,
          AppDimensions.space4,
        ),
        child: content,
      ),
    );
  }
}
