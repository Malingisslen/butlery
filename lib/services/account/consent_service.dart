import 'package:clock/clock.dart';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, VoidCallback, kIsWeb;
import 'package:get_it/get_it.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart' as auth;
import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';
import 'package:butlery/services/account/consent_broadcast.dart';
import 'package:butlery/services/account/terms_acceptance.dart';
import 'package:butlery/core/base/base_service.dart';
import 'package:butlery/core/utils/logger.dart' as app_logger;
import 'package:butlery/core/utils/log_sanitizer.dart';

/// Private subclass that just exposes [ChangeNotifier.notifyListeners] to
/// the surrounding library. ChangeNotifier marks `notifyListeners` as
/// `@protected` — only subclasses can fire it. Composition + this thin
/// shim lets [ConsentService] hold a notifier without itself extending
/// ChangeNotifier (which would clash with `BaseService.dispose()`'s
/// `Future<void>` signature).
class _ConsentChangeNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Service for managing user consent (GDPR Article 7)
/// Handles consent tracking, storage, and validation for GDPR compliance.
/// Now uses FirebaseConsentRepository for secure, validated data access.
///
/// Implements [Listenable] (BUT-752) so multiple subscribers can observe
/// consent changes via the standard `addListener` /
/// `removeListener` contract that the rest of the codebase already uses.
class ConsentService extends BaseService implements Listenable {
  @override
  String get serviceName => 'ConsentService';
  static const String _logTag = 'ConsentService';
  static const String _currentConsentVersion =
      '1.1.0'; // 1.1.0: Added aiProcessing consent purpose

  /// What each consent version changed, per purpose. A version bump adds
  /// its lines here in the same change, with one sentence per line in the
  /// l10n files
  static const List<ConsentChange> changelog = [
    ConsentChange(
      version: '1.1.0',
      purpose: ConsentPurpose.aiProcessing,
      kind: ConsentChangeKind.added,
    ),
  ];

  /// The changes a person who accepted [acceptedVersion] has not seen yet,
  /// oldest first. An unknown or empty version sees every change up to the
  /// current version.
  static List<ConsentChange> changesSince(String? acceptedVersion) {
    return changelog
        .where(
          (c) => compareConsentVersions(c.version, _currentConsentVersion) <= 0,
        )
        .where(
          (c) =>
              acceptedVersion == null ||
              acceptedVersion.isEmpty ||
              compareConsentVersions(c.version, acceptedVersion) > 0,
        )
        .toList();
  }

  final auth.AuthRepository _authRepository;
  final FirebaseConsentRepository _consentRepository;

  /// Notifier fired after any successful consent save (BUT-752). Held by
  /// composition because `BaseService.dispose()` returns `Future<void>`,
  /// which conflicts with `ChangeNotifier.dispose()`'s `void` signature.
  final _ConsentChangeNotifier _changeNotifier = _ConsentChangeNotifier();

  @override
  void addListener(VoidCallback listener) =>
      _changeNotifier.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _changeNotifier.removeListener(listener);

  // Session cache — consent rarely changes, no need to hit Firestore every call
  UserConsent? _cachedConsent;
  String? _cachedUserId;
  bool _cachePopulated = false;

  ConsentService({
    required auth.AuthRepository authRepository,
    required FirebaseConsentRepository consentRepository,
  }) : _authRepository = authRepository,
       _consentRepository = consentRepository {
    // Cross-tab cache invalidation (web-only; no-op on native).
    listenForConsentInvalidation(_clearLocalCacheOnly);
  }

  /// Get current user's consent, or null when there is none or it could not be
  /// read. For checks that refuse on null; [readConsent] tells the two apart.
  Future<UserConsent?> getUserConsent() async {
    try {
      return await readConsent();
    } catch (e) {
      app_logger.AppLogger.warning('[$_logTag] Consent could not be read: $e');
      return null;
    }
  }

  /// Get current user's consent (cached per session, invalidated on save).
  /// Null means the user has no consent record. Throws when the read failed,
  /// and then nothing is cached, so the next call reads again. [refresh] skips
  /// the session's copy, which can be older than a change on another device.
  Future<UserConsent?> readConsent({bool refresh = false}) async {
    final userId = _authRepository.currentUserId;
    if (userId == null) {
      app_logger.AppLogger.warning('[$_logTag] No authenticated user');
      return null;
    }

    // Return cached result if available for same user (includes null = no consent doc)
    if (!refresh && _cachePopulated && _cachedUserId == userId) {
      return _cachedConsent;
    }

    final consent = await _consentRepository.getUserConsent(userId);

    _cachedConsent = consent;
    _cachedUserId = userId;
    _cachePopulated = true;
    return consent;
  }

