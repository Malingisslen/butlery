import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_tap_target.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';

/// A sub-heading in a recipe's ingredients or steps ("Deg", "Pot au feu").
///
/// Under the heading of a baked-in part (BUT-2519) it says which recipe the
/// part came from; with [onOpenSource] that line opens the original.
class RecipeSectionHeading extends StatelessWidget {
  const RecipeSectionHeading({
    required this.label,
    this.sourceTitle,
    this.onOpenSource,
    super.key,
  });

  final String label;

  /// The original's name, shown as "från Pot au feu".
  final String? sourceTitle;

  /// Opens the original; null when it is not among the loaded recipes.
  final VoidCallback? onOpenSource;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final heading = Semantics(
      header: true,
      child: Container(
        margin: const EdgeInsetsDirectional.symmetric(
          horizontal: AppDimensions.space12,
        ),
        padding: const EdgeInsetsDirectional.only(bottom: AppDimensions.space8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: Text(
          label.toUpperCase(),
          style: AppTextStyles.labelMedium.copyWith(
            color: cs.onSurfaceVariant,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
    final source = sourceTitle;
    return Padding(
      padding: const EdgeInsets.only(
        top: AppDimensions.space12,
        bottom: AppDimensions.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          heading,
          if (source != null && source.trim().isNotEmpty)
            _source(context, source.trim()),
        ],
      ),
    );
  }

  Widget _source(BuildContext context, String title) {
    final cs = Theme.of(context).colorScheme;
    final open = onOpenSource;
    final color = open == null ? cs.onSurfaceVariant : cs.onSurface;
    final line = Padding(
      padding: const EdgeInsetsDirectional.only(top: AppDimensions.space4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (open != null) ...[
            ButleryIcon(
              ButleryIcons.link,
              size: AppDimensions.iconSizeS,
              color: color,
            ),
            const SizedBox(width: AppDimensions.space4),
          ],
          Flexible(
            child: Text(
              context.l10n.recipePartFrom(title),
              style: AppTextStyles.bodySmall.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
    if (open == null) return line;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ButleryTapTarget(
        semanticLabel: context.l10n.a11yOpenPartSource,
        onTap: open,
        child: line,
      ),
    );
  }
}
