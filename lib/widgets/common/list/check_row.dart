// lib/widgets/common/list/check_row.dart
//
// One thing in a list you tick: the
// box first, then the name in bold with an optional muted line under it, and
// a hairline under the row.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/list/card_row.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/input/butlery_checkbox.dart';
import 'package:butlery/widgets/common/press_fill.dart';

class CheckRow extends StatelessWidget {
  const CheckRow({
    required this.title,
    required this.checked,
    required this.onChanged,
    this.subtitle,
    this.divider = true,
    super.key,
  });

  final String title;
  final String? subtitle;
  final bool checked;
  final ValueChanged<bool> onChanged;

  /// Off for the last row of a card.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inset = ButleryRowInset.of(context);
    final row = Semantics(
      label: subtitle == null ? title : '$title, $subtitle',
      checked: checked,
      excludeSemantics: true,
      onTap: () => onChanged(!checked),
      child: PressFill(
        surface: PressSurface.base,
        child: InkWell(
          onTap: () => onChanged(!checked),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppDimensions.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: inset,
                vertical: AppDimensions.space12,
              ),
              child: Row(
                children: [
                  ButleryCheckboxMark(checked: checked),
                  const SizedBox(width: AppDimensions.space12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: AppTextStyles.bodyBold.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: cs.onSurfaceVariant,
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
    if (!divider) return row;
    final hairline = BorderSide(color: cs.outlineVariant);
    if (inset == 0) {
      return DecoratedBox(
        decoration: BoxDecoration(border: Border(bottom: hairline)),
        child: row,
      );
    }
    // In a card the hairline stops at the rows' margin, as the other rows'.
    return Stack(
      children: [
        row,
        PositionedDirectional(
          start: inset,
          end: inset,
          bottom: 0,
          child: ColoredBox(
            color: hairline.color,
            child: SizedBox(height: hairline.width),
          ),
        ),
      ],
    );
  }
}
