// lib/widgets/common/list/butlery_disclosure_row.dart
//
// The heading of a section that folds: a title, a summary of what is folded
// away, and a chevron that turns when it opens. The page owns whether
// it is open and draws what it shows under the row, so what must stay
// visible while folded is the page's call, not this row's.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/utils/reduced_motion.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/layout/word_fit.dart';
import 'package:butlery/widgets/common/press_fill.dart';

class ButleryDisclosureRow extends StatelessWidget {
  const ButleryDisclosureRow({
    required this.title,
    required this.expanded,
    required this.onTap,
    this.summary,
    this.value,
    this.identifier,
    super.key,
  });

  final String title;

  /// Shown open or folded alike, so the folded row still says what it holds.
  final String? summary;

  /// What is chosen in the section, at the end of the row, for a row among
  /// others in a card. The title is then in the rows' own weight.
  final String? value;

  final bool expanded;
  final VoidCallback onTap;
  final String? identifier;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // One node read as one button, with its open or folded state.
    return Semantics(
      container: true,
      button: true,
      expanded: expanded,
      identifier: identifier,
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimensions.space8,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        WholeWordText(
                          title,
                          style:
                              (value == null
                                      ? AppTextStyles.bodyBold
                                      : AppTextStyles.bodyMedium)
                                  .copyWith(color: cs.onSurface),
                        ),
                        if (summary != null)
                          WholeWordText(
                            summary!,
                            style: AppTextStyles.captionBase.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (value case final value?) ...[
                    const SizedBox(width: AppDimensions.space8),
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: AppDimensions.space8),
                  ExcludeSemantics(
                    child: AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: AppMotion.micro.respectingMotion(context),
                      curve: AppMotion.curve,
                      child: ButleryIcon(
                        ButleryIcons.chevronDown,
                        color: cs.onSurfaceVariant,
                      ),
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
