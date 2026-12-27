import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';

/// Tells the owner, in the recipe view, which part the dish still misses and
/// that the allergens cannot be checked until it is in (BUT-2518/2519 del 5).
/// The words "Ej kontrollerat" come from the allergen badge beside it; the
/// state is carried by text, never by colour alone.
///
/// Without [onAddNow] the reader is not the owner (BUT-681): the band says
/// what the link's web page says, and offers nothing to do about it.
class MissingPartViewBand extends StatelessWidget {
  const MissingPartViewBand({
    required this.parts,
    this.onAddNow,
    super.key,
  });

  final List<EmbeddedPart> parts;
  final VoidCallback? onAddNow;

  @override
  Widget build(BuildContext context) {
    final missing = [
      for (final p in parts)
        if (p.isMissing && p.heading.trim().isNotEmpty) p.heading.trim(),
    ];
    if (missing.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space8),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimensions.space12,
          vertical: AppDimensions.space8,
        ),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppDimensions.radiusCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in [
              if (onAddNow == null)
                for (final name in missing)
                  context.l10n.linkedRecipeMissingPart(name)
              else
                context.l10n.missingPartViewBand(missing.join(', ')),
            ])
              Text(
                line,
                style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
              ),
            if (onAddNow != null)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.minTouchTarget,
                  ),
                  child: ButleryTextButton(
                    key: const ValueKey('missing_part_view_action'),
                    label: context.l10n.missingPartViewAction,
                    onPressed: onAddNow,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
