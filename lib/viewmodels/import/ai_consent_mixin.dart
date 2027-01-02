import 'package:flutter/foundation.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/ai_reading_no_store.dart';
import 'package:butlery/services/account/consent_service.dart';

/// The AI-processing consent an import needs before it sends a photo or a text
/// to be read. Asked in the import itself, and recorded through
/// [ConsentService] before anything is sent.
mixin AiConsentMixin {
  /// Test seams for the consent store.
  @visibleForTesting
  Future<bool> Function()? hasAiConsentOverride;
  @visibleForTesting
  Future<bool> Function()? grantAiConsentOverride;
  @visibleForTesting
  Future<void> Function()? keepAiNoOverride;

  @protected
  Future<bool> hasAiConsent() async {
    final override = hasAiConsentOverride;
    if (override != null) return override();
    final service = ServiceLocator.tryGet<ConsentService>();
    if (service == null) return false;
    return service.hasConsent(ConsentPurpose.aiProcessing);
  }

  /// Records the consent the user just gave, unless the server has it already.
  /// False when it could not be saved, and then nothing may be sent.
  @protected
  Future<bool> recordAiConsent() async {
    final override = grantAiConsentOverride;
    if (override != null) return override();
    final service = ServiceLocator.tryGet<ConsentService>();
    if (service == null) return false;
    return service.grantPurpose(ConsentPurpose.aiProcessing);
  }

  /// [recordAiConsent] for a yes given just now; an error is a yes not saved.
  Future<bool> saveAiYes() async {
    try {
      return await recordAiConsent();
    } catch (e) {
      AppLogger.error('AI consent could not be saved', e);
      return false;
    }
  }

  /// Keeps the user's no, so a link import does not ask again.
  @protected
  Future<void> keepAiNo() async {
    final override = keepAiNoOverride;
    if (override != null) return override();
    await ServiceLocator.tryGet<AiReadingNoStore>()?.saveNo();
  }
}
