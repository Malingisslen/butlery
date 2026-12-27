// lib/widgets/common/profile/handlers/auth_action_handler.dart

import 'dart:async';

import 'package:butlery/core/di/child_profile_warning_from_locator.dart';
import 'package:flutter/material.dart';
import 'package:butlery/core/constants/support_mail.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/extensions/localization_extension.dart';
import 'package:butlery/services/auth/sign_out_guard.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/moderation/report_service.dart';
import 'package:butlery/viewmodels/profile/profile_viewmodel.dart';
import 'package:butlery/widgets/common/profile/dialogs/deletion_schedule_dialogs.dart';
import 'package:butlery/widgets/common/profile/dialogs/profile_dialogs.dart';
import 'package:butlery/core/utils/captured_snackbars.dart';
import 'package:butlery/core/utils/snackbar_utils.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/views/auth/mfa_challenge_view.dart';
import 'package:butlery/widgets/guest/guest_erasure.dart';
import 'package:url_launcher/url_launcher.dart';

/// Handler for authentication-related actions (logout, delete account).
class AuthActionHandler {
  /// The one re-authentication entry point (BUT-916 C7). AuthService decides
  /// password or provider; this only renders the password dialog or lets the
  /// provider's sheet open, then the second factor if the account has one.
  /// Returns true on success; on failure [onError] gets the message. Leaving
  /// a dialog or sheet returns false without a message.
  static Future<bool> reauthenticate(
    BuildContext context, {
    void Function(String error)? onError,
    bool forDeletion = false,
    SignInProvider? through,
  }) async {
    final authService = ServiceLocator.get<AuthService>();
    // A challenge left from an earlier attempt must not be taken for this
    // one's.
    authService.clearPendingMfa();
    final provider =
        through ??
        authService.reauthenticationProvider(forDeletion: forDeletion);
    var success = false;
    if (provider == null) {
      final password = await ProfileDialogs.showPasswordDialog(context);
      if (password == null || !context.mounted) return false;
      success = await authService.reauthenticateWithPassword(password);
    } else {
      final outcome = await authService.reauthenticateWithProvider(provider);
      if (outcome == ProviderSignInOutcome.cancelled) return false;
      success = outcome == ProviderSignInOutcome.signedIn;
    }
    final challenge = authService.pendingMfaChallenge;
    if (!success && challenge != null && context.mounted) {
      final result = await Navigator.of(context).push<MfaChallengeResult>(
        MaterialPageRoute(
          builder: (_) => MfaChallengeView(
            challenge: challenge,
            provider: provider,
            forReauthentication: true,
          ),
        ),
      );
      return result != null;
    }
    if (!success && context.mounted) {
      final msg = authService.errorMessage ?? context.l10n.errorSessionExpired;
      onError?.call(msg);
    }
    return success;
  }

  /// Builds the sign-out guard. Replaced in tests.
  @visibleForTesting
  static SignOutGuard Function() guardFactory = () => SignOutGuard(
    authService: ServiceLocator.get<AuthService>(),
    source: const OfflinePendingChangesSource(
      offlineService: ServiceLocator.tryGet<OfflineService>,
    ),
  );

