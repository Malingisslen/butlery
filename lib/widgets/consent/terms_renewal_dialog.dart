import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/butlery_link.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/dialogs/butlery_dialog.dart';

/// Asks someone who accepted earlier terms about the current ones (BUT-2681).
///
/// "Senare" saves nothing, and the question comes back at the next start.
class TermsRenewalDialog extends StatefulWidget {
  const TermsRenewalDialog({required this.onAccept, super.key});

  /// Saves the acceptance. Throws when nothing was saved.
  final Future<void> Function() onAccept;

  static Future<void> show(
    BuildContext context, {
    required Future<void> Function() onAccept,
  }) => showButleryDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => TermsRenewalDialog(onAccept: onAccept),
  );

  @override
  State<TermsRenewalDialog> createState() => _TermsRenewalDialogState();
}

class _TermsRenewalDialogState extends State<TermsRenewalDialog> {
  bool _saving = false;
  bool _failed = false;

  Future<void> _accept() async {
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await widget.onAccept();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      AppLogger.warning('Terms acceptance not saved: $e');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final link = context.modeColors.textLink;
    return PopScope(
      canPop: !_saving,
      child: ButleryDialog(
        title: l10n.consentRenewalTitle,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.termsRenewalBody, style: AppTextStyles.bodyMedium),
            ButleryLink(
              key: const ValueKey('termsRenewal.read'),
              onTap: () {
                // A page opened during the save would be closed in place of
                // this dialog when the save is done.
                if (_saving) return;
                Navigator.pushNamed(context, Routes.termsOfService);
              },
              child: Text(
                l10n.termsRenewalRead,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: link,
                  decoration: TextDecoration.underline,
                  decorationColor: link,
                ),
              ),
            ),
            if (_failed) ...[
              const SizedBox(height: AppDimensions.space8),
              Text(
                l10n.termsRenewalSaveFailed,
                style: AppTextStyles.bodySmall.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        actions: [
          ButleryTextButton(
            key: const ValueKey('termsRenewal.later'),
            label: l10n.consentRenewalLater,
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
          KeyedSubtree(
            key: const ValueKey('termsRenewal.accept'),
            child: ButleryDialogPrimary(
              label: l10n.consentRenewalAccept,
              busy: _saving,
              onPressed: _accept,
            ),
          ),
        ],
      ),
    );
  }
}
