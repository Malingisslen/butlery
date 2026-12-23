// lib/widgets/common/sheets/butlery_sheet_header.dart
//
// The head of a sheet: the title, and an action of its own at the end. It
// draws no × (U-13): the handle, the scrim and back close a sheet.
library;

import 'package:flutter/material.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

class ButlerySheetHeader extends StatelessWidget {
  const ButlerySheetHeader({
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
    this.trailingTopInset = 0,
    super.key,
  });

  final String title;

  final String? subtitle;

  /// An action at the end, such as a text button.
  final Widget? trailing;

  /// A glyph before the title, as the swap icon on the substitution sheet.
  final Widget? leading;

  /// Pushes [trailing] down, for a sheet whose first line is taller than the
  /// button.
  final double trailingTopInset;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppDimensions.layoutMargin,
        end: AppDimensions.space8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            ExcludeSemantics(child: leading!),
            const SizedBox(width: AppDimensions.space12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: AppTextStyles.titleLarge.copyWith(
                      color: cs.onSurface,
                    ),
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: AppTextStyles.captionBase.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null)
            Padding(
              padding: EdgeInsets.only(top: trailingTopInset),
              child: trailing,
            ),
        ],
      ),
    );
  }
}
