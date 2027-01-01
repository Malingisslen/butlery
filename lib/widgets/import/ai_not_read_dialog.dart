import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

/// Tells the user why AI did not read the text an import needed it for. True
/// when the text is to be read with AI: the user's yes to it, or a new try.
/// Closing the dialog any other way means going on without AI.
///
/// [note] is what a yes does to the screen behind the consent question. It
/// stands in a paragraph of its own: the consent text is a legal text, and
/// nothing is added to it.
Future<bool> askAboutAiReading(
  BuildContext context,
  AiNotRead reason, {
  String? note,
}) async {
  final l10n = context.l10n;
  final answer = await showButleryDialog<bool>(
    context: context,
    builder: (_) => switch (reason) {
      AiNotRead.consentMissing => ButleryDialog.confirm(
        title: l10n.textAiConsentTitle,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _aiReadsLinks
                  ? l10n.textAiConsentBodyAiLinks
                  : l10n.textAiConsentBody,
              style: AppTextStyles.bodyMedium,
            ),
            if (note != null) ...[
              const SizedBox(height: AppDimensions.space16),
              Text(note, style: AppTextStyles.bodyMedium),
            ],
          ],
        ),
        primaryLabel: l10n.textAiConsentAccept,
        cancelLabel: l10n.textAiConsentDecline,
      ),
      AiNotRead.unavailable => ButleryDialog.confirm(
        title: l10n.textAiUnavailableTitle,
        message: l10n.textAiUnavailableBody,
        primaryLabel: l10n.commonRetry,
        cancelLabel: l10n.textAiGoOnWithout,
      ),
      AiNotRead.quotaUsed => ButleryDialog.notice(
        title: l10n.textAiQuotaTitle,
        message: l10n.textAiQuotaBody,
        closeLabel: l10n.textAiGoOnWithout,
      ),
    },
  );
  return answer ?? false;
}

/// With AI for links on, the question also comes over a recipe the rules read,
/// so it cannot say that none was found (Malin 2026-12-27).
bool get _aiReadsLinks =>
    ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
      FeatureFlags.enableAiPageLines,
    ) ??
    false;
