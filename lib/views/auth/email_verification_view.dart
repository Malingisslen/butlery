import 'package:clock/clock.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/widgets/common/layout/butlery_page_body.dart';
import 'package:butlery/widgets/common/layout/status_indicators.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/feedback/inline_error.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/widgets/common/icons/butlery_glyph.dart';
import 'package:butlery/widgets/common/icons/butlery_icons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/views/more/account_email_sheet.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';

/// Soft-gate verification screen shown to new users after registration.
/// Polls for email verification status and auto-navigates when verified.
class EmailVerificationView extends StatefulWidget {
  final String email;
  final VoidCallback? onDismiss;

  const EmailVerificationView({
    super.key,
    required this.email,
    this.onDismiss,
  });

  @override
  State<EmailVerificationView> createState() => _EmailVerificationViewState();
}

class _EmailVerificationViewState extends State<EmailVerificationView>
    with WidgetsBindingObserver {
  static const _pollInterval = Duration(seconds: 5);
  static const _resendCooldown = Duration(seconds: 60);

  late final AuthService _authService;
  Timer? _pollTimer;
  // Redraws once a second through the resend wait, so the countdown moves
  // and the button comes back when the wait is over.
  Timer? _cooldownTicker;
  bool _isSending = false;
  bool _verified = false;
  String? _errorMessage;
  DateTime? _lastResendTime;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authService = ServiceLocator.get<AuthService>();
    _scheduleNextPoll();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Restart polling when app returns to foreground
      if (_pollTimer == null || !_pollTimer!.isActive) {
        _scheduleNextPoll();
      }
    } else if (state == AppLifecycleState.paused) {
      _pollTimer?.cancel();
    }
  }

  /// Sequential timer — schedules next poll only after current one completes.
  void _scheduleNextPoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer(_pollInterval, () async {
      if (_verified) return;

      // Check cached state first to avoid unnecessary network call
      if (_authService.isEmailVerified) {
        if (mounted) setState(() => _verified = true);
        return;
      }

      await _authService.reloadUser();
      if (_authService.isEmailVerified && mounted) {
        setState(() => _verified = true);
        return;
      }

      if (mounted) _scheduleNextPoll();
    });
  }

  bool get _canResend {
    if (_lastResendTime == null) return true;
    return clock.now().difference(_lastResendTime!) >= _resendCooldown;
  }

  int get _resendCooldownRemaining {
    if (_lastResendTime == null) return 0;
    final elapsed = clock.now().difference(_lastResendTime!);
    final remaining = _resendCooldown - elapsed;
    return remaining.inSeconds.clamp(0, _resendCooldown.inSeconds);
  }

  Future<void> _resendVerification() async {
    if (!_canResend) return;

    setState(() {
      _isSending = true;
      _errorMessage = null;
    });

    try {
      await _authService.sendEmailVerification();
      _lastResendTime = clock.now();
      _startCooldownTicker();
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = _resendFailure(AppLocalizations.of(context), e),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
    }
  }

  /// Part one of the error (content-style-guide.md:90): what happened, with
  /// the cause when it is one the user can act on. The cause is read from
  /// the Firebase code the service rethrows, never from its text: only no
  /// network and too many attempts count, in the view's own language.
  String _resendFailure(AppLocalizations l, Object error) {
    final cause = switch (error) {
      FirebaseAuthException(code: 'network-request-failed') => l.errorNetwork,
      FirebaseAuthException(code: 'too-many-requests') =>
        l.errorTooManyAttempts,
      _ => null,
    };
    return cause == null
        ? l.emailVerificationResendFailed
        : l.emailVerificationResendFailedBecause(cause);
  }

  void _startCooldownTicker() {
    _cooldownTicker?.cancel();
    _cooldownTicker = Timer.periodic(const Duration(seconds: 1), (ticker) {
      if (!mounted) {
        ticker.cancel();
        return;
      }
      setState(() {});
      if (_canResend) ticker.cancel();
    });
  }

  @override
  void dispose() {
    _cooldownTicker?.cancel();
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    if (_verified) {
      return Scaffold(
        backgroundColor: cs.surface,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ButleryIcon(
                ButleryIcons.circleCheck,
                size: AppDimensions.iconSizeXXXl,
                color: cs.onSurface,
              ),
              const SizedBox(height: AppDimensions.space8),
              Text(l.emailVerificationSuccess, style: tt.titleLarge),
            ],
          ),
        ),
      );
    }

    final resendDisabled = _isSending || !_canResend;

    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        child: Column(
          children: [
            // BUT-2182: a status, not a control (Malin, 2026-10-03).
            StatusIndicators.offlineIndicator(),
            Expanded(
              child: ButleryPageBody(
                width: PageWidth.compact,
                // Scrolls when the screen is too short for the whole form (a
                // phone on its side, large text).
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppDimensions.layoutMargin),
                    // BUT-701: scope keyboard tab-order to this screen's controls
                    // (resend + continue) so Tab walks them in visual order. No
                    // visual change.
                    child: FocusTraversalGroup(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          ButleryIcon(
                            ButleryIcons.mail,
                            size: AppDimensions.iconSizeHero,
                            color: cs.onSurface,
                          ),
                          const SizedBox(height: AppDimensions.space32),
                          Text(
                            l.emailVerificationTitle,
                            style: tt.headlineSmall,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: AppDimensions.space8),
                          _VerificationMessage(
                            text: l.emailVerificationMessage(widget.email),
                            email: widget.email,
                          ),
                          // P5-U02: the three-part error (content-style-guide.md:
                          // 87-97) as an alert live region. Part three is the
                          // "Skicka igen" button right under it, so the box carries
                          // no second button of its own (interpretation).
                          if (_errorMessage != null) ...[
                            const SizedBox(height: AppDimensions.space8),
                            InlineError(
                              what: _errorMessage!,
                              preserved: l.emailVerificationAddressUnchanged,
                            ),
                          ],
                          const SizedBox(height: AppDimensions.spacingXxl),
                          // The seconds are drawn in the button, but the name a
                          // screen reader gets stays the same (a name that changes
                          // every second is never read out, BUT-2146).
                          Semantics(
                            button: true,
                            enabled: !resendDisabled,
                            label: l.emailVerificationResend,
                            excludeSemantics: true,
                            onTap: resendDisabled ? null : _resendVerification,
                            child: ActionButtons.outlinedButton(
                              context,
                              isExpanded: true,
                              label: _canResend
                                  ? l.emailVerificationResend
                                  : l.emailVerificationResendCountdown(
                                      _resendCooldownRemaining,
                                    ),
                              onPressed: resendDisabled
                                  ? null
                                  : _resendVerification,
                              isLoading: _isSending,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space8),
                          ButleryTextButton(
                            label: l.emailVerificationContinue,
                            onPressed: () {
                              _pollTimer?.cancel();
                              widget.onDismiss?.call();
                            },
                          ),
                          ButleryTextButton(
                            key: const ValueKey(
                              'emailVerification.changeEmail',
                            ),
                            label: l.accountSecurityChangeEmail,
                            onPressed: () => showAccountEmailSheet(context),
                          ),
                          ButleryTextButton(
                            key: const ValueKey('emailVerification.signOut'),
                            label: l.profileLogout,
                            onPressed: () =>
                                AuthActionHandler.handleSignOutWithGuard(
                                  context,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sentence with the address in bold, as drawn.
class _VerificationMessage extends StatelessWidget {
  const _VerificationMessage({required this.text, required this.email});

  final String text;
  final String email;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final base = tt.bodyLarge?.copyWith(color: color);
    final at = text.indexOf(email);
    return Text.rich(
      at < 0
          ? TextSpan(text: text, style: base)
          : TextSpan(
              style: base,
              children: [
                TextSpan(text: text.substring(0, at)),
                TextSpan(
                  text: email,
                  style: AppTextStyles.bodyBold.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                TextSpan(text: text.substring(at + email.length)),
              ],
            ),
      textAlign: TextAlign.center,
    );
  }
}
