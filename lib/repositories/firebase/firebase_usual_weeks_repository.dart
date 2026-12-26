import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/menu/usual_weeks.dart';
import 'package:butlery/models/menu/usual_weeks_serialization.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/usual_weeks_repository.dart';

/// `households/{hid}.usualWeeks` and
/// `users/{uid}/settings/preferences.usualWeeks`. The checks here are
/// membership and whose settings; `firestore.rules` decides who is adult and
/// refuses a save built on an old copy.
class FirebaseUsualWeeksRepository extends BaseFirebaseRepository<Household>
    implements UsualWeeksRepository {
  FirebaseUsualWeeksRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  });

  static const String _resource = 'usualWeeks';

  @override
  String get collectionName => FirestoreCollections.households;

  @override
  Household fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      Household.fromMap(doc.id, doc.data() ?? const {});

  @override
  Map<String, dynamic> toFirestore(Household entity) => entity.toFirestore();

  @override
  String getId(Household entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(
    String userId,
    Household entity,
  ) async => false;

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Household? entity,
  ) async => false;

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Household entity,
  ) async => entity.isMember(userId);

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  DocumentReference<Map<String, dynamic>> _settingsOf(String userId) =>
      firestore
          .collection(FirestoreCollections.users)
          .doc(userId)
          .collection(FirestoreCollections.userSettings)
          .doc('preferences');

  @override
  Future<void> saveForHousehold(
    Household household,
    UsualWeeks usual, {
    required int epoch,
  }) async {
    await _requireMember(household);
    await _send(
      collection.doc(household.id).update({
        UsualWeeks.field: usualWeeksToFirestore(usual, epoch: epoch),
        'updatedAt': FieldValue.serverTimestamp(),
      }),
    );
  }

  @override
  Future<void> saveForAccount(
    String userId,
    UsualWeeks usual, {
    required int epoch,
    void Function()? onLateRefusal,
  }) async {
    _requireOwn(userId);
    await _send(
      _settingsOf(userId).set(_ownFields(usual, epoch), _ownOptions),
      onLateRefusal: onLateRefusal,
    );
  }

  static Map<String, dynamic> _ownFields(UsualWeeks usual, int epoch) => {
    UsualWeeks.field: usualWeeksToFirestore(usual, epoch: epoch),
  };

  // `mergeFields`, not `merge`: a deep merge would keep removed picks.
  static final SetOptions _ownOptions = SetOptions(
    mergeFields: [UsualWeeks.field],
  );

  @override
  Future<void> endSharing(
    Household household, {
    required String userId,
    required UsualWeeks? kept,
    required int epoch,
    void Function()? onLateRefusal,
  }) async {
    _requireOwn(userId);
    await _requireMember(household);
    final batch = firestore.batch()
      ..update(collection.doc(household.id), {
        UsualWeeks.field: FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    if (kept != null) {
      batch.set(_settingsOf(userId), _ownFields(kept, epoch), _ownOptions);
    }
    await _send(batch.commit(), onLateRefusal: onLateRefusal);
  }

  @override
  Future<void> savePicksForHousehold(
    Household household, {
    required UsualWeeks before,
    required UsualWeeks after,
  }) async {
    await _requireMember(household);
    await _send(
      collection.doc(household.id).update({
        ..._pickChanges(before, after),
        FieldPath(const ['updatedAt']): FieldValue.serverTimestamp(),
      }),
    );
  }

  @override
  Future<void> savePicksForAccount(
    String userId, {
    required UsualWeeks before,
    required UsualWeeks after,
    void Function()? onLateRefusal,
  }) async {
    _requireOwn(userId);
    await _send(
      _settingsOf(userId).update(_pickChanges(before, after)),
      onLateRefusal: onLateRefusal,
    );
  }

  static Map<Object, Object?> _pickChanges(
    UsualWeeks before,
    UsualWeeks after,
  ) => {
    for (final week in {...before.picks.keys, ...after.picks.keys})
      if (before.picks[week] != after.picks[week])
        FieldPath([UsualWeeks.field, UsualWeeksFields.picks, week]):
            after.picks[week] ?? FieldValue.delete(),
    if (before.current != after.current)
      FieldPath(const [UsualWeeks.field, UsualWeeksFields.current]):
          after.current ?? FieldValue.delete(),
  };

  Future<void> _requireMember(Household household) async {
    final userId = requireCurrentUserId();
    if (await validateUpdatePermission(userId, household.id, household)) return;
    _refuse(userId, 'not a member');
  }

  void _requireOwn(String userId) {
    final callerId = requireCurrentUserId();
    if (callerId != userId) _refuse(callerId, 'another account');
  }

  Never _refuse(String userId, String why) {
    _logRefusal(userId, why);
    throw const UsualWeeksException(UsualWeeksFailure.refused);
  }

  void _logRefusal(String userId, String why) => logPermissionCheck(
    userId: userId,
    resource: _resource,
    operation: 'update',
    granted: false,
    details: why,
    auditRepository: auditRepository,
  );

  Future<void> _send(
    Future<void> write, {
    void Function()? onLateRefusal,
  }) async {
    final userId = requireCurrentUserId();
    try {
      await awaitOrLeaveQueued(
        write,
        what: _resource,
        onLateRefusal: (e, _) {
          // Only the code: the error's text can carry the document's path.
          final code = e is FirebaseException ? e.code : '${e.runtimeType}';
          AppLogger.error('Usual weeks refused when sent: $code');
          if (code == 'permission-denied') {
            _logRefusal(userId, 'refused by the server');
          }
          onLateRefusal?.call();
        },
      );
    } on FirebaseException catch (e) {
      // `not-found`: the household is gone, or the settings were never saved.
      if (e.code == 'permission-denied' || e.code == 'not-found') {
        _refuse(userId, 'refused by the server');
      }
      AppLogger.error('Usual weeks not saved: ${e.code}');
      throw const UsualWeeksException(UsualWeeksFailure.unknown);
    }
    logPermissionCheck(
      userId: userId,
      resource: _resource,
      operation: 'update',
      granted: true,
      auditRepository: auditRepository,
    );
  }
}
