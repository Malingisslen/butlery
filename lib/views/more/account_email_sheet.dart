// lib/views/more/account_email_sheet.dart
//
// E-postadress under Konto & säkerhet: the address the account signs in
// with, and the form that changes it, in a sheet over the account page.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/unsaved_changes_guard.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/account_security_viewmodel.dart';
import 'package:butlery/views/more/account_form_parts.dart';
import 'package:butlery/widgets/common/layout/tinted_note.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';
import 'package:butlery/widgets/common/input/butlery_password_field.dart';
import 'package:butlery/widgets/common/input/styled_input.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

/// Opens the form; once the link is sent the sheet closes and the page says
/// so.
Future<void> showAccountEmailSheet(BuildContext context) async {
  final sent = await showButlerySheet<bool>(
    context: context,
    // A drag down closes a sheet without asking, which would throw a typed
    // address away; Back goes through UnsavedChangesGuard.
    enableDrag: false,
    builder: (_) => const AccountEmailSheet(),
  );
  if (sent == true && context.mounted) {
    SnackBarUtils.showSuccess(
      context,
      context.l10n.accountSecurityEmailVerificationSent,
    );
  }
}

class AccountEmailSheet extends StatefulWidget {
  const AccountEmailSheet({super.key});

  @override
  State<AccountEmailSheet> createState() => _AccountEmailSheetState();
}

class _AccountEmailSheetState extends State<AccountEmailSheet> {
  final _viewModel = AccountSecurityViewModel();

  final _passwordController = TextEditingController();
  final _newEmailController = TextEditingController();

  final _newEmailFocus = FocusNode();

  /// Set from the first tap until the change has ended, so a second tap
  /// while a sign-in sheet or the second factor is open starts nothing.
  bool _working = false;

  AccountSheetFailure? _failure;

  @override
  void dispose() {
    _passwordController.dispose();
    _newEmailController.dispose();
    _newEmailFocus.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  void _fail(String what, {bool retry = false}) =>
      setState(() => _failure = (what: what, retry: retry));

  Future<void> _submit() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await _change();
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _change({bool reauthenticated = false}) async {
    final vm = _viewModel;
    final confirmation = vm.emailChangeConfirmation;
    if (confirmation == EmailChangeConfirmation.unavailable) return;
    var confirmed = reauthenticated;
    // Without a password the change is confirmed through Google or Apple,
    // after the address itself has passed the form's check (C7).
    if (confirmation == EmailChangeConfirmation.provider && !confirmed) {
      final problem = vm.newEmailProblem(_newEmailController.text);
      if (problem != null) {
        _fail(problem);
        return;
      }
      String? reauthError;
      confirmed = await AuthActionHandler.reauthenticate(
        context,
        onError: (message) => reauthError = message,
      );
      if (!mounted) return;
      if (!confirmed) {
        if (reauthError != null) _fail(reauthError!);
        return;
      }
    }
    final success = await vm.changeEmail(
      currentPassword: confirmation == EmailChangeConfirmation.password
          ? _passwordController.text
          : null,
      newEmail: _newEmailController.text,
      reauthenticated: confirmed,
    );

    if (!mounted) return;
    if (!success && vm.pendingSecondFactor != null) {
      if (await confirmSecondFactor(context, vm) && mounted) {
        await _change(reauthenticated: true);
      }
      return;
    }
    // The new outcome replaces an earlier failure.
    setState(() => _failure = null);

    if (success) {
      _passwordController.clear();
      _newEmailController.clear();
      Navigator.of(context).pop(true);
    } else if (_viewModel.error != null) {
      _fail(_viewModel.error!, retry: _viewModel.canRetry);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = AppTextStyles.bodyMedium.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final currentEmail = _viewModel.currentEmail;
    final confirmation = _viewModel.emailChangeConfirmation;
    return ListenableBuilder(
      listenable: _newEmailController,
      builder: (context, child) => UnsavedChangesGuard(
        isDirty: !_working && _newEmailController.text.trim().isNotEmpty,
        child: child!,
      ),
      child: ButlerySheetFrame(
        title: l10n.settingsAccountEmail,
        child: ListenableBuilder(
          listenable: _viewModel,
          builder: (context, _) => FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (currentEmail != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: l10n.accountSecurityEmailNow),
                        TextSpan(
                          text: currentEmail,
                          style: AppTextStyles.bodyLargeBold,
                        ),
                      ],
                    ),
                    key: const ValueKey('accountEmail.current'),
                    style: AppTextStyles.bodyLarge,
                  ),
                const SizedBox(height: AppDimensions.space12),
                switch (confirmation) {
                  EmailChangeConfirmation.password => ButleryPasswordField(
                    key: const ValueKey('accountEmail.password'),
                    label: l10n.accountSecurityCurrentPassword,
                    controller: _passwordController,
                    onSubmitted: (_) => _newEmailFocus.requestFocus(),
                  ),
                  EmailChangeConfirmation.provider => Text(
                    l10n.accountSecurityEmailProviderReauth(
                      _viewModel.reauthProviderName.orEmpty(),
                    ),
                    key: const ValueKey('accountEmail.providerReauth'),
                    style: muted,
                  ),
                  EmailChangeConfirmation.unavailable => Text(
                    l10n.accountSecurityEmailCannotConfirmHere,
                    key: const ValueKey('accountEmail.cannotConfirmHere'),
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                },
                const SizedBox(height: AppDimensions.space16),
                StyledInput(
                  key: const ValueKey('accountEmail.newEmail'),
                  label: l10n.accountSecurityNewEmail,
                  controller: _newEmailController,
                  focusNode: _newEmailFocus,
                  baseTextStyle: AppTextStyles.bodyLarge,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
                AccountSheetFailureLine(failure: _failure, onRetry: _submit),
                AccountFormButton(
                  label: l10n.accountSecurityChangeEmail,
                  busy: _viewModel.isLoading || _working,
                  onPressed: confirmation == EmailChangeConfirmation.unavailable
                      ? null
                      : _submit,
                ),
                // The sheet cannot be dragged away and draws no × (U-13), so this is
                // its way out.
                ButleryTextButton(
                  key: const ValueKey('accountSheet.cancel'),
                  label: l10n.commonCancel,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(height: AppDimensions.space16),
                // BUT-2171 = A: Firebase's verifyBeforeUpdateEmail confirms
                // only the new address; the old one is told afterwards and
                // can undo.
                TintedNote(
                  child: Text(
                    l10n.accountSecurityEmailChangeHow,
                    key: const ValueKey('accountEmail.changeHow'),
                    style: TintedNote.textStyle(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
