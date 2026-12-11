// lib/widgets/common/buttons/butlery_fact_button.dart
//
// A recipe fact that is also a button: a pill on a tinted surface.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';

/// Which colour the glyph takes. The words always stay on the ink colour.
enum ButleryFactButtonTone { neutral, rating, success }

class ButleryFactButton extends StatelessWidget {
  const ButleryFactButton({
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.icon,
    this.tone = ButleryFactButtonTone.neutral,
    super.key,
  });

  final String label;

  /// Names the action; the visible [label] carries the noun.
  final String semanticLabel;

  /// Null disables the pill: the same shape on the disabled colours.
  final VoidCallback? onPressed;
  final IconData? icon;
  final ButleryFactButtonTone tone;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final modeColors = context.modeColors;
    final enabled = onPressed != null;
    final glyphColor = !enabled
        ? cs.onSurfaceVariant
        : switch (tone) {
            ButleryFactButtonTone.neutral => cs.onSurface,
            ButleryFactButtonTone.rating => modeColors.starGold,
            ButleryFactButtonTone.success => modeColors.success,
          };
    final pill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space12,
        vertical: AppDimensions.space8,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            ButleryIcon(
              icon!,
              size: AppDimensions.iconSizeS,
              color: glyphColor,
            ),
            const SizedBox(width: AppDimensions.space4),
          ],
          Flexible(
            child: Text(
              label,
              style: AppTextStyles.bodySmall.copyWith(
                color: enabled ? cs.onSurface : cs.onSurfaceVariant,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
    // The label and the visible words are concatenated by a screen reader, so
    // a label that is the visible text must not be read twice.
    final content = semanticLabel == label
        ? ExcludeSemantics(child: pill)
        : pill;
    if (!enabled) return Semantics(label: semanticLabel, child: content);
    return ButleryTapTarget(
      semanticLabel: semanticLabel,
      onTap: onPressed!,
      borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
      child: content,
    );
  }
}