  /// Switches one purpose on and leaves every other choice as the server has
  /// it, whatever the session's copy says: that copy can be older than a
  /// withdrawal on another device. False when the consent could not be read or
  /// saved, and then nothing was changed.
  Future<bool> grantPurpose(ConsentPurpose purpose) async {
    final userId = _authRepository.currentUserId;
    if (userId == null) return false;
    try {
      final consent = await _consentRepository.grantPurpose(
        userId,
        purpose,
        firstConsent: UserConsent(
          userId: userId,
          purposes: ConsentPurposes.defaults().granting(purpose),
          grantedAt: clock.now(),
          consentVersion: _currentConsentVersion,
          deviceInfo: await _getDeviceInfo(),
        ),
      );
      _cachedConsent = consent;
      _cachedUserId = userId;
      _cachePopulated = true;
      _changeNotifier.notify();
      return true;
    } catch (e) {
      app_logger.AppLogger.error(
        '[$_logTag] ${purpose.name} could not be saved',
        e,
      );
      return false;
    }
  }

  /// Accepts the current consent version and leaves every choice as the server
  /// has it: the copy the renewal was shown from can be older than a withdrawal
  /// on another device. False when nothing was changed.
  Future<bool> acceptCurrentVersion() async {
    final userId = _authRepository.currentUserId;
    if (userId == null) return false;
    try {
      final consent = await _consentRepository.acceptVersion(
        userId,
        consentVersion: _currentConsentVersion,
        deviceInfo: await _getDeviceInfo(),
      );
      if (consent == null) return false;
      _cachedConsent = consent;
      _cachedUserId = userId;
      _cachePopulated = true;
      _changeNotifier.notify();
      return true;
    } catch (e) {
      app_logger.AppLogger.error('[$_logTag] The renewal was not saved', e);
      return false;
    }
  }

  /// Save or update user consent. Saves nothing when the current consent
  /// cannot be read, since [purposes] may then be built on a guess. Reads it
  /// again rather than use the session's copy: a newer version accepted on
  /// another device since then must not be taken back.
  Future<bool> saveConsent(ConsentPurposes purposes) async {
    final userId = _authRepository.currentUserId;
    if (userId == null) {
      app_logger.AppLogger.warning('[$_logTag] No authenticated user');
      return false;
    }

    return await safeExecute(
          () async {
            final existingConsent = await readConsent(refresh: true);
            final now = clock.now();
            final deviceInfo = await _getDeviceInfo();

            final consent =
                existingConsent?.copyWith(
                  purposes: purposes,
                  updatedAt: now,
                  consentVersion: newerConsentVersion(
                    existingConsent.consentVersion,
                    _currentConsentVersion,
                  ),
                  deviceInfo: deviceInfo,
                ) ??
                UserConsent(
                  userId: userId,
                  purposes: purposes,
                  grantedAt: now,
                  updatedAt: null,
                  consentVersion: _currentConsentVersion,
                  deviceInfo: deviceInfo,
                );

            // Use repository for secure storage (includes permission validation and audit logging)
            final success = await _consentRepository.saveConsent(
              userId,
              consent,
              askedVersion: _currentConsentVersion,
            );

            if (success) {
              _cachedConsent = consent;
              _cachedUserId = userId;
              _cachePopulated = true;
              app_logger.AppLogger.info(
                '[$_logTag] Consent saved for user ${userId.maskedUserId}',
              );
              _changeNotifier.notify();
            }

            return success;
          },
          operationName: 'Save consent',
          defaultValue: false,
        ) ??
        false;
  }

  /// Check if user has granted consent for a specific purpose
  Future<bool> hasConsent(ConsentPurpose purpose) async {
    final consent = await getUserConsent();
    if (consent == null) return false;
    return consent.purposes[purpose];
  }

  /// Check if user needs to renew consent (the accepted version is older than
  /// this app's). Without a consent record every optional purpose is off, so
  /// there is nothing to renew. False when the record could not be read: the
  /// question waits for the next start.
  Future<bool> needsConsentRenewal() async {
    try {
      final consent = await readConsent();
      return consent != null && consent.needsRenewal(_currentConsentVersion);
    } catch (e) {
      app_logger.AppLogger.warning('[$_logTag] Renewal check skipped: $e');
      return false;
    }
  }

  /// Whether the signed-in person has no acceptance of the current terms on
  /// record, whatever their consents say. False when it could not be read: the
  /// question waits for the next start.
  Future<bool> needsTermsAcceptance() async {
    try {
      final userId = _authRepository.currentUserId;
      if (userId == null) return false;
      final accepted = await _consentRepository.fetchAcceptedTermsVersion(
        userId,
      );
      return !isCurrentTermsVersion(accepted);
    } catch (e) {
      app_logger.AppLogger.warning('[$_logTag] Terms check skipped: $e');
      return false;
    }
  }

