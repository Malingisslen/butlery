import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/auth/auth_surface.dart';
import 'package:butlery/widgets/common/butlery_link.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/buttons/hero_button.dart';
import 'package:butlery/widgets/common/input/field_error_line.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';

/// Asks someone who accepted earlier terms about the current ones (BUT-2681).
/// The app is closed until they accept; whoever does not want to can sign out
/// or delete the account.
class TermsRenewalPage extends StatefulWidget {
  const TermsRenewalPage({required this.onAccept, super.key});

  /// Saves the acceptance. Throws when nothing was saved.
  final Future<void> Function() onAccept;

  @override
  State<TermsRenewalPage> createState() => _TermsRenewalPageState();
}

class _TermsRenewalPageState extends State<TermsRenewalPage> {
  bool _saving = false;
  bool _failed = false;

  Future<void> _accept() async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.onAccept();
    } catch (e) {
      AppLogger.warning('Terms acceptance not saved: $e');
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final link = context.modeColors.textLink;
    return AuthSurface(
      subtitle: l10n.consentRenewalTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.termsRenewalBody, style: AppTextStyles.bodyLarge),
          const SizedBox(height: AppDimensions.space8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ButleryLink(
              key: const ValueKey('termsRenewal.read'),
              onTap: () => Navigator.pushNamed(context, Routes.termsOfService),
              child: Text(
                l10n.termsRenewalRead,
                style: AppTextStyles.bodyLarge.copyWith(
                  color: link,
                  decoration: TextDecoration.underline,
                  decorationColor: link,
                ),
              ),
            ),
          ),
          if (_failed) ...[
            const SizedBox(height: AppDimensions.space8),
            FieldErrorLine(l10n.termsRenewalSaveFailed),
          ],
          const SizedBox(height: AppDimensions.space24),
          FormButton(
            key: const ValueKey('termsRenewal.accept'),
            label: l10n.consentRenewalAccept,
            busy: _saving,
            onPressed: _accept,
            expand: true,
          ),
          const SizedBox(height: AppDimensions.space8),
          ButleryTextButton(
            key: const ValueKey('termsRenewal.signOut'),
            label: l10n.profileLogout,
            onPressed: _saving
                ? null
                : () => AuthActionHandler.handleLogout(context),
          ),
          ButleryTextButton(
            key: const ValueKey('termsRenewal.delete'),
            label: l10n.profileDeleteAccount,
            onPressed: _saving
                ? null
                : () => AuthActionHandler.handleDeleteAccount(context),
          ),
        ],
      ),
    );
  }
}
