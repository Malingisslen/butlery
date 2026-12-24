import 'package:flutter/widgets.dart';

import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/account/consent_viewmodel.dart';
import 'package:butlery/widgets/consent/consent_renewal_dialog.dart';
import 'package:butlery/widgets/consent/terms_renewal_dialog.dart';

/// The questions a signed-in person gets at start: first the terms, when they
/// were raised since the person accepted them (BUT-2681), then the consents,
/// when their version was (BUT-465). They are two questions because a yes to
/// the terms is no yes to a consent.
///
/// The person is checked again before each question, so nobody answers for the
/// account that was signed in when the check began.
Future<void> askStartupRenewals({
  required ConsentService consentService,
  required OwnProfileReader userService,
  required Future<void> Function(String uid) acceptTerms,
  required BuildContext? Function() currentContext,
}) async {
  final uid = userService.currentUserId;
  if (uid == null || uid.isEmpty) return;

  Future<BuildContext?> ready() async {
    // The reads can finish when the start screen already stands still;
    // endOfFrame asks for the frame it waits for.
    await WidgetsBinding.instance.endOfFrame;
    return userService.currentUserId == uid ? currentContext() : null;
  }

  if (await consentService.needsTermsAcceptance()) {
    final context = await ready();
    if (context == null) return;
    // A new Google or Apple account accepts the terms on its own page.
    if (!userService.termsPending && context.mounted) {
      await TermsRenewalDialog.show(context, onAccept: () => acceptTerms(uid));
    }
  }

  if (!await consentService.needsConsentRenewal()) return;

  // The renewal says what changed since the accepted version and keeps the
  // earlier choices as the starting point (#samtyckefornya), so the consent is
  // loaded before the dialog opens.
  final viewModel = ConsentViewModel(consentService: consentService);
  try {
    await viewModel.loadConsent();
    final context = await ready();
    if (context == null || !context.mounted) return;
    await ConsentRenewalDialog.show(context, viewModel: viewModel);
  } finally {
    viewModel.dispose();
  }
}
