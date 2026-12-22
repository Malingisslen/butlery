import 'package:flutter/foundation.dart';

import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/models/account/user_consent.dart';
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

  @protected
  Future<bool> hasAiConsent() async {
    final override = hasAiConsentOverride;
    if (override != null) return override();
    final service = ServiceLocator.tryGet<ConsentService>();
    if (service == null) return false;
    return service.hasConsent(ConsentPurpose.aiProcessing);
  }

  /// Records the consent the user just gave, unless it is there already. False
  /// when it could not be saved, and then nothing may be sent.
  @protected
  Future<bool> recordAiConsent() async =>
      await hasAiConsent() || await _grantAiConsent();

  Future<bool> _grantAiConsent() async {
    final override = grantAiConsentOverride;
    if (override != null) return override();
    final service = ServiceLocator.tryGet<ConsentService>();
    if (service == null) return false;
    final existing = await service.getUserConsent();
    final purposes = (existing?.purposes ?? ConsentPurposes.defaults())
        .copyWith(aiProcessing: true);
    return service.saveConsent(purposes);
  }
}
