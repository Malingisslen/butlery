/// Auth-routing subtree for the Butlery app shell.
///
/// Extracted from `main.dart` (BUT-530). Holds the gate that decides what the
/// signed-in (or signed-out) user sees: the auth view, the soft email-
/// verification gate, the onboarding flow (with mid-flow resume), or the main
/// menu. [InitializationWrapper], [AuthWrapper]/[_AuthWrapperState] and
/// [_OnboardingResumeGate] live together because the wrapper keys the auth
/// state via a private-typed [GlobalKey] — splitting them would break that key.
library;

import 'package:butlery/widgets/common/sheets/butlery_sheet.dart';
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/material.dart';

import 'package:butlery/services/onboarding/onboarding_hold.dart';
import 'package:butlery/core/bootstrap/handlers/acquisition_flush_handler.dart';
import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/services/analytics/pending_acquisition.dart';
import 'package:butlery/core/bootstrap/handlers/recipe_link_handler.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/app/auth/pending_deletion_gate.dart';
import 'package:butlery/app/auth/pending_notice_gate.dart';
import 'package:butlery/app/auth/terms_gate.dart';
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/account/pending_retention_notice_store.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/guest/guest_start_coordinator.dart';
import 'package:butlery/services/onboarding/onboarding_progress_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/theme/app_text_styles.dart';
import 'package:butlery/views/auth/email_verification_view.dart';
import 'package:butlery/views/auth/provider_terms_view.dart';
import 'package:butlery/views/auth_view.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/common/brand/start_splash.dart';
import 'package:butlery/widgets/common/buttons/action_buttons.dart';
import 'package:butlery/widgets/common/buttons/butlery_text_button.dart';
import 'package:butlery/widgets/common/profile/handlers/auth_action_handler.dart';
import 'package:butlery/widgets/common/state_widget.dart';

class InitializationWrapper extends StatelessWidget {
  // CRITICAL: Use GlobalKey to prevent AuthWrapper recreation
  static final GlobalKey<_AuthWrapperState> _authWrapperKey =
      GlobalKey<_AuthWrapperState>();

  const InitializationWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return AuthWrapper(key: _authWrapperKey);
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  /// What a signed-in person with nothing left to answer lands on. Replaced
  /// in tests, which would otherwise need every service the tabs use.
  @visibleForTesting
  static WidgetBuilder mainMenuBuilder = (_) => LayoutScaffolds.mainMenu();

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  Widget? _onboardingChild;
  late final AuthService _authService;
  late final UserService _userService;
  GuestStartCoordinator? _guestStart;
  bool _verificationDismissed = false;
  bool _wasAuthenticated = false;
  bool _guestSigningOut = false;
  bool _signingOut = false;
  String? _upgradeCheckedFor;

  /// Only gate users created after this date (grandfather existing users).
  static final DateTime _verificationGateDate = DateTime(2026, 3, 20);

