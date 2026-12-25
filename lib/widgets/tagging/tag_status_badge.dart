import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';

/// What a status badge reports. It picks the notice tint and the one
/// on-colour that reads on it, so a badge never mixes a status colour with a
/// fill it was not measured on.
enum TagStatusTone {
  /// A health risk: the danger tint.
  danger,

  /// A status that is not known: the raised surface.
  neutral,
}

({Color fill, Color onColor}) _toneColors(
  BuildContext context,
  TagStatusTone tone,
) {
  final cs = Theme.of(context).colorScheme;
  switch (tone) {
    case TagStatusTone.danger:
      return (
        fill: context.modeColors.surfaceTintDanger,
        onColor: cs.onErrorContainer,
      );
    case TagStatusTone.neutral:
      return (
        fill: cs.surfaceContainerHighest,
        onColor: cs.onSurfaceVariant,
      );
  }
}

/// A small status tag: the notice tint with no border, icon and label in the
/// matching on-colour. The recipe page's allergens are these (BUT-2483).
class TagStatusBadge extends StatelessWidget {
  final TagStatusTone tone;
  final IconData icon;
  final String label;
  final String semanticLabel;

  const TagStatusBadge({
    super.key,
    required this.tone,
    required this.icon,
    required this.semanticLabel,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final (:fill, :onColor) = _toneColors(context, tone);
    return Semantics(
      label: semanticLabel,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space8,
          vertical: AppDimensions.space4,
        ),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ButleryIcon(
              icon,
              size: AppDimensions.iconSize14,
              color: onColor,
            ),
            const SizedBox(width: AppDimensions.space4),
            Flexible(
              child: ExcludeSemantics(
                child: Text(
                  label,
                  style: AppTextStyles.labelMedium.copyWith(color: onColor),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
