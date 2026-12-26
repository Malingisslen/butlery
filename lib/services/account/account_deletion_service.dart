import 'package:cloud_functions/cloud_functions.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart' as app_logger;
import 'package:butlery/models/account/retained_record.dart';

/// BUT-788: client wrapper for the server-side account-deletion callable.
///
/// The cascade itself lives in `functions/src/account/request-account-
/// deletion.ts`. This class is now a thin orchestrator:
///
///   1. Pre-CF: clear the local offline cache, which the CF can't reach.
///   2. Invoke the `requestAccountDeletion` callable. The CF runs the
///      Firestore cascade + Storage cleanup as Admin SDK, then calls
///      `admin.auth().deleteUser(uid)` LAST.
///   3. Post-CF: reset local notification state and sign the user out.
///
/// **No client-side `user.delete()` call** — that was the source of the
/// auth-context race the rewrite eliminated.
///
/// **Re-auth requirement**: the CF rejects requests when the ID token's
/// `auth_time` claim is older than 5 minutes. The error surfaces here as
/// `result['requiresReauth'] = true`; callers prompt for re-authentication
/// and retry.
class AccountDeletionService extends BaseService {
  @override
  String get serviceName => 'AccountDeletionService';

  final AuthService _authService;
  final FirebaseFunctions _functions;
  // Looked up when a deletion runs, like the reset below: OfflineService is
  // user-scoped too, and may not exist yet when this service is built.
  final OfflineService? Function() _offlineService;
  // Not the NotificationService itself: it is user-scoped and replaced at
  // sign-in, while this service is app-scoped.
  final Future<void> Function() _resetNotificationsForLogout;
  static const String _logTag = 'AccountDeletionService';
  static const String _callableName = 'requestAccountDeletion';
  static const String _scheduleCallableName = 'scheduleAccountDeletion';
  static const String _cancelCallableName = 'cancelAccountDeletion';
  static const String _claimName = 'deletionScheduledFor';

  /// How long the server gets to erase a guest who cannot get further until
  /// it has answered.
  static const Duration stuckGuestTimeout = Duration(seconds: 30);

  AccountDeletionService({
    required AuthService authService,
    required FirebaseFunctions functions,
    required OfflineService? Function() offlineService,
    required Future<void> Function() resetNotificationsForLogout,
  }) : _authService = authService,
       _functions = functions,
       _offlineService = offlineService,
       _resetNotificationsForLogout = resetNotificationsForLogout;

  /// Delete this user's account.
  ///
  /// Result map shape preserved for backwards compatibility with
  /// `ProfileViewModel`:
  ///   - `success` (bool) — overall outcome.
  ///   - `deletedCollections` (`List<String>`) — collections the CF deleted.
  ///   - `failedCollections` (`List<String>`) — collections that failed.
  ///   - `errors` (`List<String>`) — error messages.
  ///   - `auditLogId` (String?) — id of the deletion-audit row.
  ///   - `requiresReauth` (bool) — set when the CF rejects on stale
  ///     `auth_time`; caller must trigger re-authentication and retry.
  ///   - `retained` (`List<RetainedRecord>`) — records lawfully kept under
  ///     GDPR Art. 17(3); empty on an ordinary deletion.
  ///   - `cfCompleted` (bool) — whether the callable answered. False means
  ///     the cascade never reported, so the account must be treated as
  ///     still existing.
  ///
  /// [reason] is the user's own answer to "Varför raderar du kontot?", asked
  /// before anything is deleted; it reaches the audit
  /// row through the callable.
  ///
  /// [timeout] ends the call itself. Do not put a `.timeout` on this future
  /// instead: the steps after a late answer would sign out whoever is signed
  /// in by then.
  Future<Map<String, dynamic>> deleteUserAccount({
    required String reason,
    bool createAuditLog = true,
    Duration? timeout,
  }) async {
    final result = <String, dynamic>{
      'success': false,
      'deletedCollections': <String>[],
      'failedCollections': <String>[],
      'errors': <String>[],
      'auditLogId': null,
      // BUT-2046 follow-up: records kept under GDPR Art. 17(3), so the profile
      // screen can give the person the Art. 12(4) notice before it navigates
      // away — this method signs out before it returns, so the notice is the
      // last thing shown, not the last thing shown while signed in. Empty on
      // every ordinary deletion, which is the common case and must stay
      // indistinguishable from the old behaviour.
      'retained': <RetainedRecord>[],
      // Whether the callable answered at all. Until it has, the account is
      // certainly NOT gone, so a failure before that point can never be
      // described as a partial deletion ("kontot *är*
      // borta" is what makes an outcome partial rather than failed).
      'cfCompleted': false,
    };

    final uid = _authService.currentUserId;
    if (uid == null) {
      result['errors'] = ['No authenticated user'];
      return result;
    }

    app_logger.AppLogger.info('[$_logTag] Starting account deletion');

    // Pre-CF: clear local offline cache. Client-only — no CF equivalent.
    final offlineService = _offlineService();
    if (offlineService != null) {
      try {
        await offlineService.clearUserData(uid);
      } catch (e) {
        app_logger.AppLogger.warning(
          '[$_logTag] Offline cache cleanup failed: $e',
        );
        // Non-fatal — proceeds to CF call.
      }
    }

    // Server-side cascade + admin.auth().deleteUser(uid).
    try {
      final callable = _functions.httpsCallable(
        _callableName,
        options: HttpsCallableOptions(
          timeout: timeout ?? const Duration(minutes: 9),
        ),
      );
      final response = await callable.call<Map<dynamic, dynamic>>({
        'reason': reason,
      });
      _mergeCfResult(response.data, result);
      result['cfCompleted'] = true;
    } on FirebaseFunctionsException catch (e) {
      _handleCfException(e, result);
      return result;
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] CF call failed', e);
      result['errors'] = [...(result['errors'] as List<String>), 'cf_call: $e'];
      return result;
    }

