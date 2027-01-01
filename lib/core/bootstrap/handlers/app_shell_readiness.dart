/// Tracks whether the signed-in user has cleared every mandatory startup gate
/// (pending deletion, provider terms, guest start, email verification,
/// profile load, mandatory onboarding / age gate, and terms renewal) and is on
/// the main app shell.
///
/// External entry points — deep links, incoming OS shares, clipboard recipe
/// prompts, and protected routes in [AppRouter] — consult this before pushing
/// anything onto the navigator so no route can cover or bypass the age gate or
/// terms screens.
library;

abstract final class AppShellReadiness {
  static String? _readyUid;
  static String? _termsBlockedUid;
  static String? _onboardingImportUid;

  /// True only when [uid] is mounted on the main app shell and is not blocked
  /// by a terms renewal overlay.
  static bool isReady(String? uid) =>
      uid != null && uid == _readyUid && _termsBlockedUid != uid;

  /// True only while [uid] is on the final import step of onboarding (after
  /// passing terms and the age gate on step 0) and is not blocked by terms
  /// renewal. Used by [AppRouter] to allow the wizard's explicit import routes.
  static bool isOnboardingImportAllowed(String? uid) =>
      uid != null && uid == _onboardingImportUid && _termsBlockedUid != uid;

  static void markReady(String uid) {
    _readyUid = uid;
    if (_onboardingImportUid == uid) {
      _onboardingImportUid = null;
    }
  }

  /// Clears readiness only when [uid] is the account currently marked ready,
  /// so a previous wrapper's dispose never clears a newly signed-in user.
  static void clearReady(String uid) {
    if (_readyUid == uid) {
      _readyUid = null;
    }
  }

  static void setTermsBlocking(String uid, {required bool blocking}) {
    if (blocking) {
      _termsBlockedUid = uid;
    } else if (_termsBlockedUid == uid) {
      _termsBlockedUid = null;
    }
  }

  static void setOnboardingImportAllowed(String uid, {required bool allowed}) {
    if (allowed) {
      _onboardingImportUid = uid;
    } else if (_onboardingImportUid == uid) {
      _onboardingImportUid = null;
    }
  }

  static void clearOnboardingImportAllowed([String? uid]) {
    if (uid == null || _onboardingImportUid == uid) {
      _onboardingImportUid = null;
    }
  }

  static void reset() {
    _readyUid = null;
    _termsBlockedUid = null;
    _onboardingImportUid = null;
  }
}
