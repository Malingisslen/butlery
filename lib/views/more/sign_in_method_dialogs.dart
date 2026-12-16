// lib/views/more/sign_in_method_dialogs.dart
//
// What Inloggningssätt asks with: a new password, in a sheet because it is a
// form, and the question before a sign-in method goes (BUT-916 slice B).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/validators/password_rule.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/more/account_form_parts.dart';
import 'package:butlery/widgets/common/dialogs/confirmation_dialogs.dart';
import 'package:butlery/widgets/common/input/butlery_password_field.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

/// Asks for the new password twice. Null when the sheet is closed.
Future<String?> showSetPasswordSheet(
  BuildContext context, {
  required String email,
}) => showButlerySheet<String>(
  context: context,
  builder: (_) => SetPasswordSheet(email: email),
);

class SetPasswordSheet extends StatefulWidget {
  const SetPasswordSheet({required this.email, super.key});

  final String email;

  @override
  State<SetPasswordSheet> createState() => _SetPasswordSheetState();
}

class _SetPasswordSheetState extends State<SetPasswordSheet> {
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  String? _problem;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _submit() {
    final l10n = context.l10n;
    final password = _password.text;
    if (!PasswordRule.accepts(password)) {
      setState(() => _problem = l10n.validationPasswordRule);
    } else if (password != _repeat.text) {
      setState(() => _problem = l10n.accountSecurityPasswordMismatch);
    } else {
      Navigator.pop(context, password);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButlerySheetFrame(
      title: l10n.signInMethodsSetPassword,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.signInMethodsSetPasswordBody(widget.email)),
          const SizedBox(height: AppDimensions.space16),
          ButleryPasswordField(
            key: const ValueKey('signInMethods.newPassword'),
            label: l10n.accountSecurityNewPassword,
            controller: _password,
            autofillHints: const [AutofillHints.newPassword],
          ),
          const SizedBox(height: AppDimensions.space16),
          ButleryPasswordField(
            key: const ValueKey('signInMethods.repeatPassword'),
            label: l10n.accountSecurityConfirmPassword,
            controller: _repeat,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          if (_problem != null) ...[
            const SizedBox(height: AppDimensions.space8),
            Text(
              _problem!,
              style: AppTextStyles.bodyMedium.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          AccountFormButton(
            label: l10n.signInMethodsSetPassword,
            busy: false,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}

/// The shared destructive confirmation (BUT-2366) for taking a method away.
Future<bool> confirmUnlink(
  BuildContext context, {
  required String title,
  required String message,
}) => ConfirmationDialogs.showDestructiveConfirmationDialog(
  context,
  title: title,
  message: message,
  confirmText: context.l10n.signInMethodsUnlink,
);
