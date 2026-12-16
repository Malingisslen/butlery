// lib/views/more/account_sign_in_methods_sheet.dart
//
// Inloggningssätt under Konto & säkerhet: what the account signs in with,
// and adding or taking away Google, Apple and a password (BUT-916 slice B,
// mockup screens 5 and 6), in a sheet over the account page.
library;

import 'package:flutter/material.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth/auth_provider_flows.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/viewmodels/account_sign_in_methods_viewmodel.dart';
import 'package:butlery/views/more/sign_in_method_dialogs.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/widgets/common/list/butlery_list.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_frame.dart';

/// Opens the list; after a change the sheet closes and the page says what
/// changed.
Future<void> showAccountSignInMethodsSheet(BuildContext context) async {
  final done = await showButlerySheet<String>(
    context: context,
    builder: (_) => const AccountSignInMethodsSheet(),
  );
  if (done != null && context.mounted) {
    SnackBarUtils.showSuccess(context, done);
  }
}

class AccountSignInMethodsSheet extends StatefulWidget {
  const AccountSignInMethodsSheet({super.key});

  @override
  State<AccountSignInMethodsSheet> createState() =>
      _AccountSignInMethodsSheetState();
}

class _AccountSignInMethodsSheetState extends State<AccountSignInMethodsSheet> {
  final _viewModel = AccountSignInMethodsViewModel();

  /// Shown in the sheet rather than as a snackbar: a modal sheet covers the
  /// bottom of the page, where snackbars are drawn.
  String? _problem;

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _showProblem(String what) {
    if (!mounted) return;
    setState(() => _problem = what);
  }

  void _failed() {
    final reason = _viewModel.error;
    if (reason == null || !mounted) return;
    _showProblem(reason);
  }

  void _done(String message) {
    if (!mounted) return;
    Navigator.of(context).pop(message);
  }

  /// A new attempt starts without the last one's failure.
  void _clearProblem() {
    if (_problem != null) setState(() => _problem = null);
  }

  Future<void> _link(SignInProvider provider) async {
    _clearProblem();
    final l10n = context.l10n;
    final name = AuthProviderFlows.providerName(provider);
    if (!await _confirmItIsYou()) return;
    if (!await _viewModel.link(provider)) return _failed();
    _done(l10n.signInMethodsLinked(name));
  }

  Future<void> _unlink(SignInProvider provider) async {
    _clearProblem();
    final l10n = context.l10n;
    final name = AuthProviderFlows.providerName(provider);
    final others = [
      for (final other in SignInProvider.values)
        if (other != provider && _viewModel.isLinked(other))
          AuthProviderFlows.providerName(other),
    ];
    final instead = _viewModel.hasPassword
        ? l10n.signInMethodsInsteadPassword
        : others.isEmpty
        ? ''
        : l10n.signInMethodsInsteadProvider(others.first);
    final apple = provider == SignInProvider.apple;
    final tail = !apple
        ? ''
        : _viewModel.appleRevokesHere
        ? l10n.signInMethodsUnlinkAppleAsks
        : l10n.signInMethodsUnlinkAppleYourself;
    final sure = await confirmUnlink(
      context,
      title: l10n.signInMethodsUnlinkTitle(name),
      message: [
        l10n.signInMethodsUnlinkBody(name),
        instead,
        tail,
      ].where((part) => part.isNotEmpty).join(' '),
    );
    if (!sure || !mounted) return;
    // Apple's own sheet gives the code that lets the app ask Apple to drop
    // the link; closing it leaves everything as it was.
    if (!await _confirmItIsYou(
      through: apple && _viewModel.appleRevokesHere
          ? SignInProvider.apple
          : null,
    )) {
      return;
    }
    if (!await _viewModel.unlink(provider)) return _failed();
    _done(l10n.signInMethodsUnlinked(name));
  }

  /// Changing how the account signs in needs a fresh sign-in, so a borrowed
  /// unlocked phone cannot link its own Google account and lock the owner out.
  Future<bool> _confirmItIsYou({SignInProvider? through}) async {
    final confirmed = await AuthActionHandler.reauthenticate(
      context,
      through: through,
      onError: _showProblem,
    );
    return confirmed && mounted;
  }

  Future<void> _setPassword() async {
    _clearProblem();
    final l10n = context.l10n;
    final password = await showSetPasswordSheet(
      context,
      email: _viewModel.passwordEmail.orEmpty(),
    );
    if (password == null || !mounted) return;
    if (!await _confirmItIsYou()) return;
    if (!await _viewModel.addPassword(password)) return _failed();
    _done(l10n.signInMethodsPasswordSet);
  }

  Widget _providerRow(SignInProvider provider) {
    final l10n = context.l10n;
    final name = AuthProviderFlows.providerName(provider);
    if (!_viewModel.isLinked(provider)) {
      return ButleryListRow(
        label: name,
        subtitle: l10n.signInMethodsNotLinked,
        value: l10n.signInMethodsLink,
        onTap: () => _link(provider),
      );
    }
    final email = _viewModel.emailOf(provider);
    if (!_viewModel.canUnlink) {
      return ButleryListRow.info(
        label: name,
        value: email ?? l10n.signInMethodsOn,
      );
    }
    return ButleryListRow(
      label: name,
      subtitle: email,
      value: l10n.signInMethodsUnlink,
      onTap: () => _unlink(provider),
    );
  }

  Widget _note(String text) => Padding(
    padding: const EdgeInsets.only(top: AppDimensions.space12),
    child: Text(
      text,
      style: AppTextStyles.captionBase.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ButlerySheetFrame(
      title: l10n.settingsSignInMethodsTitle,
      child: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          final only = _viewModel.onlyProvider;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ButleryListSection(
                rows: [
                  if (_viewModel.hasPassword)
                    ButleryListRow.info(
                      label: l10n.signInMethodsPassword,
                      value: l10n.signInMethodsOn,
                    )
                  else
                    ButleryListRow(
                      label: l10n.signInMethodsPassword,
                      value: l10n.signInMethodsSetPassword,
                      onTap: _viewModel.canAddPassword
                          ? _setPassword
                          : () => _showProblem(l10n.signInMethodsNoAddress),
                    ),
                  for (final provider in SignInProvider.values)
                    if (_viewModel.isLinked(provider) ||
                        _viewModel.isOffered(provider))
                      _providerRow(provider),
                ],
              ),
              _note(
                only == null
                    ? l10n.signInMethodsLastOne
                    : l10n.signInMethodsOnlyProvider(
                        AuthProviderFlows.providerName(only),
                      ),
              ),
              if (_problem != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppDimensions.space12),
                  child: InlineError(what: _problem!),
                ),
            ],
          );
        },
      ),
    );
  }
}