  /// Handle logout flow.
  ///
  /// With changes still in the queue, the sign-out is blocked with an
  /// explanation instead of the plain question: "N ändringar har inte
  /// sparats", Vänta på synk · Logga ut och släng
  /// The queue is only emptied when the
  /// user picks the destructive choice; an ordinary sign-out leaves it on the
  /// device, where it syncs at this account's next sign-in.
  static Future<void> handleLogout(BuildContext context) async {
    // A guest cannot sign back in, so signing out erases the guest at once
    // (BUT-920). Only for an anonymous user; nobody else takes this path.
    if (ServiceLocator.tryGet<AuthService>()?.currentUser?.isAnonymous ??
        false) {
      await _handleGuestLogout(context);
      return;
    }

    final guard = guardFactory();
    final pending = await guard.pendingForCurrentUser();
    if (!context.mounted) return;

    if (!pending.isEmpty) {
      final choice = await ProfileDialogs.showPendingChangesDialog(
        context,
        pending,
      );
      if (choice != PendingChangesChoice.discardAndSignOut ||
          !context.mounted) {
        return;
      }
      try {
        await guard.discardForCurrentUser();
      } catch (e) {
        AppLogger.error('Discarding queued changes failed', e);
        if (context.mounted) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.signOutDiscardFailed,
          );
        }
        return;
      }
      if (context.mounted) await _performLogout(context);
      return;
    }

    final shouldLogout = await ProfileDialogs.showLogoutDialog(context);
    if (shouldLogout == true && context.mounted) {
      await _performLogout(context);
    }
  }

  /// Sign-out from a screen that has no account area (e-mail confirmation).
  /// Same queue guard as [handleLogout], but no confirm dialog when nothing is
  /// waiting, and no navigation: the auth gate swaps the screen itself.
  /// Returns whether a sign-out was tried; false when the person stayed.
  static Future<bool> handleSignOutWithGuard(BuildContext context) async {
    final authService = ServiceLocator.get<AuthService>();
    if (authService.currentUser?.isAnonymous ?? false) {
      return _signOutStuckGuest(context, authService);
    }
    final guard = guardFactory();
    final pending = await guard.pendingForCurrentUser();
    if (!context.mounted) return false;
    final notice = _PushNotice.capture(context, authService);
    if (!pending.isEmpty) {
      final choice = await ProfileDialogs.showPendingChangesDialog(
        context,
        pending,
      );
      if (choice != PendingChangesChoice.discardAndSignOut ||
          !context.mounted) {
        return false;
      }
      try {
        await guard.discardForCurrentUser();
      } catch (e) {
        AppLogger.error('Discarding queued changes failed', e);
        if (context.mounted) {
          SnackBarUtils.showFailure(
            context,
            what: context.l10n.signOutDiscardFailed,
          );
        }
        return false;
      }
    }
    await authService.signOut();
    // No navigation here: the auth gate swaps the screen itself.
    unawaited(notice.showIfNeeded());
    return true;
  }

  /// A guest stuck on a step the server does not answer. When the erasure is
  /// not confirmed either, a second question offers to sign out; the server's
  /// cleanup of unused guest accounts erases the account.
  static Future<bool> _signOutStuckGuest(
    BuildContext context,
    AuthService authService,
  ) async {
    final l10n = context.l10n;
    final confirmed = await GuestErasure.confirm(
      context,
      title: l10n.guestLogoutTitle,
      body: l10n.guestLogoutBody,
      confirmLabel: l10n.guestLogoutConfirm,
    );
    if (!confirmed || !context.mounted) return false;
    final erased = await GuestErasure.eraseAndSignOut(
      context,
      reason: 'guest_sign_out',
      timeout: AccountDeletionService.stuckGuestTimeout,
      reportFailure: false,
    );
    if (!erased) {
      if (!context.mounted) return false;
      final leave = await GuestErasure.confirm(
        context,
        title: l10n.guestLogoutTitle,
        body: l10n.guestLogoutAnywayBody,
        confirmLabel: l10n.profileLogout,
      );
      if (!leave) return false;
    }
    if (authService.currentUser != null) await authService.signOut();
    return true;
  }

  /// Nothing the guest saved can be reached after this, so the queue guard
  /// does not apply: the queue goes with the account.
  static Future<void> _handleGuestLogout(BuildContext context) {
    final l10n = context.l10n;
    return _eraseGuest(
      context,
      title: l10n.guestLogoutTitle,
      confirmLabel: l10n.guestLogoutConfirm,
      reason: 'guest_sign_out',
    );
  }

  static Future<void> _eraseGuest(
    BuildContext context, {
    required String title,
    required String confirmLabel,
    required String reason,
  }) async {
    final confirmed = await GuestErasure.confirm(
      context,
      title: title,
      body: context.l10n.guestLogoutBody,
      confirmLabel: confirmLabel,
    );
    if (!confirmed || !context.mounted) return;
    final erased = await GuestErasure.eraseAndSignOut(context, reason: reason);
    if (erased && context.mounted) {
      Navigator.of(
        context,
        rootNavigator: true,
      ).pushNamedAndRemoveUntil('/auth', (route) => false);
    }
  }

  /// Perform the actual logout.
  static Future<void> _performLogout(BuildContext context) async {
    try {
      final profileViewModel = ServiceLocator.get<ProfileViewModel>();
      final notice = _PushNotice.capture(
        context,
        ServiceLocator.tryGet<AuthService>(),
      );
      await profileViewModel.logout();
      if (context.mounted) {
        Navigator.pushNamedAndRemoveUntil(
          context,
          '/auth',
          (route) => false,
        );
      }
      // After the navigation, never before: the check can wait on the network,
      // and a route change clears the snackbars on screen.
      unawaited(notice.showIfNeeded());
    } catch (e) {
      AppLogger.error('Logout failed', e);
      if (context.mounted) {
        SnackBarUtils.showFailure(
          context,
          what: context.l10n.errorCouldNotLogOut,
        );
      }
    }
  }

  /// Handle account deletion flow - GDPR Article 17.
  ///
  /// The confirmation schedules the deletion (BUT-950); the account is erased
  /// by the server when the grace period ends, and signing in before then
  /// offers an undo.
  static Future<void> handleDeleteAccount(BuildContext context) async {
    // A guest has no password to confirm with, so the account is erased at
    // once, as signing out as a guest does (BUT-920).
    if (ServiceLocator.tryGet<AuthService>()?.currentUser?.isAnonymous ??
        false) {
      final l10n = context.l10n;
      await _eraseGuest(
        context,
        title: l10n.guestDeleteTitle,
        confirmLabel: l10n.guestDeleteConfirm,
        reason: 'guest_account_delete',
      );
      return;
    }

    // The Art. 12(4) notice can no longer be shown after the erasure, because
    // the server runs it days later with nobody signed in. `unknown` is
    // silent, because a failed read must not surface
    // moderation-adjacent text (ADR-0019), and the timeout inside
    // `ownReportStatus` keeps this from stalling the dialog offline.
    final childWarning = childProfileWarningFromLocator().forAdultLeaving();
    final reportStatus = await ServiceLocator.get<ReportService>()
        .ownReportStatus();
    final warnsChildProfiles = await childWarning;
    if (!context.mounted) return;

    // The reason is asked first: "Ett skäl skickas med och hamnar i
    // revisionsraden. Det frågas före, för efteråt finns ingen kvar att
    // fråga".
    final reason = await ProfileDialogs.showDeleteAccountDialog(
      context,
      mayHaveOpenReview: reportStatus == OwnReportStatus.reported,
      warnsChildProfiles: warnsChildProfiles,
    );
    if (reason == null || !context.mounted) return;

    String? reauthError;
    final reauthSuccess = await reauthenticate(
      context,
      onError: (msg) => reauthError = msg,
      forDeletion: true,
    );
    if (!reauthSuccess) {
      if (reauthError != null && context.mounted) {
        _showDeletionFailed(context, cause: reauthError);
      }
      return;
    }
    if (!context.mounted) return;

    DeletionScheduleDialogs.showSchedulingDialog(context);

    try {
      final profileViewModel = ServiceLocator.get<ProfileViewModel>();
      var result = await profileViewModel.scheduleDeletion(reason: reason);

      // The server wants a sign-in at most five minutes old. That is a step,
      // not an error: sign in again and the same request is made again
      // Nothing was scheduled yet.
      if (result.status == DeletionScheduleStatus.requiresReauth &&
          context.mounted) {
        Navigator.pop(context); // Close the waiting state
        final again = await ProfileDialogs.showDeletionReauthStep(context);
        if (!again || !context.mounted) return;
        final reauthed = await reauthenticate(
          context,
          onError: (msg) => reauthError = msg,
          forDeletion: true,
        );
        if (!reauthed || !context.mounted) {
          if (reauthError != null && context.mounted) {
            _showDeletionFailed(context, cause: reauthError);
          }
          return;
        }
        DeletionScheduleDialogs.showSchedulingDialog(context);
        result = await profileViewModel.scheduleDeletion(reason: reason);
      }

      if (!context.mounted) return;
      Navigator.pop(context); // Close the waiting state

      if (!result.isOk) {
        _showDeletionFailed(
          context,
          cause: result.status == DeletionScheduleStatus.network
              ? context.l10n.errorNetwork
              : null,
        );
        return;
      }

      // Shown while still signed in, then signed out: signing out replaces
      // this screen, so a dialog shown after it would never appear.
      try {
        await DeletionScheduleDialogs.showScheduledDialog(
          context,
          scheduledFor: result.scheduledFor,
        );
      } finally {
        await profileViewModel.signOutAfterScheduling();
      }
      if (!context.mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/auth', (route) => false);
    } catch (e) {
      AppLogger.error('Scheduling account deletion failed', e);
      if (context.mounted) {
        Navigator.pop(context); // Close the waiting state
        ProfileDialogs.showErrorDialog(context);
      }
    }
  }

  /// The account was not deleted because of a known [cause] (a failed
  /// sign-in): what did not happen, then why (content-style-guide.md:90).
  static void _showDeletionFailed(BuildContext context, {String? cause}) {
    ProfileDialogs.showErrorDialog(
      context,
      message: SnackBarUtils.failureMessage(
        context.l10n.profileAccountDeleteFailed,
        cause,
      ),
    );
  }

  /// Opens a mail to the privacy address with the audit id in the subject.
  /// The same address the legal views use (support_mail.dart).
  static Future<void> contactSupportAboutDeletion(
    BuildContext context,
    String? auditLogId,
  ) async {
    final subject = Uri.encodeComponent(
      context.l10n.accountDeletionPartialEmailSubject(auditLogId.orEmpty()),
    );
    final uri = Uri.parse('mailto:$privacyMailAddress?subject=$subject');
    final fallback = context.l10n.accountDeletionPartialNoEmail;
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return;
      }
    } on Exception catch (e) {
      AppLogger.error('Could not open the mail app', e);
    }
    if (context.mounted) SnackBarUtils.showFailure(context, what: fallback);
  }
}

