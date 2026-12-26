import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

/// What "Innehåller inte" means: a food that is usually free of something is
/// shown as free (Malin 2026-12-25). Shown when the first allergy is stored,
/// and from the row on the allergy page.
class UsuallyFreeSheet extends StatelessWidget {
  const UsuallyFreeSheet({super.key});

  static Future<void> show(BuildContext context) => showButlerySheet<void>(
    context: context,
    builder: (_) => const UsuallyFreeSheet(),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButlerySheetFrame(
      title: l10n.allergenUsuallyTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final paragraph in [
            l10n.allergenUsuallyRule,
            l10n.allergenUsuallyPackage,
            l10n.allergenUsuallyUnchecked,
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: AppDimensions.space12),
              child: Text(paragraph, style: AppTextStyles.bodyMedium),
            ),
          const SizedBox(height: AppDimensions.space4),
          ActionButtons.primaryButton(
            context,
            label: l10n.allergenUsuallyUnderstood,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
