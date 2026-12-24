import 'package:flutter/widgets.dart';

import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/viewmodels/account/consent_viewmodel.dart';
import 'package:butlery/widgets/consent/consent_renewal_dialog.dart';

/// Asks a signed-in person about the consents at start, when their version was
/// raised (BUT-465). The terms are a question of their own, asked by
/// `TermsGate`: a yes to them is no yes to a consent.
///
/// The person is checked again before the question, so nobody answers for the
/// account that was signed in when the check began.
Future<void> askConsentRenewal({
  required ConsentService consentService,
  required OwnProfileReader userService,
  required BuildContext? Function() currentContext,
}) async {
  final uid = userService.currentUserId;
  if (uid == null || uid.isEmpty) return;

  if (!await consentService.needsConsentRenewal()) return;

  // The renewal says what changed since the accepted version and keeps the
  // earlier choices as the starting point (#samtyckefornya), so the consent is
  // loaded before the dialog opens.
  final viewModel = ConsentViewModel(consentService: consentService);
  try {
    await viewModel.loadConsent();
    // The reads can finish when the start screen already stands still;
    // endOfFrame asks for the frame it waits for.
    await WidgetsBinding.instance.endOfFrame;
    if (userService.currentUserId != uid) return;
    final context = currentContext();
    if (context == null || !context.mounted) return;
    await ConsentRenewalDialog.show(context, viewModel: viewModel);
  } finally {
    viewModel.dispose();
  }
}