  /// Check if user has all required consents
  Future<bool> hasRequiredConsents() async {
    final consent = await getUserConsent();
    if (consent == null) return false;

    return consent.hasRequiredConsents;
  }

  /// Revoke all optional consents (keep only required ones). Works when the
  /// current consent cannot be read.
  Future<bool> revokeOptionalConsents() async {
    final userId = _authRepository.currentUserId;
    if (userId == null) return false;

    return await safeExecute(
          () async {
            final withdrawn = await _consentRepository.withdrawOptionalPurposes(
              userId,
              askedVersion: _currentConsentVersion,
              deviceInfo: await _getDeviceInfo(),
            );
            if (!withdrawn) return saveConsent(ConsentPurposes.defaults());
            _clearLocalCacheOnly();
            _changeNotifier.notify();
            return true;
          },
          operationName: 'Revoke optional consents',
          defaultValue: false,
        ) ??
        false;
  }

  /// Get consent history for user (for GDPR accountability)
  Future<List<UserConsent>> getConsentHistory() async {
    final userId = _authRepository.currentUserId;
    if (userId == null) return [];

    return await safeExecute(
          () => _consentRepository.getConsentHistory(userId),
          operationName: 'Get consent history',
          defaultValue: <UserConsent>[],
        ) ??
        [];
  }

  /// Get device information for consent tracking
  Future<String> _getDeviceInfo() async {
    return await safeExecute(
          () async {
            if (kIsWeb) {
              return 'Web Browser';
            } else if (Platform.isAndroid) {
              return 'Android Device';
            } else if (Platform.isIOS) {
              return 'iOS Device';
            } else if (Platform.isWindows) {
              return 'Windows Device';
            } else if (Platform.isMacOS) {
              return 'macOS Device';
            } else if (Platform.isLinux) {
              return 'Linux Device';
            } else {
              return 'Unknown Platform';
            }
          },
          operationName: 'Get device info',
          defaultValue: 'Unknown Device',
          logError: false, // This is a minor operation, don't clutter logs
        ) ??
        'Unknown Device';
  }

  // Note: Audit logging for consent changes is now handled automatically by FirebaseConsentRepository

  /// Clear session cache on logout to prevent cross-user data leakage.
  /// Broadcasts the invalidation to other web tabs so they all drop their
  /// per-instance caches in lockstep (BUT-460).
  void clearConsentCache() {
    _clearLocalCacheOnly();
    broadcastConsentInvalidation();
  }

  /// Drops the session's copy, so the next check reads the consent again. For
  /// when the server refused a call the copy said was allowed.
  void forgetCachedConsent() => _clearLocalCacheOnly();

  /// Clear only this instance's cache without rebroadcasting. Used by the
  /// cross-tab listener to break the would-be invalidation echo loop:
  /// tab A clears + broadcasts → tab B receives → tab B clears (no
  /// rebroadcast) → done.
  void _clearLocalCacheOnly() {
    _cachedConsent = null;
    _cachedUserId = null;
    _cachePopulated = false;
  }

  /// Get current consent version
  String get currentConsentVersion => _currentConsentVersion;

  /// Fail-closed consent check for callers that hold a nullable ConsentService.
  /// Returns false if service is null, consent is missing, or any error occurs.
  static Future<bool> checkSafely(
    ConsentService? service,
    ConsentPurpose purpose, {
    String logTag = 'ConsentCheck',
  }) async {
    if (service == null) return false;
    try {
      return await service.hasConsent(purpose);
    } catch (e) {
      app_logger.AppLogger.warning(
        '[$logTag] Failed to check ${purpose.name} consent, denying: $e',
      );
      return false;
    }
  }
}

/// Fail-closed analytics consent gate for DI callers that hold a [GetIt]
/// container (modules, bootstrap stages, `main.dart`).
///
/// Returns `true` only when [ConsentService] is registered AND the user has
/// explicitly granted [ConsentPurpose.analytics]. "Not registered", "no
/// consent doc", and "lookup threw" all collapse to `false` so a pre-sign-in
/// init can never enable analytics-bound infrastructure (Firebase Analytics
/// collection toggle).
Future<bool> hasAnalyticsConsent(
  GetIt container, {
  String logTag = 'AnalyticsConsentGate',
}) async {
  if (!container.isRegistered<ConsentService>()) return false;
  try {
    return await container<ConsentService>().hasConsent(
      ConsentPurpose.analytics,
    );
  } catch (e) {
    app_logger.AppLogger.warning(
      '[$logTag] Analytics consent check failed, denying: $e',
    );
    return false;
  }
}
