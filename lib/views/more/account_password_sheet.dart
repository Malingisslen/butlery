// lib/views/more/account_password_sheet.dart
//
// Lösenord under Konto & säkerhet: change the password with the current one,
// in a sheet over the account page.
library;

import 'package:flutter/material.dart';

import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/auth/password_rule_tick.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/core/utils/unsaved_changes_guard.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/viewmodels/account_security_viewmodel.dart';
import 'package:butlery/views/more/account_form_parts.dart';
import 'package:butlery/widgets/common/input/butlery_password_field.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

/// Opens the form; once the password is changed the sheet closes and the
/// page says so.
Future<void> showAccountPasswordSheet(BuildContext context) async {
  final changed = await showButlerySheet<bool>(
    context: context,
    // A drag down closes a sheet without asking, which would throw a typed
    // password away; Back goes through UnsavedChangesGuard.
    enableDrag: false,
    builder: (_) => const AccountPasswordSheet(),
  );
  if (changed == true && context.mounted) {
    SnackBarUtils.showSuccess(
      context,
      context.l10n.accountSecurityPasswordChanged,
    );
  }
}

class AccountPasswordSheet extends StatefulWidget {
  const AccountPasswordSheet({super.key});

  @override
  State<AccountPasswordSheet> createState() => _AccountPasswordSheetState();
}

class _AccountPasswordSheetState extends State<AccountPasswordSheet> {
  final _viewModel = AccountSecurityViewModel();

  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();

  final _newFocus = FocusNode();
  final _confirmFocus = FocusNode();

  AccountSheetFailure? _failure;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    _newFocus.dispose();
    _confirmFocus.dispose();
    _viewModel.dispose();
    super.dispose();
  }

  Future<void> _change({bool reauthenticated = false}) async {
    if (_viewModel.isLoading) return;
    final success = await _viewModel.changePassword(
      currentPassword: _currentController.text,
      newPassword: _newController.text,
      confirmPassword: _confirmController.text,
      reauthenticated: reauthenticated,
    );

    if (!mounted) return;
    if (!success && _viewModel.pendingSecondFactor != null) {
      if (await confirmSecondFactor(context, _viewModel) && mounted) {
        await _change(reauthenticated: true);
      }
      return;
    }
    // The new outcome replaces an earlier failure.
    setState(() => _failure = null);

    if (success) {
      _currentController.clear();
      _newController.clear();
      _confirmController.clear();
      Navigator.of(context).pop(true);
    } else if (_viewModel.error != null) {
      setState(
        () => _failure = (
          what: _viewModel.error!,
          retry: _viewModel.canRetry,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge([
        _currentController,
        _newController,
        _confirmController,
      ]),
      builder: (context, child) => UnsavedChangesGuard(
        isDirty:
            _newController.text.isNotEmpty ||
            _confirmController.text.isNotEmpty,
        child: child!,
      ),
      child: ButlerySheetFrame(
        title: l10n.settingsAccountPassword,
        child: ListenableBuilder(
          listenable: _viewModel,
          builder: (context, _) => FocusTraversalGroup(
            child: AutofillGroup(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ButleryPasswordField(
                    key: const ValueKey('accountPassword.current'),
                    label: l10n.accountSecurityCurrentPassword,
                    controller: _currentController,
                    onSubmitted: (_) => _newFocus.requestFocus(),
                  ),
                  const SizedBox(height: AppDimensions.space16),
                  ButleryPasswordField(
                    key: const ValueKey('accountPassword.new'),
                    label: l10n.accountSecurityNewPassword,
                    controller: _newController,
                    focusNode: _newFocus,
                    autofillHints: const [AutofillHints.newPassword],
                    onSubmitted: (_) => _confirmFocus.requestFocus(),
                  ),
                  const SizedBox(height: AppDimensions.space16),
                  ListenableBuilder(
                    listenable: Listenable.merge([
                      _newController,
                      _confirmController,
                    ]),
                    builder: (context, _) => ButleryPasswordField(
                      key: const ValueKey('accountPassword.confirm'),
                      label: l10n.accountSecurityRepeatNewPassword,
                      controller: _confirmController,
                      focusNode: _confirmFocus,
                      autofillHints: const [AutofillHints.newPassword],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _change(),
                      validText:
                          ButleryPasswordField.matches(
                            _newController.text,
                            _confirmController.text,
                          )
                          ? l10n.passwordsMatch
                          : null,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space8),
                  PasswordRuleTick(
                    key: const ValueKey('accountPassword.rule'),
                    controller: _newController,
                  ),
                  AccountSheetFailureLine(failure: _failure, onRetry: _change),
                  AccountFormButton(
                    label: l10n.accountSecurityChangePassword,
                    busy: _viewModel.isLoading,
                    onPressed: _change,
                  ),
                  // The sheet cannot be dragged away and draws no × (U-13), so this is
                  // its way out.
                  ButleryTextButton(
                    key: const ValueKey('accountSheet.cancel'),
                    label: l10n.commonCancel,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
