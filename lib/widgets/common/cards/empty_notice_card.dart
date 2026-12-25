/// The calm card an empty view shows in place of its list: a title and a line
/// of what to do
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/surfaces/butlery_card_surface.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';

class EmptyNoticeCard extends StatelessWidget {
  const EmptyNoticeCard({
    super.key,
    required this.title,
    required this.body,
    this.action,
  });

  final String title;
  final String body;

  /// The one action the card offers, if it offers one.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ButleryCardSurface(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space16 + AppDimensions.space4,
        vertical: AppDimensions.space24,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: AppTextStyles.titleLargeBold.copyWith(
                  color: cs.onSurface,
                ),
              ),
            ),
            const SizedBox(height: AppDimensions.space8),
            Text(
              body,
              style: AppTextStyles.bodyMedium.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: AppDimensions.space16),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
