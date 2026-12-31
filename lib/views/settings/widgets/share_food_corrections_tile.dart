import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_status.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';

/// Settings toggle (BUT-2483): send corrections of what a food is, without
/// the account's name. Shown only while collection is enabled.
///
/// Brings its own section, so a hidden tile leaves no empty card. Hidden for a
/// guest and for a minor, since nothing is sent for them.
class ShareFoodCorrectionsTile extends StatefulWidget {
  const ShareFoodCorrectionsTile({super.key});

  @override
  State<ShareFoodCorrectionsTile> createState() =>
      _ShareFoodCorrectionsTileState();
}

class _ShareFoodCorrectionsTileState extends State<ShareFoodCorrectionsTile> {
  OwnProfileReader? _profile;
  AuthService? _authService;

  @override
  void initState() {
    super.initState();
    _profile = ServiceLocator.tryGet<OwnProfileReader>();
    _authService = ServiceLocator.tryGet<AuthService>();
    _profile?.addListener(_onExternalChange);
  }

  @override
  void dispose() {
    _profile?.removeListener(_onExternalChange);
    super.dispose();
  }

  void _onExternalChange() {
    if (mounted) setState(() {});
  }

  Future<void> _persist(bool value) async {
    try {
      await ServiceLocator.get<OwnProfileEditor>().setShareFoodCorrections(
        value,
      );
    } catch (_) {
      if (mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.settingsSaveFailed,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = _profile?.currentUserProfile;
    final auth = _authService;
    if (ServiceLocator.tryGet<FeatureFlagService>()?.isEnabled(
              FeatureFlags.enableFoodCorrections,
            ) !=
            true ||
        profile == null ||
        profile.isMinor ||
        !profile.isAccountAdult ||
        auth == null ||
        auth.isGuest) {
      return const SizedBox.shrink();
    }
    return ButleryListSection(
      rows: [
        ButleryListRow.toggle(
          label: context.l10n.shareFoodCorrectionsTitle,
          subtitle: context.l10n.shareFoodCorrectionsSubtitle,
          checked: profile.shareFoodCorrections,
          onChanged: _persist,
        ),
      ],
    );
  }
}