  @override
  void initState() {
    super.initState();
    _authService = ServiceLocator.get<AuthService>();
    _userService = ServiceLocator.get<UserService>();
    _guestStart = ServiceLocator.tryGet<GuestStartCoordinator>();

    // Log initial state
    if (_authService.currentUser != null) {
      AppLogger.debug(
        'AuthWrapper: User logged in at startup: ${_authService.currentUser!.uid}',
      );
    }

    // Listen to AuthService ChangeNotifier for auth state changes
    _authService.addListener(_onAuthStateChanged);
    // Listen to UserService to react when profile loads
    _userService.addListener(_onUserProfileChanged);
    OnboardingHold.active.addListener(_onUserProfileChanged);
    _guestStart?.addListener(_onUserProfileChanged);

    // Handle race: if UserService loaded the profile before our listener
    // was attached, we'd never get notified. Re-read state after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _userService.currentUserProfile != null) {
        setState(() {});
        _retryUnfinishedGuestUpgrade();
      }
    });
  }

  void _onAuthStateChanged() {
    if (mounted) {
      setState(() {});

      final user = _authService.currentUser;
      if (user != null) {
        AppLogger.debug(
          'AuthWrapper: User authenticated: ${user.uid.maskedUserId}',
        );
        // Do NOT drain pending deep links or incoming shares here: the user
        // may still face ProviderTermsView, EmailVerificationView, or the
        // onboarding age gate. RecipeLinkCheckpoint drains them once all gates
        // have passed and the main app shell is mounted (BUT-2782).
        if (!_wasAuthenticated) {
          unawaited(AcquisitionFlushHandler.flush());
          // Somebody else now owns this device session, so an unread Art. 12(4)
          // notice about a DIFFERENT account must not surface to them. Without
          // this the record survives until it expires, so a third family member
          // could meet it weeks later — a much wider window than "the next
          // person who opens the app". Best-effort and silent: the store logs
          // its own failures, and there is nothing useful to do here on one.
          unawaited(
            ServiceLocator.get<PendingRetentionNoticeStore>().clear(),
          );
        }
      } else {
        AppLogger.debug('AuthWrapper: User signed out');
        // A channel learned for one person must not follow the next one.
        if (_wasAuthenticated) PendingAcquisition.clear();
        // The next sign-in answers the terms and the introduction again
        // before any deep link, share or protected route may open (BUT-2782).
        AppShellReadiness.reset();
      }
      _wasAuthenticated = user != null;
    }
  }

  void _onUserProfileChanged() {
    if (mounted) {
      setState(() {});
      // A guest who registers keeps the same uid, so no sign-in transition
      // fires; the profile changing is what shows the upgrade.
      unawaited(AcquisitionFlushHandler.flush());
      _retryUnfinishedGuestUpgrade();
    }
  }

  // BUT-920: an upgrade whose last step failed gets its retry once the
  // profile, which holds the birth year, has loaded for that account.
  void _retryUnfinishedGuestUpgrade() {
    final profile = _userService.currentUserProfile;
    if (profile == null || profile.uid == _upgradeCheckedFor) return;
    _upgradeCheckedFor = profile.uid;
    unawaited(
      ServiceLocator.tryGet<AgeVerificationService>()
          ?.retryUnfinishedGuestUpgrade(birthYear: profile.birthYear),
    );
  }

  /// A guest cannot sign back in, so the handler asks before it erases.
  /// [context] is the error view's own: if the profile loads meanwhile the
  /// guest is no longer stuck, and the handler stops there.
  Future<void> _signOutGuest(BuildContext context) async {
    if (_guestSigningOut) return;
    _guestSigningOut = true;
    try {
      final tried = await AuthActionHandler.handleSignOutWithGuard(context);
      if (!tried || !context.mounted) return;
      if (_authService.currentUser != null && _authService.hasError) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.errorCouldNotLogOut,
        );
      }
    } finally {
      _guestSigningOut = false;
    }
  }

  Future<void> _signOutFromProfileError(BuildContext context) async {
    if (_signingOut) return;
    _signingOut = true;
    try {
      await _authService.signOut();
      if (!context.mounted) return;
      if (_authService.currentUser != null && _authService.hasError) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.errorCouldNotLogOut,
        );
      }
    } finally {
      _signingOut = false;
    }
  }

  @override
  void dispose() {
    AppLogger.debug(
      'AuthWrapper: Disposing wrapper for user: ${_authService.currentUser?.uid.maskedUserId ?? 'NULL'}',
    );
    _authService.removeListener(_onAuthStateChanged);
    _userService.removeListener(_onUserProfileChanged);
    OnboardingHold.active.removeListener(_onUserProfileChanged);
    _guestStart?.removeListener(_onUserProfileChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // State-based rendering - AuthService ChangeNotifier triggers rebuilds
    final user = _authService.currentUser;

    if (user != null) {
      return PendingDeletionGate(
        key: ValueKey('pending_deletion_${user.uid}'),
        builder: (context) => _buildSignedIn(context, user),
      );
    }

    AppLogger.debug('AuthWrapper: No user logged in, showing auth view');
    return const PendingNoticeGate(child: AuthView());
  }

  Widget _buildSignedIn(BuildContext context, User user) {
    // BUT-916 C1: a new Google/Apple account answers the terms first;
    // nothing is created for it before that.
    if (_userService.termsPending) {
      return ProviderTermsView(key: ValueKey('terms_${user.uid}'));
    }

    // BUT-920: a guest reaches Hem only after the age check and the starter
    // recipes, which run after the sign-in has already brought us here.
    if (user.isAnonymous && (_guestStart?.isRunning ?? false)) {
      return StartSplash(message: context.l10n.guestStartPreparing);
    }

    // Email verification gate for new users (soft — dismissable). A guest
    // has no address to verify.
    if (!_verificationDismissed && !user.isAnonymous) {
      final createdAfterGate =
          user.metadata.creationTime?.isAfter(
            _verificationGateDate,
          ) ??
          false;

      if (createdAfterGate && !user.emailVerified) {
        return EmailVerificationView(
          email: user.email.orEmpty(),
          key: ValueKey('verify_${user.uid}'),
          onDismiss: () {
            setState(() => _verificationDismissed = true);
          },
        );
      }
    }

    // Check if user has completed onboarding
    final profile = _userService.currentUserProfile;
    if (profile == null) {
      // BUG-12: a null profile can mean "still loading" OR "load/create
      // failed" (permission-denied / App Check / unavailable). Only show the
      // bare spinner while genuinely loading — when the load errored, show a
      // retryable error state so the user isn't stuck on an endless spinner.
      if (_userService.hasError) {
        return Builder(
          builder: (context) => _ProfileLoadErrorView(
            message:
                _userService.error ?? context.l10n.errorCouldNotLoadProfile,
            onRetry: () => _userService.retryLoadProfile(),
            // A guest cannot sign back in, so they are asked first (BUT-2727).
            // Every other signed-in account (email, Google, Apple, or without
            // an address) can sign out directly to recover from a stuck load
            // (BUT-2782).
            onSignOut: user.isAnonymous
                ? () => _signOutGuest(context)
                : () => _signOutFromProfileError(context),
          ),
        );
      }
      // The start screen: plate line plus text, never a spinner.
      return const StartSplash();
    }
    // One onboarding subtree per account, kept until onboarding is over: the
    // fresh-signup test below is about the clock and would otherwise swap the
    // wizard for the resume gate on any rebuild after five seconds, and the
    // completion write flips the profile before the last screen has been shown.
    final held = _onboardingChild;
    if (held != null &&
        held.key == ValueKey('onboarding_${user.uid}') &&
        (!profile.hasCompletedOnboarding || OnboardingHold.active.value)) {
      return held;
    }
    _onboardingChild = null;
    if (!profile.hasCompletedOnboarding) {
      AppLogger.debug('AuthWrapper: User needs onboarding');
      // BUT-745: Skip the resume Firestore round-trip for users who just
      // signed up — there can't be a progress doc yet, so the gate's
      // FutureBuilder spinner is pure flicker. Heuristic: auth-account is
      // fresh (creationTime within ~5s of now). Falls through to the gate
      // when creationTime is null/unknown so returning users still resume
      // correctly.
      final createdAt = user.metadata.creationTime;
      final isFreshSignup =
          createdAt != null &&
          clock.now().difference(createdAt) < const Duration(seconds: 5);
      if (isFreshSignup) {
        return _onboardingChild = KeyedSubtree(
          key: ValueKey('onboarding_${user.uid}'),
          child: const OnboardingView(initialPage: 0),
        );
      }
      return _onboardingChild = _OnboardingResumeGate(
        key: ValueKey('onboarding_${user.uid}'),
        userId: user.uid,
      );
    }

    AppLogger.debug(
      'AuthWrapper: NAVIGATION SUCCESS - User logged in: ${user.uid.maskedUserId}',
    );
    return TermsCheckpoint(
      key: ValueKey(user.uid),
      uid: user.uid,
      child: RecipeLinkCheckpoint(
        uid: user.uid,
        child: AuthWrapper.mainMenuBuilder(context),
      ),
    );
  }
}

