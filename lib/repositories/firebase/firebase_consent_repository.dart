import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/constants/firestore_collections.dart';

/// Repository for GDPR consent management (Article 7: Conditions for consent).
/// This repository handles persistent storage and retrieval of user consent
/// with comprehensive security validation and audit logging to ensure GDPR compliance.
/// **GDPR Compliance:**
/// - Article 7: Conditions for Consent (CRITICAL requirement)
/// - Article 4(11): Definition of consent
/// - Article 13: Information to be provided where personal data are collected
/// **Security Model:**
/// - Users can only read/write their own consent
/// - All consent operations are audit logged
/// - Consent version tracking for policy changes
/// - Device information tracking for audit trails
/// **Data Structure:**
/// ```
/// users/{userId}/consent/current
/// ```
class FirebaseConsentRepository extends BaseFirebaseRepository<UserConsent> {
  static const String _collectionPath = FirestoreCollections.users;
  static const String _consentSubcollection = FirestoreCollections.userConsent;
  static const String _currentConsentDoc = 'current';

  // Local reference to audit repository for custom methods
  final FirebaseAuditRepository? _localAuditRepository;

  FirebaseConsentRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  }) : _localAuditRepository = auditRepository;
  @override
  String get collectionName => _consentSubcollection;

  @override
  UserConsent fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    return UserConsent.fromFirestore(doc);
  }

  @override
  Map<String, dynamic> toFirestore(UserConsent entity) {
    return entity.toFirestore();
  }

  @override
  String getId(UserConsent entity) {
    // Consent uses fixed "current" document ID
    return _currentConsentDoc;
  }

  // Users can only access their own consent data (self-access only)

  @override
  Future<bool> validateCreatePermission(
    String userId,
    UserConsent entity,
  ) async {
    // User can only create consent for themselves
    return userId == entity.userId;
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    UserConsent? entity,
  ) async {
    // User can only read their own consent
    if (entity != null) {
      return userId == entity.userId;
    }
    // If entity not provided, check if resourceId matches userId (for subcollection pattern)
    return true; // Will be validated in getUserConsent method
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    UserConsent entity,
  ) async {
    // User can only update their own consent
    return userId == entity.userId;
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    // User can only delete their own consent
    // resourceId in this case is the userId from the subcollection path
    return true; // Will be validated in deleteConsent method
  }

  /// Validate user is accessing their own consent
  Future<void> _validateSelfAccess(String userId, String operation) async {
    await validateSelfOperation(
      currentUserId: requireCurrentUserId(),
      targetUserId: userId,
      operation: operation,
    );
  }

  /// Get user's consent
  /// Null means there is no consent document. A failed read throws, so a caller
  /// never mistakes it for "nothing chosen" and writes over the choices.
  /// **Security:** Users can only read their own consent
  Future<UserConsent?> getUserConsent(String userId) async {
    try {
      // Validate permission
      await _validateSelfAccess(userId, 'read');

      final doc = await firestore
          .collection(_collectionPath)
          .doc(userId)
          .collection(_consentSubcollection)
          .doc(_currentConsentDoc)
          .get();

      if (!doc.exists) {
        AppLogger.debug('No consent found for user ${userId.maskedUserId}');
        return null;
      }

      final consent = UserConsent.fromFirestore(doc);
      AppLogger.info(
        '✅ Retrieved consent for user ${userId.maskedUserId} (version: ${consent.consentVersion})',
      );
      return consent;
    } catch (e) {
      AppLogger.error(
        'Failed to get user consent for ${userId.maskedUserId}: $e',
      );
      rethrow;
    }
  }

  /// The terms version the account holder accepted, stored on the account
  /// itself by `recordTermsAcceptance`. Null when no acceptance with a time and
  /// a version is stored. An acceptance given offline counts while it waits to
  /// be sent. A failed read throws, as in [getUserConsent].
  /// **Security:** Users can only read their own acceptance
  Future<String?> fetchAcceptedTermsVersion(String userId) async {
    await _validateSelfAccess(userId, 'read');
    // By default a server time that is not yet written reads as null.
    final doc = await firestore
        .collection(_collectionPath)
        .doc(userId)
        .get(
          const GetOptions(
            serverTimestampBehavior: ServerTimestampBehavior.estimate,
          ),
        );
    final data = doc.data();
    if (data?['termsAcceptedAt'] is! Timestamp) return null;
    final version = data?['termsVersion'];
    return version is String && version.isNotEmpty ? version : null;
  }

  /// Switches [purpose] on in one transaction, so a withdrawal of another
  /// purpose made on another device at the same time is kept. The accepted
  /// version is left as it was: a yes to one purpose is not a yes to the other
  /// changes in a newer version. Without a consent document [firstConsent] is
  /// written. Returns the consent as it then stands; throws when it could not
  /// be read or written.
  Future<UserConsent> grantPurpose(
    String userId,
    ConsentPurpose purpose, {
    required UserConsent firstConsent,
  }) async {
    await _validateSelfAccess(userId, 'write');
    final ref = firestore
        .collection(_collectionPath)
        .doc(userId)
        .collection(_consentSubcollection)
        .doc(_currentConsentDoc);

    final (
      consent,
      changed,
    ) = await runTransactionWithNativeErrors<(UserConsent, bool)>(firestore, (
      tx,
    ) async {
      final doc = await tx.get(ref);
      if (!doc.exists) {
        tx.set(ref, firstConsent.toFirestore());
        return (firstConsent, true);
      }
      final stored = UserConsent.fromFirestore(doc);
      if (stored.purposes[purpose]) return (stored, false);
      final granted = stored.copyWith(
        purposes: stored.purposes.granting(purpose),
        updatedAt: firstConsent.grantedAt,
        deviceInfo: firstConsent.deviceInfo,
      );
      tx.update(ref, {
        'purposes.${purpose.name}': true,
        'updatedAt': Timestamp.fromDate(firstConsent.grantedAt),
        'deviceInfo': firstConsent.deviceInfo,
      });
      return (granted, true);
    });
    if (changed) {
      await _logConsent(
        userId,
        consent.consentVersion,
        consent.purposes,
        grantedPurpose: purpose,
        askedVersion: firstConsent.consentVersion,
      );
    }
    return consent;
  }

  /// Accepts [consentVersion] and leaves every choice as the server has it, in
  /// a transaction, so a withdrawal made on another device since the question
  /// was shown is kept. A newer version already accepted stays. Null when there
  /// is no consent document; throws when it could not be read or written.
  Future<UserConsent?> acceptVersion(
    String userId, {
    required String consentVersion,
    required String deviceInfo,
  }) async {
    await _validateSelfAccess(userId, 'write');
    final ref = firestore
        .collection(_collectionPath)
        .doc(userId)
        .collection(_consentSubcollection)
        .doc(_currentConsentDoc);
    final now = clock.now();

    final accepted = await runTransactionWithNativeErrors<UserConsent?>(
      firestore,
      (tx) async {
        final doc = await tx.get(ref);
        if (!doc.exists) return null;
        final stored = UserConsent.fromFirestore(doc);
        final version = newerConsentVersion(
          stored.consentVersion,
          consentVersion,
        );
        tx.update(ref, {
          'consentVersion': version,
          'updatedAt': Timestamp.fromDate(now),
          'deviceInfo': deviceInfo,
        });
        return stored.copyWith(
          consentVersion: version,
          updatedAt: now,
          deviceInfo: deviceInfo,
        );
      },
    );
    if (accepted != null) {
      await _logConsent(
        userId,
        accepted.consentVersion,
        accepted.purposes,
        askedVersion: consentVersion,
      );
    }
    return accepted;
  }

  /// Switches the optional purposes off without reading the document first:
  /// taking a consent back must work when the choices cannot be read. The
  /// accepted version is left as it was: a withdrawal accepts no newer text.
  /// [askedVersion] is the app's own version, for the log. False when there is
  /// no consent document, or the write was denied, which the server also answers
  /// for a missing one.
  Future<bool> withdrawOptionalPurposes(
    String userId, {
    required String askedVersion,
    required String deviceInfo,
  }) async {
    await _validateSelfAccess(userId, 'write');
    final purposes = ConsentPurposes.defaults();
    try {
      await firestore
          .collection(_collectionPath)
          .doc(userId)
          .collection(_consentSubcollection)
          .doc(_currentConsentDoc)
          .update({
            'purposes': purposes.toMap(),
            'updatedAt': Timestamp.fromDate(clock.now()),
            'deviceInfo': deviceInfo,
          });
    } on FirebaseException catch (e) {
      // The rule wants `grantedAt` on the stored document, so a missing one is
      // answered with a denial rather than not-found.
      if (e.code == 'not-found' || e.code == 'permission-denied') return false;
      rethrow;
    }
    await _logConsent(userId, null, purposes, askedVersion: askedVersion);
    return true;
  }

  /// Additional audit log for consent changes (GDPR requirement)
  Future<void> _logConsent(
    String userId,
    String? consentVersion,
    ConsentPurposes purposes, {
    ConsentPurpose? grantedPurpose,
    String? askedVersion,
  }) async {
    await _localAuditRepository?.logPermissionCheck(
      userId: userId,
      operation: 'consent_updated',
      resourceType: 'user_consent',
      resourceId: userId,
      granted: true,
      metadata: {
        // Null for a withdrawal, which does not read the stored version.
        'consentVersion': ?consentVersion,
        'purposes': purposes.toMap(),
        // The accepted version can differ from the one whose text was asked, so
        // the row names both.
        if (grantedPurpose != null) 'grantedPurpose': grantedPurpose.name,
        'askedVersion': ?askedVersion,
        'timestamp': clock.now().toUtc().toIso8601String(),
      },
    );
  }

  /// Save or update user consent. A purpose this app does not know, added in a
  /// newer one, keeps its stored answer. [askedVersion] is the app's own
  /// version, for the log.
  /// **Security:** Users can only write their own consent
  /// **Audit:** All consent changes are logged for GDPR compliance
  Future<bool> saveConsent(
    String userId,
    UserConsent consent, {
    required String askedVersion,
  }) async {
    try {
      // Validate permission
      await _validateSelfAccess(userId, 'write');

      // Validate consent belongs to the correct user
      if (consent.userId != userId) {
        AppLogger.error(
          'Consent userId mismatch: expected ${userId.maskedUserId}, got ${consent.userId.maskedUserId}',
        );
        return false;
      }

      await firestore
          .collection(_collectionPath)
          .doc(userId)
          .collection(_consentSubcollection)
          .doc(_currentConsentDoc)
          .set(consent.toFirestore(), SetOptions(merge: true));

      await _logConsent(
        userId,
        consent.consentVersion,
        consent.purposes,
        askedVersion: askedVersion,
      );

      AppLogger.success(
        '✅ Consent saved for user ${userId.maskedUserId} (version: ${consent.consentVersion})',
      );
      return true;
    } catch (e) {
      _rethrowSecurityExceptions(e);
      AppLogger.error('Failed to save consent for ${userId.maskedUserId}: $e');
      return false;
    }
  }

  /// Delete user consent
  /// **GDPR:** This supports Article 17 (Right to Erasure)
  /// **Security:** Users can only delete their own consent
  Future<bool> deleteConsent(String userId) async {
    try {
      // Validate permission
      await _validateSelfAccess(userId, 'delete');

      await firestore
          .collection(_collectionPath)
          .doc(userId)
          .collection(_consentSubcollection)
          .doc(_currentConsentDoc)
          .delete();

      // Audit log for consent deletion
      await _localAuditRepository?.logPermissionCheck(
        userId: userId,
        // `consent_revoked`, NOT a fourth spelling. `CONSENT_OPERATIONS` in
        // functions/src/audit_logs/purge-expired.ts is exhaustive by
        // enumeration: an unlisted `consent_*` operation falls to the 180-day
        // general bucket instead of the 730-day consent one, and the Art. 7(1)
        // trail is purged at six months without a sound.
        //
        // `consent_deleted` reached that state on 2026-06-28 (BUT-1404), when
        // the purge stopped matching by `startsWith('consent_')` and switched
        // to the enumeration, which left the token out. It DID reach
        // production before that: `ProfileDeletionOperations` called this
        // method from BUT-498 (2026-04-27) until BUT-788 (2026-05-22) moved
        // deletion to the Cloud Function cascade. Those rows are still short
        // of the 180-day cutoff, so listing `consent_deleted` as a legacy
        // token saves them rather than recovering a loss; this rename protects
        // future rows. There is no live caller now.
        operation: 'consent_revoked',
        resourceType: 'user_consent',
        resourceId: userId,
        granted: true,
        metadata: {'timestamp': clock.now().toUtc().toIso8601String()},
      );

      AppLogger.success('✅ Consent deleted for user ${userId.maskedUserId}');
      return true;
    } catch (e) {
      _rethrowSecurityExceptions(e);
      AppLogger.error(
        'Failed to delete consent for ${userId.maskedUserId}: $e',
      );
      return false;
    }
  }

  /// Get consent history for a user (for GDPR audit trail)
  /// **Security:** Users can only access their own consent history
  /// **GDPR:** Article 15 (Right of Access)
  Future<List<UserConsent>> getConsentHistory(
    String userId, {
    int limit = 10,
  }) async {
    try {
      // Validate permission
      await _validateSelfAccess(userId, 'read');

      final snapshot = await firestore
          .collection(_collectionPath)
          .doc(userId)
          .collection(_consentSubcollection)
          .orderBy('updatedAt', descending: true)
          .limit(limit)
          .get();

      final history = snapshot.docs
          .map((doc) => UserConsent.fromFirestore(doc))
          .toList();

      AppLogger.info(
        'Retrieved ${history.length} consent history entries for user ${userId.maskedUserId}',
      );
      return history;
    } catch (e) {
      _rethrowSecurityExceptions(e);
      AppLogger.error(
        'Failed to get consent history for ${userId.maskedUserId}: $e',
      );
      return [];
    }
  }

  /// Rethrows security exceptions that must propagate to callers.
  Never? _rethrowSecurityExceptions(Object e) {
    if (e is PermissionDeniedException || e is AuthenticationException) throw e;
    return null;
  }
}
