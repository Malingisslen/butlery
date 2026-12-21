import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';

/// The questions behind the user's own allergy and diet list (GDPR
/// Art. 9(2)(a), BUT-2569). Onboarding, the settings page and Samtycken
/// ask through here, so one wording holds everywhere. A new
/// wording that asks for more raises
/// [UserAllergenPreferences.currentConsentVersion].
abstract final class OwnAllergenConsent {
  /// Asked before the first allergy or diet is stored. False for "Inte nu"
  /// and for a closed dialog.
  static Future<bool> ask(BuildContext context) async {
    final l10n = context.l10n;
    return await ConfirmationDialog.show(
          context,
          title: l10n.ownAllergenConsentTitle,
          message: l10n.ownAllergenConsentBody,
          primaryActionText: l10n.ownAllergenConsentAgree,
          secondaryActionText: l10n.ownAllergenConsentNotNow,
        ) ??
        false;
  }

  static Future<bool> confirmRemoval(BuildContext context) {
    final l10n = context.l10n;
    return ConfirmationDialogs.showDestructiveConfirmationDialog(
      context,
      title: l10n.ownAllergenRemoveTitle,
      message: l10n.ownAllergenRemoveBody,
      confirmText: l10n.commonDelete,
    );
  }
}