/// BUT-2672: a sign-out without a connection leaves the phone's push token at
/// Google, so the account's notices can go on arriving. Says so, once.
class _PushNotice {
  _PushNotice._(this._userId, this._authService, this._bars, this._message);

  /// Everything the notice needs, read while the screen is still there.
  factory _PushNotice.capture(BuildContext context, AuthService? authService) {
    return _PushNotice._(
      authService?.currentUserId,
      authService,
      CapturedSnackBars.capture(context),
      context.l10n.signOutNotificationsMayContinue,
    );
  }

  final String? _userId;
  final AuthService? _authService;
  final CapturedSnackBars _bars;
  final String _message;

  /// Call after the sign-out. Shows the line when the old account's token is
  /// still this phone's.
  Future<void> showIfNeeded() async {
    final userId = _userId;
    final ownership = ServiceLocator.tryGet<PushTokenOwnership>();
    if (userId == null || ownership == null) return;
    if (_authService?.currentUser != null) return;
    if (!await ownership.isHeldBy(userId)) return;
    // Still marked: ask for the deletion the sign-out asks for, so that a
    // token not yet deleted while online is not reported.
    if (await ownership.releaseFor(userId)) return;
    // Someone may have signed in while this waited; the line is not theirs.
    if (_authService?.currentUser != null) return;
    _bars.showConfirmation(_message, showCloseButton: true);
  }
}
