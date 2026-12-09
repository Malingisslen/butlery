// lib/views/more/account_area_view.dart
//
// Konto & säkerhet under Mer: signing in, and what ends a session (Mer,
// omtänkt, 2026-10-10). Each sign-in row opens its own page. Deleting the
// account lives under Integritet och data (Mer del 1).
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth/auth_mfa_service.dart';
import 'package:butlery/services/auth/auth_provider_flows.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/views/more/more_area_scaffold.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';
import 'package:butlery/widgets/common/profile/handlers/session_revocation_handler.dart';

class AccountAreaView extends StatefulWidget {
  const AccountAreaView({super.key});

  @override
  State<AccountAreaView> createState() => _AccountAreaViewState();
}

class _AccountAreaViewState extends State<AccountAreaView> {
  static final _unchanging = ValueNotifier<void>(null);

  OwnProfileReader? _userService;
  AuthService? _authService;
  AuthMfaService? _mfaService;

  /// Null until read, and without the MFA service, so the row shows no value.
  bool? _twoStepOn;

  @override
  void initState() {
    super.initState();
    _userService = ServiceLocator.tryGet<OwnProfileReader>();
    _authService = ServiceLocator.tryGet<AuthService>();
    _mfaService = ServiceLocator.tryGet<AuthMfaService>();
    _readTwoStep();
  }

  /// The enrolled factors are read off the signed-in user the SDK already
  /// holds on the device: no network and no Firestore read.
  Future<void> _readTwoStep() async {
    final mfa = _mfaService;
    if (mfa == null) return;
    final on = await mfa.hasMfaEnabled();
    if (mounted) setState(() => _twoStepOn = on);
  }

  /// The page under the row turns two-step verification on and off.
  Future<void> _openTwoStep() async {
    await Navigator.pushNamed(context, Routes.settingsAccountTwoStep);
    await _readTwoStep();
  }

  /// "E-post, Google, Apple": the ways the account signs in with.
  String _signInMethodsSummary(AppLocalizations l10n) {
    final auth = _authService;
    return [
      if (auth?.hasPasswordSignIn ?? true) l10n.signInMethodsEmailName,
      for (final provider in SignInProvider.values)
        if (auth?.isProviderLinked(provider) ?? false)
          AuthProviderFlows.providerName(provider),
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    void open(String route) => Navigator.pushNamed(context, route);
    // The page under this one links and unlinks sign-in methods, which
    // changes the summary and whether the password row is shown.
    return ListenableBuilder(
      listenable: _authService ?? _unchanging,
      builder: (context, _) => _page(context, l10n, open),
    );
  }

  Widget _page(
    BuildContext context,
    AppLocalizations l10n,
    void Function(String route) open,
  ) {
    return MoreAreaScaffold(
      title: l10n.settingsAccountAreaTitle,
      sections: [
        ButleryListSection(
          title: l10n.settingsSignInSection,
          rows: [
            ButleryListRow(
              label: l10n.settingsSignInMethodsTitle,
              value: _signInMethodsSummary(l10n),
              onTap: () => open(Routes.settingsAccountSignInMethods),
            ),
            ButleryListRow(
              label: l10n.settingsAccountEmail,
              value: _userService?.currentUserProfile?.email,
              onTap: () => open(Routes.settingsAccountEmail),
            ),
            // An account made with Google or Apple has no password to
            // change (BUT-916 C7).
            if (_authService?.hasPasswordSignIn ?? true)
              ButleryListRow(
                label: l10n.settingsAccountPassword,
                onTap: () => open(Routes.settingsAccountPassword),
              ),
            ButleryListRow(
              label: l10n.settingsAccountTwoStep,
              value: switch (_twoStepOn) {
                true => l10n.settingsAccountTwoStepOn,
                false => l10n.settingsAccountTwoStepOff,
                null => null,
              },
              onTap: _openTwoStep,
            ),
          ],
        ),
        // BUT-2481: only for accounts that sign in with Google or Apple.
        if (SessionRevocationHandler.providerFor(_authService) != null)
          ButleryListSection(
            title: l10n.settingsSessionsSection,
            rows: [
              ButleryListRow(
                label: l10n.settingsSignOutEverywhereTitle,
                value: l10n.settingsSignOutEverywhereHint,
                onTap: () => SessionRevocationHandler.handle(context),
              ),
            ],
          ),
        // Last on the page, in the page rather than fixed over the tab bar,
        // which every page under a tab keeps (B-54).
        Padding(
          padding: const EdgeInsets.only(top: AppDimensions.space24),
          child: ActionButtons.outlinedButton(
            context,
            label: l10n.profileLogout,
            icon: ButleryIcons.logOut,
            isExpanded: true,
            onPressed: () => AuthActionHandler.handleLogout(context),
          ),
        ),
      ],
    );
  }
}