    // The sign-out below clears them too, but only when every step before its
    // clearing succeeds, and the account is already gone.
    await WaitingLinksStore.clearAll();
    await PendingImportStore.clearAll();

    // Post-CF: reset local notification state, then sign out.
    try {
      await _resetNotificationsForLogout();
    } catch (e) {
      app_logger.AppLogger.warning(
        '[$_logTag] Failed to reset notification service: $e',
      );
    }
    try {
      await _authService.signOut();
    } catch (e) {
      app_logger.AppLogger.warning(
        '[$_logTag] Sign-out after deletion failed: $e',
      );
    }

    app_logger.AppLogger.info(
      '[$_logTag] Account deletion completed: success=${result['success']}',
    );
    return result;
  }

  /// Ask the server to delete the account after the grace period instead of
  /// now (BUT-950). Nothing is erased yet, so the offline cache stays as it
  /// is.
  Future<DeletionScheduleResult> scheduleAccountDeletion({
    required String reason,
  }) async {
    if (_authService.currentUserId == null) {
      return const DeletionScheduleResult(DeletionScheduleStatus.failed);
    }
    // App Store 5.1.1(v), BUT-916 C10: Apple's tokens are revoked at the
    // request, before scheduling. It never throws and never blocks the
    // deletion; undoing within the grace period means signing in with Apple
    // again.
    await _authService.revokeAppleSignIn();
    final DateTime? scheduledFor;
    try {
      final response = await _functions
          .httpsCallable(_scheduleCallableName)
          .call<Map<dynamic, dynamic>>({'reason': reason});
      scheduledFor = _epochMsToDate(response.data['scheduledFor']);
    } on FirebaseFunctionsException catch (e) {
      return DeletionScheduleResult(_statusFor(e));
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] schedule call failed', e);
      return const DeletionScheduleResult(DeletionScheduleStatus.failed);
    }

    return DeletionScheduleResult(
      DeletionScheduleStatus.ok,
      scheduledFor: scheduledFor,
    );
  }

  /// Signs out after a deletion was scheduled. Kept apart from
  /// [scheduleAccountDeletion] so the confirmation with the date can be shown
  /// first: signing out replaces the screen that would show it.
  Future<void> signOutAfterScheduling() async {
    try {
      await _resetNotificationsForLogout();
    } catch (e) {
      app_logger.AppLogger.warning(
        '[$_logTag] Failed to reset notification service: $e',
      );
    }
    try {
      await _authService.signOut();
    } catch (e) {
      app_logger.AppLogger.warning(
        '[$_logTag] Sign-out after scheduling failed: $e',
      );
    }
  }

  /// Undo a scheduled deletion. The ID token is refreshed afterwards because
  /// the claim lives in the token: until it is replaced, [scheduledDeletionAt]
  /// would keep reporting a deletion that no longer exists.
  Future<DeletionScheduleResult> cancelScheduledDeletion() async {
    try {
      await _functions.httpsCallable(_cancelCallableName).call<dynamic>({});
    } on FirebaseFunctionsException catch (e) {
      return DeletionScheduleResult(_statusFor(e));
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] cancel call failed', e);
      return const DeletionScheduleResult(DeletionScheduleStatus.failed);
    }
    try {
      await _authService.currentUser?.getIdToken(true);
    } catch (e) {
      // The server has already cancelled, so this is not a failure: a retry
      // would find nothing to cancel. The next sign-in reads a fresh token.
      app_logger.AppLogger.warning(
        '[$_logTag] Token refresh after cancelling failed: $e',
      );
    }
    return const DeletionScheduleResult(DeletionScheduleStatus.ok);
  }

  /// When the account will be deleted, or null when no deletion is pending.
  /// Read from the token already on the device; a read that fails counts as
  /// "nothing pending" so a broken read can never lock the user out of the app.
  Future<DateTime?> scheduledDeletionAt() async {
    try {
      final token = await _authService.currentUser?.getIdTokenResult();
      return _epochMsToDate(token?.claims?[_claimName]);
    } catch (e) {
      app_logger.AppLogger.warning(
        '[$_logTag] Could not read the deletion claim: $e',
      );
      return null;
    }
  }

  DateTime? _epochMsToDate(Object? ms) =>
      ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;

  DeletionScheduleStatus _statusFor(FirebaseFunctionsException e) {
    app_logger.AppLogger.error(
      '[$_logTag] CF rejected request: ${e.code} — ${e.message}',
      e,
    );
    final details = e.details;
    final code = details is Map ? details['code'] : null;
    if (e.code == 'unauthenticated' ||
        (e.code == 'failed-precondition' && code == 'requires-recent-login')) {
      return DeletionScheduleStatus.requiresReauth;
    }
    if (e.code == 'failed-precondition' && code == 'deletion-in-progress') {
      return DeletionScheduleStatus.deletionInProgress;
    }
    if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
      return DeletionScheduleStatus.network;
    }
    return DeletionScheduleStatus.failed;
  }

  /// Translate a `FirebaseFunctionsException` into the result-map shape.
  /// `failed-precondition` with `code: requires-recent-login` becomes
  /// `requiresReauth: true` so the caller can prompt the user.
  void _handleCfException(
    FirebaseFunctionsException e,
    Map<String, dynamic> result,
  ) {
    app_logger.AppLogger.error(
      '[$_logTag] CF rejected request: ${e.code} — ${e.message}',
      e,
    );
    final details = e.details;
    final code = details is Map ? details['code'] : null;
    if (e.code == 'failed-precondition' && code == 'requires-recent-login') {
      result['requiresReauth'] = true;
    } else if (e.code == 'unauthenticated') {
      result['requiresReauth'] = true;
    }
    (result['errors'] as List).add('cf_${e.code}: ${e.message.orEmpty()}');
  }

  void _mergeCfResult(
    Map<dynamic, dynamic>? data,
    Map<String, dynamic> result,
  ) {
    if (data == null) return;
    if (data['success'] is bool) {
      result['success'] = data['success'];
    }
    // whereType<String>() returns Iterable<String> directly. The earlier
    // `.cast<String>()` approach produced a lazy CastList<dynamic, String>
    // whose runtime type didn't match the `List<String>` addAll target — the
    // iterable check fired at addAll time, swallowing the CF response.
    if (data['deletedCollections'] is List) {
      (result['deletedCollections'] as List<String>).addAll(
        (data['deletedCollections'] as List).whereType<String>(),
      );
    }
    if (data['failedCollections'] is List) {
      (result['failedCollections'] as List<String>).addAll(
        (data['failedCollections'] as List).whereType<String>(),
      );
    }
    if (data['errors'] is List) {
      (result['errors'] as List<String>).addAll(
        (data['errors'] as List).map<String>((e) => e.toString()),
      );
    }
    if (data['auditLogId'] is String) {
      result['auditLogId'] = data['auditLogId'];
    }
    // Parsed here rather than passed through raw: the dialog must not read a
    // map straight off the wire, and a shape the server never sends degrades to
    // "nothing kept" instead of throwing away the notice.
    result['retained'] = RetainedRecord.listFrom(data['retained']);
  }
}

enum DeletionScheduleStatus {
  ok,
  requiresReauth,
  deletionInProgress,
  network,
  failed,
}

class DeletionScheduleResult {
  const DeletionScheduleResult(this.status, {this.scheduledFor});

  final DeletionScheduleStatus status;
  final DateTime? scheduledFor;

  bool get isOk => status == DeletionScheduleStatus.ok;
}
