part of 'mfa_challenge_view.dart';

extension _MfaRecoverySupport on _MfaChallengeViewState {
  /// Where a backup code cannot be proved on this device (Apple on Android
  /// and the web, Google on the web): support helps instead (C8).
  List<Widget> _buildSupport(
    BuildContext context,
    ColorScheme cs,
    SignInProvider provider,
  ) {
    final l10n = context.l10n;
    return [
      Text(
        l10n.mfaBackupCodeHeading,
        style: AppTextStyles.headlineSmall.copyWith(color: cs.onSurface),
      ),
      const SizedBox(height: AppDimensions.space8),
      Text(
        l10n.mfaBackupCodeProviderSupport(
          AuthProviderFlows.providerName(provider),
        ),
        key: const ValueKey('mfaChallenge.support'),
        style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
      ),
      const SizedBox(height: AppDimensions.space24),
      HeroButton(
        key: const ValueKey('mfaChallenge.contactSupport'),
        label: l10n.mfaBackupCodeContactSupport,
        onPressed: () => _mailSupport(l10n.mfaBackupCodeSupportSubject),
        expand: true,
      ),
      const SizedBox(height: AppDimensions.space8),
      ButleryTextButton(
        label: l10n.mfaBackupCodeBack,
        onPressed: _backToVerification,
      ),
    ];
  }

  Future<void> _mailSupport(String subject) async {
    final fallback = context.l10n.mfaBackupCodeNoEmail(privacyMailAddress);
    final uri = Uri.parse(
      'mailto:$privacyMailAddress?subject=${Uri.encodeComponent(subject)}',
    );
    var opened = false;
    try {
      opened = await launchUrl(uri);
    } catch (e) {
      AppLogger.warning('Support mail could not open: ${e.runtimeType}');
    }
    if (!opened && mounted) SnackBarUtils.showFailure(context, what: fallback);
  }

  List<Widget> _buildSignInAgain(BuildContext context, ColorScheme cs) {
    final l10n = context.l10n;
    final provider = widget.provider;
    final name = provider == null
        ? null
        : AuthProviderFlows.providerName(provider);
    return [
      Text(
        l10n.mfaBackupCodeHeading,
        style: AppTextStyles.headlineSmall.copyWith(color: cs.onSurface),
      ),
      const SizedBox(height: AppDimensions.space8),
      Text(
        name == null
            ? l10n.mfaBackupCodeRecoveredSignInAgainPassword
            : l10n.mfaBackupCodeRecoveredSignInAgain(name),
        key: const ValueKey('mfaChallenge.signInAgainHint'),
        style: AppTextStyles.bodyMedium.copyWith(color: cs.onSurface),
      ),
      const SizedBox(height: AppDimensions.space24),
      HeroButton(
        key: const ValueKey('mfaChallenge.signInAgain'),
        label: name == null
            ? l10n.mfaBackupCodeSignInAgain
            : l10n.mfaBackupCodeSignInAgainWith(name),
        onPressed: _busy ? null : _signInAfterRecovery,
        busy: _busy,
        expand: true,
      ),
    ];
  }
}
