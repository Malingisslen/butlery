// lib/widgets/common/buttons/butlery_fact_button.dart
//
// A recipe fact that is also a button: a pill on a tinted surface, or the
// same fact as quiet text or an underlined link.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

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
    return _FactWrap(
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

/// A [Wrap] of facts with a separator at every odd child, drawn only between
/// two facts that share its line.
class _FactWrap extends Wrap {
  const _FactWrap({
    required super.spacing,
    required super.runSpacing,
    required super.crossAxisAlignment,
    required super.children,
  });

  @override
  RenderWrap createRenderObject(BuildContext context) => _RenderFactWrap(
    spacing: spacing,
    runSpacing: runSpacing,
    crossAxisAlignment: crossAxisAlignment,
    textDirection: Directionality.of(context),
  );
}

class _RenderFactWrap extends RenderWrap {
  _RenderFactWrap({
    super.spacing,
    super.runSpacing,
    super.crossAxisAlignment,
    super.textDirection,
  });

  final _hidden = <RenderBox>{};

  static Rect _rectOf(RenderBox child) =>
      (child.parentData! as WrapParentData).offset & child.size;

  static bool _sameLine(RenderBox a, RenderBox b) =>
      _rectOf(a).top < _rectOf(b).bottom && _rectOf(b).top < _rectOf(a).bottom;

  @override
  void performLayout() {
    super.performLayout();
    _hidden.clear();
    final children = getChildrenAsList();
    for (var i = 1; i < children.length - 1; i += 2) {
      final dot = children[i];
      final before = _sameLine(children[i - 1], dot);
      final after = _sameLine(dot, children[i + 1]);
      if (before && after) continue;
      _hidden.add(dot);
      if (!before && !after) {
        // Alone on its line: the line goes with it.
        final gone = dot.size.height + runSpacing;
        for (final child in children.skip(i + 1)) {
          (child.parentData! as WrapParentData).offset -= Offset(0, gone);
        }
        size = constraints.constrain(Size(size.width, size.height - gone));
      }
      if (before || !after) continue;
      // The separator opens the line, so the facts on it move up to the edge.
      final step = dot.size.width + spacing;
      final shift = textDirection == TextDirection.rtl ? step : -step;
      for (final child in children.skip(i + 1)) {
        if (!_sameLine(dot, child)) break;
        (child.parentData! as WrapParentData).offset += Offset(shift, 0);
      }
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (_hidden.contains(child)) continue;
      context.paintChild(
        child,
        (child.parentData! as WrapParentData).offset + offset,
      );
    }
  }
}
