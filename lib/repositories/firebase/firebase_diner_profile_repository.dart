import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:clock/clock.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/models/audit_log.dart';
import 'package:butlery/core/extensions/iterable_extensions.dart';
import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/diner_profile.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/interfaces/diner_profile_repository.dart';
import 'package:butlery/repositories/interfaces/household_repository.dart';

/// Firestore implementation of [DinerProfileRepository].
///
/// Top-level `diner_profiles` collection. Access is gated by household
/// membership (delegated to [HouseholdRepository.isMember]). Persistence
/// (create/update) additionally enforces the GDPR consent invariants at the
/// data boundary, so no code path can store a minor's profile without guardian
/// consent or allergen (Art. 9) data without explicit allergen consent —
/// defense-in-depth beneath the service/UI consent flow. Firestore rules are
/// the authoritative isolation layer.
class FirebaseDinerProfileRepository
    extends BaseFirebaseRepository<DinerProfile>
    implements DinerProfileRepository {
  final HouseholdRepository _householdRepository;

  FirebaseDinerProfileRepository({
    required HouseholdRepository householdRepository,
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
  }) : _householdRepository = householdRepository;

  @override
  String get collectionName => FirestoreCollections.dinerProfiles;

  @override
  DinerProfile fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      DinerProfile.fromMap(doc.id, doc.data()!);

  @override
  Map<String, dynamic> toFirestore(DinerProfile entity) => entity.toFirestore();

  @override
  String getId(DinerProfile entity) => entity.id;

  /// GDPR consent invariants enforced before any persistence. Throws
  /// [SecurityViolationException] so a non-compliant write can never land.
  void _assertConsentCompliant(DinerProfile profile) {
    if (profile.isMinor && profile.guardianConsent == null) {
      throw SecurityViolationException(
        'A minor diner profile requires guardian consent',
        details: 'ageBand=${profile.ageBand.name}',
      );
    }
    final consent = profile.guardianConsent;
    if (profile.isMinor &&
        consent != null &&
        (consent.byUid.trim().isEmpty ||
            !const {
              '1.0',
              'v1',
              DinerProfile.currentConsentVersion,
            }.contains(consent.consentVersion) ||
            consent.at.millisecondsSinceEpoch <= 0 ||
            consent.at.isAfter(clock.now().add(const Duration(minutes: 5))))) {
      throw SecurityViolationException('Invalid guardian consent record');
    }
    // Nobody can consent for another adult (BUT-2724). Null, not merely empty:
    // an empty map reads back as the default allergens.
    if (!profile.isMinor && profile.allergenPreferences != null) {
      throw SecurityViolationException(
        'An adult diner profile cannot hold allergen data (GDPR Art. 9)',
        details: 'profile=${profile.id}',
      );
    }
    final hasAllergenData =
        profile.allergenPreferences?.hasAnyPreferences ?? false;
    if (hasAllergenData && !profile.hasAllergenConsent) {
      throw SecurityViolationException(
        'Storing diner allergen data requires explicit guardian allergen '
        'consent (GDPR Art. 9)',
        details: 'profile=${profile.id}',
      );
    }
  }

  /// Write the evidence with the profile. A failed operation cannot leave
  /// a grant behind or silently drop a withdrawal. The receipt includes
  /// which consent was given, never the child's name or the actual choices.
  Map<String, dynamic> _receipt(
    String userId,
    String id,
    GuardianConsent consent, {
    required bool granted,
    required bool scopeOnly,
  }) => AuditLog(
    id: '',
    userId: userId,
    operation: granted ? 'consent_granted' : 'consent_revoked',
    resourceType: 'diner_profile',
    resourceId: id,
    granted: true,
    timestamp: clock.now(),
    metadata: {
      'consentVersion': consent.consentVersion,
      'givenAt': consent.at.toUtc().toIso8601String(),
      'scope': scopeOnly ? 'allergens' : 'profile',
      'includesAllergenConsent': consent.includesAllergenConsent,
    },
  ).toFirestore();

  @override
  Future<DinerProfile> create(DinerProfile entity) async {
    await createBatch([entity]);
    return entity;
  }

  @override
  Future<void> createBatch(List<DinerProfile> entities) async {
    final uid = requireCurrentUserId();
    for (final entity in entities) {
      _assertConsentCompliant(entity);
      final allowed = await validateCreatePermission(uid, entity);
      _check(uid, entity.id, 'create', allowed);
      if (entity.isMinor && entity.guardianConsent?.byUid != uid) {
        throw SecurityViolationException('Only the guardian can give consent');
      }
    }
    // At most two writes per profile. Validate all members before committing.
    for (final chunk in entities.chunked(225)) {
      final batch = firestore.batch();
      for (final entity in chunk) {
        batch.set(collection.doc(entity.id), toFirestoreForCreate(entity));
        final consent = entity.guardianConsent;
        if (entity.isMinor && consent != null) {
          batch.set(
            firestore.collection(FirestoreCollections.auditLogs).doc(),
            _receipt(uid, entity.id, consent, granted: true, scopeOnly: false),
          );
        }
      }
      await batch.commit();
    }
  }

  void _check(String uid, String id, String operation, bool allowed) {
    logPermissionCheck(
      userId: uid,
      resource: '$collectionName/$id',
      operation: operation,
      granted: allowed,
      auditRepository: auditRepository,
    );
    if (!allowed) {
      throw PermissionDeniedException('Cannot $operation diner profile');
    }
  }

  @override
  Future<void> update(DinerProfile entity) async {
    _assertConsentCompliant(entity);
    await _replace(entity.id, entity);
  }

  @override
  Future<void> delete(String id) => _replace(id, null);

  /// Read and replace together so retries see the actual prior scope.
  /// A full overwrite erases fields omitted after withdrawal.
  Future<void> _replace(String id, DinerProfile? next) async {
    final uid = requireCurrentUserId();
    final ref = collection.doc(id);
    await runTransactionWithNativeErrors<void>(firestore, (transaction) async {
      final snapshot = await transaction.get(ref);
      final stored = snapshot.exists ? fromFirestore(snapshot) : null;
      final allowed =
          stored != null &&
          (next == null || stored.householdId == next.householdId) &&
          await _householdRepository.isMember(stored.householdId, uid);
      _check(uid, id, next == null ? 'delete' : 'update', allowed);
      final before = stored?.isMinor == true ? stored?.guardianConsent : null;
      final after = next?.isMinor == true ? next?.guardianConsent : null;

      void record(
        GuardianConsent consent, {
        required bool grant,
        bool scopeOnly = false,
      }) {
        if (grant && consent.byUid != uid) {
          throw SecurityViolationException(
            'Only the guardian can give consent',
          );
        }
        transaction.set(
          firestore.collection(FirestoreCollections.auditLogs).doc(),
          _receipt(uid, id, consent, granted: grant, scopeOnly: scopeOnly),
        );
      }

      if (before != after) {
        if (before != null &&
            after != null &&
            before.byUid == after.byUid &&
            before.consentVersion == after.consentVersion &&
            before.at.isAtSameMomentAs(after.at)) {
          if (before.includesAllergenConsent != after.includesAllergenConsent) {
            record(
              after,
              grant: after.includesAllergenConsent,
              scopeOnly: true,
            );
          }
        } else {
          if (before != null) record(before, grant: false);
          if (after != null) record(after, grant: true);
        }
      }
      if (next == null) {
        transaction.delete(ref);
      } else {
        transaction.set(ref, toFirestore(next));
      }
    });
  }

  @override
  Future<bool> validateCreatePermission(
    String userId,
    DinerProfile entity,
  ) async {
    return _householdRepository.isMember(entity.householdId, userId);
  }

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    DinerProfile? entity,
  ) async {
    if (entity == null) return true; // delegated to Firestore rules
    return _householdRepository.isMember(entity.householdId, userId);
  }

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    DinerProfile entity,
  ) async {
    // Check the STORED household, not the submitted payload, and forbid
    // re-parenting — otherwise a member of household B could hijack a child's
    // profile out of household A by re-tagging its householdId.
    final doc = await collection.doc(resourceId).get();
    if (!doc.exists) return false;
    final stored = fromFirestore(doc);
    if (entity.householdId != stored.householdId) return false;
    return _householdRepository.isMember(stored.householdId, userId);
  }

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async {
    final doc = await collection.doc(resourceId).get();
    if (!doc.exists) return false;
    final profile = fromFirestore(doc);
    return _householdRepository.isMember(profile.householdId, userId);
  }

  @override
  Future<List<DinerProfile>> getByHousehold(String householdId) async {
    final userId = requireCurrentUserId();
    if (!await _householdRepository.isMember(householdId, userId)) {
      AppLogger.warning(
        'getByHousehold denied: ${userId.maskedUserId} is not a member of '
        'the requested household',
      );
      return [];
    }
    final snap = await collection
        .where('householdId', isEqualTo: householdId)
        .get();
    return snap.docs.map(fromFirestore).toList();
  }
}
