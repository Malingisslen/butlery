// lib/widgets/common/profile/handlers/gdpr_consent_handler.dart

import 'package:flutter/material.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:provider/provider.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/account/data_export_service.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/viewmodels/account/data_export_viewmodel.dart';
import 'package:butlery/viewmodels/account/consent_viewmodel.dart';
import 'package:butlery/views/account/data_export_view.dart';
import 'package:butlery/views/account/consent_management_view.dart';
import 'package:butlery/core/constants/routes.dart';

/// Handler for GDPR-related actions.
/// Provides navigation to privacy policy, consent management, and data export.
/// Inställningar passes `closeModal: false`: closing would pop the page itself.
class GdprConsentHandler {
  /// Handle privacy policy view - GDPR Article 13/14.
  static Future<void> handlePrivacyPolicy(
    BuildContext context, {
    bool closeModal = true,
  }) async {
    try {
      if (closeModal) Navigator.pop(context);

      // Navigate to privacy policy view
      await Navigator.pushNamed(context, Routes.privacyPolicy);
    } catch (e) {
      AppLogger.error('Failed to open privacy policy', e);
      if (context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.profilePrivacyPolicyOpenFailed,
        );
      }
    }
  }

  /// Handle consent management - GDPR Article 7.
  ///
  /// [startWithTermsOpen] opens the page with the terms that cannot be
  /// switched off already unfolded; the consent renewal dialog asks for it.
  static Future<void> handleManageConsent(
    BuildContext context, {
    bool closeModal = true,
    String? backTo,
    bool startWithTermsOpen = false,
  }) async {
    try {
      if (closeModal) Navigator.pop(context);

      // Get consent service
      final consentService = ServiceLocator.get<ConsentService>();

      // Create view model with the service
      final viewModel = ConsentViewModel(consentService: consentService);

      // Navigate to consent management view
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChangeNotifierProvider.value(
            value: viewModel,
            child: ConsentManagementView(
              backTo: backTo,
              startWithTermsOpen: startWithTermsOpen,
            ),
          ),
        ),
      );
    } catch (e) {
      AppLogger.error('Failed to open consent management', e);
      if (context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.profileConsentManagementOpenFailed,
        );
      }
    }
  }

  /// Handle data export - GDPR Article 20.
  static Future<void> handleExportData(
    BuildContext context, {
    bool closeModal = true,
  }) async {
    try {
      if (closeModal) Navigator.pop(context);

      // Get data export service
      final exportService = ServiceLocator.get<DataExportService>();

      // Create view model with the service
      final viewModel = DataExportViewModel(exportService: exportService);

      // Navigate to data export view
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChangeNotifierProvider.value(
            value: viewModel,
            child: const DataExportView(),
          ),
        ),
      );
    } catch (e) {
      AppLogger.error('Failed to open data export', e);
      if (context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.profileDataExportOpenFailed,
        );
      }
    }
  }
}
