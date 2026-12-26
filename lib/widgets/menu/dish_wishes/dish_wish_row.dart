import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/widgets/common/press_fill.dart';

/// One wished dish: its title, who wished it, and a heart with the count at
/// the end. The whole row is the heart: a tap puts the signed-in person's
/// heart on or off.
class DishWishRow extends StatelessWidget with ButleryFullBleedRow {
  const DishWishRow({
    required this.title,
    required this.hearts,
    required this.mine,
    required this.onToggle,
    this.wishedBy,
    super.key,
  });

  final String title;
  final String? wishedBy;
  final int hearts;
  final bool mine;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      container: true,
      button: true,
      toggled: mine,
      value: context.l10n.dishWishHeartCount(hearts),
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onToggle,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: ButleryRowInset.of(context),
                vertical: AppDimensions.space8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                        if (wishedBy != null)
                          Text(
                            context.l10n.dishWishesWishedBy(wishedBy!),
                            style: AppTextStyles.captionBase.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppDimensions.space12),
                  ExcludeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ButleryIcon(
                          mine ? ButleryIcons.heart : ButleryIcons.heartOutline,
                          color: mine ? cs.onSurface : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: AppDimensions.space4),
                        Text(
                          '$hearts',
                          style: AppTextStyles.bodyBold.copyWith(
                            color: cs.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