/// BUT-675: One-shot Firestore lookup to resolve the next-incomplete onboarding
/// step for resume support. Fires the `onboarding_resumed` analytics event when
/// the user re-enters mid-flow, and the `onboarding_abandoned` event + a
/// bottom-sheet nudge when the last step is older than 24h.
class _OnboardingResumeGate extends StatefulWidget {
  final String userId;

  const _OnboardingResumeGate({super.key, required this.userId});

  @override
  State<_OnboardingResumeGate> createState() => _OnboardingResumeGateState();
}

class _OnboardingResumeGateState extends State<_OnboardingResumeGate> {
  late final Future<_ResumeResolution> _future;
  bool _nudgeShown = false;

  @override
  void initState() {
    super.initState();
    _future = _resolve();
  }

  Future<_ResumeResolution> _resolve() async {
    // BUT-743: resolved via DI; no FirebaseFirestore.instance here.
    final svc = ServiceLocator.get<OnboardingProgressService>();
    final progress = await svc.readProgress(widget.userId);
    final pageIndex = svc.resolveResumePageIndex(progress);
    final showNudge = svc.shouldShowAbandonedNudge(progress, clock.now());
    // Fire-and-forget analytics — never block UI.
    if (progress.hasProgress && (pageIndex ?? 0) > 0) {
      unawaited(svc.logResumed(lastStep: progress.lastCompletedStep));
    }
    if (showNudge) {
      unawaited(svc.logAbandoned(lastStep: progress.lastCompletedStep));
    }
    return _ResumeResolution(
      pageIndex: pageIndex ?? 0,
      showNudge: showNudge,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ResumeResolution>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData) {
          return StartSplash(message: context.l10n.loadingOnboardingResume);
        }
        final resolution = snap.data!;
        // Schedule nudge for after first frame so we have a Scaffold context.
        if (resolution.showNudge && !_nudgeShown) {
          _nudgeShown = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showResumeNudge(context);
          });
        }
        return OnboardingView(initialPage: resolution.pageIndex);
      },
    );
  }

  Future<void> _showResumeNudge(BuildContext context) async {
    final l10n = context.l10n;
    await showButlerySheet<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: AppDimensions.layoutMarginOf(ctx),
              vertical: AppDimensions.space16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.onboardingResumeTitle,
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: AppDimensions.space8),
                Text(
                  l10n.onboardingResumeBody,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppDimensions.space24),
                ActionButtons.primaryButton(
                  ctx,
                  label: l10n.onboardingResumeCta,
                  onPressed: () => Navigator.of(ctx).pop(),
                  isExpanded: true,
                  square: true,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ResumeResolution {
  final int pageIndex;
  final bool showNudge;
  const _ResumeResolution({required this.pageIndex, required this.showNudge});
}

/// BUG-12: Retryable error state shown when the user is authenticated but the
/// profile load/create failed. Replaces the previously un-retryable spinner.
class _ProfileLoadErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onSignOut;

  const _ProfileLoadErrorView({
    required this.message,
    required this.onRetry,
    this.onSignOut,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: StateWidget.error(
                message: message,
                actionLabel: context.l10n.commonRetry,
                onAction: onRetry,
              ),
            ),
            if (onSignOut != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppDimensions.space24),
                child: ButleryTextButton(
                  label: context.l10n.profileLogout,
                  onPressed: onSignOut,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
