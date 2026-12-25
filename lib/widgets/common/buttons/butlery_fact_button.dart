// lib/widgets/common/buttons/butlery_fact_button.dart
//
// A recipe fact that is also a button: a pill on a tinted surface, or the
// same fact as quiet text or an underlined link.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/list/butlery_chevron.dart';

/// Which colour the glyph takes. The words always stay on the ink colour.
enum ButleryFactButtonTone { neutral, rating, success }

/// How the fact is drawn: a filled pill, plain text, or underlined text.
/// [strong] is plain text in the heavier weight, for the line under a title.
/// [open] is a text link in the accent colour with a chevron after it, for a
/// fact that opens more.
enum ButleryFactButtonStyle { pill, text, link, strong, open }

class ButleryFactButton extends StatelessWidget {
  const ButleryFactButton({
    required this.label,
    required this.semanticLabel,
    required this.onPressed,
    this.icon,
    this.tone = ButleryFactButtonTone.neutral,
    this.style = ButleryFactButtonStyle.pill,
    this.done = false,
    super.key,
  });

  final String label;

  /// Names the action; the visible [label] carries the noun.
  final String semanticLabel;

  /// Null disables the pill: the same shape on the disabled colours.
  final VoidCallback? onPressed;
  final IconData? icon;
  final ButleryFactButtonTone tone;
  final ButleryFactButtonStyle style;

  /// A fact already settled: with a null [onPressed] it keeps its colours
  /// instead of looking switched off.
  final bool done;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final modeColors = context.modeColors;
    final enabled = onPressed != null;
    final lit = enabled || done;
    final isPill = style == ButleryFactButtonStyle.pill;
    final opens = style == ButleryFactButtonStyle.open;
    final glyphColor = !lit
        ? cs.onSurfaceVariant
        : switch (tone) {
            ButleryFactButtonTone.neutral => cs.onSurface,
            ButleryFactButtonTone.rating => modeColors.starGold,
            ButleryFactButtonTone.success => modeColors.success,
          };
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          ButleryIcon(icon!, size: AppDimensions.iconSizeS, color: glyphColor),
          const SizedBox(width: AppDimensions.space4),
        ],
        Flexible(
          child: Text(
            label,
            style:
                (style == ButleryFactButtonStyle.strong || opens
                        ? AppTextStyles.bodyBold
                        : AppTextStyles.bodySmall)
                    .copyWith(
                      color: !lit
                          ? cs.onSurfaceVariant
                          : opens
                          ? modeColors.textLink
                          : cs.onSurface,
                      decoration: style == ButleryFactButtonStyle.link
                          ? TextDecoration.underline
                          : null,
                    ),
          ),
        ),
        if (opens) ...[
          const SizedBox(width: AppDimensions.space4),
          ButleryChevron(color: modeColors.textLink),
        ],
      ],
    );
    final pill = isPill
        ? Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space12,
              vertical: AppDimensions.space8,
            ),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
            ),
            child: row,
          )
        : row;
    // The label and the visible words are concatenated by a screen reader, so
    // a label that is the visible text must not be read twice.
    final content = semanticLabel.toLowerCase().contains(label.toLowerCase())
        ? ExcludeSemantics(child: pill)
        : pill;
    if (!enabled) return Semantics(label: semanticLabel, child: content);
    return ButleryTapTarget(
      semanticLabel: semanticLabel,
      onTap: onPressed!,
      tight: !isPill,
      borderRadius: BorderRadius.circular(
        isPill ? AppDimensions.radiusPill : AppDimensions.radiusControl,
      ),
      child: content,
    );
  }
}

/// Facts in one running line, a dot between each.
class ButleryFactLine extends StatelessWidget {
  const ButleryFactLine({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final dot = Text(
      '\u00b7',
      style: AppTextStyles.bodySmall.copyWith(color: cs.onSurfaceVariant),
    );
    return Wrap(
      spacing: AppDimensions.space4,
      // A wrapped line keeps room between the two rows of touch targets.
      runSpacing: AppDimensions.space16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) ExcludeSemantics(child: dot),
          children[i],
        ],
      ],
    );
  }
}
