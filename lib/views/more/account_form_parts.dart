// lib/views/more/account_form_parts.dart
//
// What the E-postadress, Lösenord and Inloggningssätt sheets under Konto &
// säkerhet are built from, so the three draw the same frame, button and
// failure line.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/account_security_viewmodel.dart';
import 'package:butlery/views/auth/mfa_challenge_view.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_header.dart';

/// The sheet's head and a scrolling body that stays above the keyboard.
class AccountSheetFrame extends StatelessWidget {
  const AccountSheetFrame({
    required this.title,
    required this.child,
    super.key,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ButlerySheetHeader(
              title: title,
              closeLabel: context.l10n.commonClose,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppDimensions.space24,
                AppDimensions.space8,
                AppDimensions.space24,
                AppDimensions.space24,
              ),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// The form's one primary button, last in the sheet. While the view model
/// works it keeps its name and gets the plate line along its bottom edge,
/// never a spinner; busy is not disabled, it
/// ignores presses instead (PlateLineButton.ignore).
class AccountFormButton extends StatelessWidget {
  const AccountFormButton({
    required this.label,
    required this.busy,
    required this.onPressed,
    super.key,
  });

  final String label;
  final bool busy;

  /// Null turns the button off.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space12),
      child: ActionButtons.primaryButton(
        context,
        label: label,
        isLoading: busy,
        isExpanded: true,
        onPressed: onPressed,
      ),
    );
  }
}

/// After a right current password, an account with two-step verification
/// gives its code before the change goes on (BUT-916 C7). True when given.
Future<bool> confirmSecondFactor(
  BuildContext context,
  AccountSecurityViewModel viewModel,
) async {
  final challenge = viewModel.pendingSecondFactor;
  if (challenge == null) return false;
  final result = await Navigator.of(context).push<MfaChallengeResult>(
    MaterialPageRoute(
      builder: (_) =>
          MfaChallengeView(challenge: challenge, forReauthentication: true),
    ),
  );
  return result != null;
}

/// Why a change in a sheet failed, and whether Försök igen may run it again.
typedef AccountSheetFailure = ({String what, bool retry});

/// A failed change, as a line in the sheet rather than a snackbar: a modal
/// sheet covers the bottom of the page, where snackbars are drawn. A
/// failure without a known cause offers Försök igen, which runs the change
/// again with the fields as they are; a named cause or a form error offers
/// nothing (AccountSecurityViewModel.canRetry).
class AccountSheetFailureLine extends StatelessWidget {
  const AccountSheetFailureLine({
    required this.failure,
    required this.onRetry,
    super.key,
  });

  final AccountSheetFailure? failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    if (failure == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppDimensions.space12),
      child: InlineError(
        what: failure.what,
        actionLabel: failure.retry ? context.l10n.commonRetry : null,
        onAction: failure.retry ? onRetry : null,
      ),
    );
  }
}
