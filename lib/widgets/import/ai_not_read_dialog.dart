import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

/// Tells the user why AI did not read the text an import needed it for. True
/// when the text is to be read with AI: the user's yes to it, or a new try.
/// Closing the dialog any other way means going on without AI.
Future<bool> askAboutAiReading(BuildContext context, AiNotRead reason) async {
  final l10n = context.l10n;
  final answer = await showButleryDialog<bool>(
    context: context,
    builder: (_) => switch (reason) {
      AiNotRead.consentMissing => ButleryDialog.confirm(
        title: l10n.textAiConsentTitle,
        message: _aiReadsLinks
            ? l10n.textAiConsentBodyAiLinks
            : l10n.textAiConsentBody,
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
