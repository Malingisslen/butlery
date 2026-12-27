import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/services/shopping/shopping_dietary_hints.dart';
import 'package:butlery/utils/allergen_label.dart';
import 'package:butlery/viewmodels/allergen_preferences_viewmodel.dart';
import 'package:butlery/widgets/common/dialogs/base_dialog.dart';
import 'package:butlery/widgets/consent/own_allergen_consent.dart';
import 'package:butlery/widgets/consent/usually_free_sheet.dart';

/// Offers to keep an allergen the user just said yes to in the week's wish
/// (Malin 2026-12-27). The wish may be about a child or a guest, so nothing is
/// added to the user's own list without this question.
abstract final class OwnAllergenOffer {
  /// False when the user turned down the consent question, so the caller does
  /// not go on asking. A no is stored nowhere: remembering it could hide a
  /// real allergy later.
  static Future<bool> show(BuildContext context, String allergen) async {
    if (!AllergenPreferenceOptions.allergens.containsKey(allergen) ||
        ShoppingDietaryHints.ignoredKeys.contains(allergen)) {
      return true;
    }
    final viewModel = AllergenPreferencesViewModel();
    try {
      return await _offer(context, viewModel, allergen);
    } finally {
      viewModel.dispose();
    }
  }

  static Future<bool> _offer(
    BuildContext context,
    AllergenPreferencesViewModel viewModel,
    String allergen,
  ) async {
    if (viewModel.settingsUnread || viewModel.isAllergenTracked(allergen)) {
      return true;
    }
    final l10n = context.l10n;
    final name = allergenLabel(l10n, allergen).toLowerCase();
    final isOwn = await ConfirmationDialog.show(
      context,
      title: l10n.menuAllergyKeepTitle(name),
      message: l10n.menuAllergyKeepBody(name),
      primaryActionText: l10n.menuAllergyKeepYes,
      secondaryActionText: l10n.menuAllergyKeepNo,
    );
    if (isOwn != true || !context.mounted) return true;

    while (true) {
      // The save replaces the whole list. One changed on another device is
      // refused and read into the profile, so the retry adds to that one.
      viewModel.discardChanges();
      if (viewModel.isAllergenTracked(allergen)) return true;
      final isFirstAllergen = viewModel.trackedAllergens.isEmpty;
      viewModel.toggleAllergen(allergen);
      if (viewModel.needsConsentToSave) {
        if (!await OwnAllergenConsent.ask(context) || !context.mounted) {
          return false;
        }
        viewModel.grantConsent();
      }
      final saved = !viewModel.settingsUnread && await viewModel.save();
      if (!context.mounted) return true;
      if (saved) {
        SnackBarUtils.showSuccess(context, l10n.menuAllergyKept);
        if (isFirstAllergen) await UsuallyFreeSheet.show(context);
        return true;
      }
      // A dialog, not a snackbar: the menu's receipt clears those, and the
      // user would believe the allergy was kept.
      final again = await ConfirmationDialog.show(
        context,
        title: l10n.menuAllergyKeepFailedTitle(name),
        message: l10n.menuAllergyKeepFailedBody(name),
        primaryActionText: l10n.commonRetry,
        secondaryActionText: l10n.commonClose,
      );
      if (again != true || !context.mounted) return true;
    }
  }
}
