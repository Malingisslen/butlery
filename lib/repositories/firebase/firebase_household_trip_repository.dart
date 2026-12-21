import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/models/family/household_trip.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/interfaces/household_trip_repository.dart';

export 'package:butlery/repositories/interfaces/household_trip_repository.dart'
    show HouseholdTripOfflineException;

/// `households/{hid}/household_away/{uid}` (hushållet del 5b). Every member
/// reads; only the person writes and deletes their own, a teen included.
/// `firestore.rules` decides that and the date bounds; the checks here are
/// membership, that the document is the caller's own, and the length and
/// order of the days, so a bad trip is refused before it is sent.
class FirebaseHouseholdTripRepository
    extends BaseFirebaseRepository<HouseholdTrip>
    implements HouseholdTripRepository {
  FirebaseHouseholdTripRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  });

  static const Set<String> _offlineCodes = {'unavailable', 'deadline-exceeded'};

  @override
  String get collectionName => FirestoreCollections.householdAway;

  CollectionReference<Map<String, dynamic>> _trips(String householdId) =>
      firestore
          .collection(FirestoreCollections.households)
          .doc(householdId)
          .collection(FirestoreCollections.householdAway);

  @override
  HouseholdTrip fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      HouseholdTrip.fromFirestore(doc.id, doc.data() ?? const {});

  @override
  Map<String, dynamic> toFirestore(HouseholdTrip entity) =>
      entity.toFirestore();

  @override
  String getId(HouseholdTrip entity) => entity.uid;

  /// Whether [userId] is a member of [householdId], from the household
  /// document, cache first: the screen that offers trips has read it, and
  /// the rules refuse a member who has left anyway.
  Future<bool> _isMember(String userId, String householdId) async {
    if (householdId.isEmpty || householdId.contains('/')) return false;
    try {
      final snap = await getDocCacheFirst(
        firestore.collection(FirestoreCollections.households).doc(householdId),
      );
      final members = snap.data()?['memberUserIds'];
      return members is List && members.contains(userId);
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  /// Only one's own trip, in a length and order the rules accept.
  @override
  Future<bool> validateCreatePermission(
    String userId,
    HouseholdTrip entity,
  ) async =>
      entity.uid == userId &&
      HouseholdTrip.isValidRange(entity.from, entity.to);

  /// [resourceId] is the household id: every member reads its trips.
  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    HouseholdTrip? entity,
  ) async => _isMember(userId, resourceId);

  /// [resourceId] is the document id, which is the traveller's uid.
  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    HouseholdTrip entity,
  ) async =>
      resourceId == userId && await validateCreatePermission(userId, entity);

  /// [resourceId] is the document id: nobody deletes another member's trip.
  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => resourceId == userId;

  Never _refuse(String actorId, String householdId, String operation) {
    logPermissionCheck(
      userId: actorId,
      resource: 'households/$householdId/$collectionName',
      operation: operation,
      granted: false,
      auditRepository: auditRepository,
    );
    throw PermissionDeniedException(
      'Household trip $operation denied',
      resource: collectionName,
      operation: operation,
    );
  }

  /// Runs [op], turning Firestore's offline answers into
  /// [HouseholdTripOfflineException] and noting a refusal by the server.
  Future<T> _online<T>(
    String actorId,
    String householdId,
    String operation,
    Future<T> Function() op,
  ) async {
    try {
      return await op();
    } on FirebaseException catch (e) {
      if (_offlineCodes.contains(e.code)) {
        throw const HouseholdTripOfflineException();
      }
      if (e.code == 'permission-denied') {
        logPermissionCheck(
          userId: actorId,
          resource: 'households/$householdId/$collectionName',
          operation: operation,
          granted: false,
          details: 'refused by the server',
          auditRepository: auditRepository,
        );
      }
      rethrow;
    }
  }

  @override
  Future<List<HouseholdTrip>> readTrips(String householdId) async {
    final actorId = requireCurrentUserId();
    if (!await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, 'readTrips');
    }
    // From the server only: a cached trip may have been cancelled or cut
    // short, and counting it would leave the traveller out of the allergen
    // check on a day they are home.
    final QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await _trips(
        householdId,
      ).get(const GetOptions(source: Source.server));
    } on FirebaseException catch (e) {
      // A member who has left, with the household still in the cache.
      if (e.code == 'permission-denied') {
        _refuse(actorId, householdId, 'readTrips');
      }
      rethrow;
    }
    final today = clock.now();
    final trips = <HouseholdTrip>[];
    for (final doc in snap.docs) {
      try {
        final trip = fromFirestore(doc);
        if (!trip.endedBefore(today)) trips.add(trip);
      } on FormatException catch (e) {
        AppLogger.warning('Household trip ${doc.id.maskedUserId} skipped: $e');
      }
    }
    return trips;
  }

  @override
  Future<void> saveOwnTrip(
    String householdId,
    DateTime from,
    DateTime to,
  ) async {
    final actorId = requireCurrentUserId();
    final trip = HouseholdTrip(uid: actorId, from: from, to: to);
    if (!HouseholdTrip.isValidRange(trip.from, trip.to)) {
      throw ArgumentError.value(
        '${HouseholdTrip.formatDay(trip.from)}–'
            '${HouseholdTrip.formatDay(trip.to)}',
        'to',
        'must be on or after from and at most ${HouseholdTrip.maxDays} days',
      );
    }
    if (!await validateUpdatePermission(actorId, trip.uid, trip) ||
        !await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, 'saveOwnTrip');
    }
    final ref = _trips(householdId).doc(actorId);
    await _online(actorId, householdId, 'saveOwnTrip', () {
      return runTransactionWithNativeErrors<void>(firestore, (tx) async {
        tx.set(ref, toFirestore(trip));
      });
    });
  }

  @override
  Future<void> deleteOwnTrip(String householdId) async {
    final actorId = requireCurrentUserId();
    if (!await validateDeletePermission(actorId, actorId) ||
        !await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, 'deleteOwnTrip');
    }
    final ref = _trips(householdId).doc(actorId);
    await _online(actorId, householdId, 'deleteOwnTrip', () {
      return runTransactionWithNativeErrors<void>(firestore, (tx) async {
        tx.delete(ref);
      });
    });
  }
}
