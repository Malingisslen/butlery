import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/invited_mine_write.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/week_review_repository.dart';

export 'package:butlery/repositories/interfaces/week_review_repository.dart';

/// "Hur gick veckan" (hushållet del 8).
///
/// `firestore.rules` decides who may write: the week's owner on a person's
/// own week; on a household week any member, a teen included, through the
/// branch that may touch only `review`, `cooked`, `revId`, `baseRevId` and
/// `updatedAt`. The checks here are that the writer is signed in and writes
/// only their own cook events and recipes.
class FirebaseWeekReviewRepository
    extends BaseFirebaseRepository<WeeklyMenuPlan>
    implements WeekReviewRepository {
  FirebaseWeekReviewRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  });

  @override
  String get collectionName => FirestoreCollections.weeklyMenuPlans;

  @override
  WeeklyMenuPlan fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      WeeklyMenuPlan.fromMap(doc.id, doc.data() ?? const {});

  @override
  Map<String, dynamic> toFirestore(WeeklyMenuPlan entity) =>
      entity.toFirestore();

  @override
  String getId(WeeklyMenuPlan entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(
    String userId,
    WeeklyMenuPlan entity,
  ) async => false;

  /// [resourceId] is the uid whose cook events are read: one's own only.
  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    WeeklyMenuPlan? entity,
  ) async => resourceId == userId;

  /// [resourceId] is the uid whose events and recipes the write touches.
  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    WeeklyMenuPlan entity,
  ) async => resourceId == userId;

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  DocumentReference<Map<String, dynamic>> _weekRef(WeekReviewTarget week) {
    final householdId = week.householdId;
    if (householdId != null) {
      return firestore
          .collection(FirestoreCollections.households)
          .doc(householdId)
          .collection(FirestoreCollections.householdWeeks)
          .doc(week.weekKey);
    }
    return firestore
        .collection(FirestoreCollections.weeklyMenuPlans)
        .doc('${week.ownerId}_${week.weekKey}');
  }

  CollectionReference<Map<String, dynamic>> _pantry(
    String userId,
    String? householdId,
  ) => householdId != null
      ? firestore
            .collection(FirestoreCollections.households)
            .doc(householdId)
            .collection(FirestoreCollections.householdPantry)
      : firestore
            .collection(FirestoreCollections.users)
            .doc(userId)
            .collection(FirestoreCollections.pantry);

  CollectionReference<Map<String, dynamic>> _events(String userId) => firestore
      .collection(FirestoreCollections.recipeCookEvents)
      .doc(userId)
      .collection(FirestoreCollections.recipeCookEventEntries);

  DocumentReference<Map<String, dynamic>> _recipe(
    String userId,
    String recipeId,
  ) => firestore
      .collection(FirestoreCollections.users)
      .doc(userId)
      .collection(FirestoreCollections.recipes)
      .doc(recipeId);

  /// Who writes: the signed-in user, refused unless [userId].
  String _writer(String userId, String operation) {
    final uid = currentUserId;
    if (uid == null || uid != userId) {
      logPermissionCheck(
        userId: uid ?? 'anonymous',
        resource: 'week_review/$userId',
        operation: operation,
        granted: false,
        auditRepository: auditRepository,
      );
      throw PermissionDeniedException(
        'Week review $operation denied',
        resource: 'week_review',
        operation: operation,
      );
    }
    return uid;
  }

  /// The week's new revision, built on the stored one.
  Map<String, Object> _revision(WeekReviewTarget week) => {
    'revId': const Uuid().v4(),
    'baseRevId': week.storedRevId ?? FieldValue.delete(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  @override
  Future<WeeklyMenuPlan?> readWeekFromServer({
    required String? householdId,
    required String ownerId,
    required String weekKey,
  }) async {
    final ref = _weekRef(
      WeekReviewTarget(
        householdId: householdId,
        ownerId: ownerId,
        weekKey: weekKey,
        storedRevId: null,
      ),
    );
    final snap = await ref.get(const GetOptions(source: Source.server));
    final data = snap.data();
    if (!snap.exists || data == null) return null;
    final id = householdId != null ? '${householdId}_$weekKey' : snap.id;
    return WeeklyMenuPlan.fromMap(id, data);
  }

  @override
  Future<List<({String recipeId, DateTime cookedAt})>> cookEventsBetween(
    String userId,
    DateTime from,
    DateTime to,
  ) async {
    _writer(userId, 'read');
    final snap = await _events(userId)
        .where('cookedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .where('cookedAt', isLessThan: Timestamp.fromDate(to))
        .get();
    return [
      for (final doc in snap.docs)
        if (doc.data()['recipeId'] is String &&
            doc.data()['cookedAt'] is Timestamp)
          (
            recipeId: doc.data()['recipeId'] as String,
            cookedAt: (doc.data()['cookedAt'] as Timestamp).toDate(),
          ),
    ];
  }

  @override
  Future<void> settle({
    required String userId,
    required WeekReviewTarget week,
    required bool auto,
    required String? pantryHouseholdId,
    required List<WeekReviewPantryTake> takes,
    required List<WeekReviewCook> cooks,
    List<String> marks = const [],
    required void Function(Object error) onLateRefusal,
  }) async {
    final uid = _writer(userId, 'update');
    final batch = firestore.batch();
    batch.update(_weekRef(week), {
      'review': {'at': FieldValue.serverTimestamp(), 'auto': auto},
      if (week.householdId != null)
        for (final id in marks)
          FieldPath(['cooked', id]): FieldValue.serverTimestamp(),
      ..._revision(week),
    });
    final pantry = _pantry(uid, pantryHouseholdId);
    for (final take in takes) {
      final ref = pantry.doc(take.itemId);
      if (take.emptiesRow) {
        batch.delete(ref);
      } else {
        batch.update(ref, {
          'quantity': FieldValue.increment(-take.amount),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': uid,
        });
      }
    }
    for (final cook in cooks.take(kMaxWeekReviewCooks)) {
      batch.set(_events(uid).doc(cook.eventId), {
        'recipeId': cook.recipeId,
        'cookedAt': Timestamp.fromDate(cook.cookedAt),
      });
      if (!cook.bumpsRecipe) continue;
      final before = cook.previousLastCookedAt;
      final isLatest = before == null || cook.cookedAt.isAfter(before);
      final copyId = cook.invitedCopyId;
      if (copyId != null) {
        batch.update(
          InvitedMineWrite.copyOf(firestore, uid, copyId),
          InvitedMineWrite.cooked(
            lastCookedAt: isLatest ? cook.cookedAt : null,
          ),
        );
        continue;
      }
      batch.update(_recipe(uid, cook.recipeId), {
        'core.cookCount': FieldValue.increment(1),
        if (isLatest) 'core.lastCookedAt': Timestamp.fromDate(cook.cookedAt),
        'core.updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await awaitOrLeaveQueued(
      batch.commit(),
      what: 'week review ${week.weekKey}',
      onLateRefusal: (e, _) => onLateRefusal(e),
    );
  }

  @override
  Future<void> undo({
    required String userId,
    required WeekReviewTarget week,
    required String? pantryHouseholdId,
    required List<WeekReviewPantryTake> takes,
    required List<String> eventIds,
    required List<WeekReviewUnbump> unbumps,
    List<String> marks = const [],
  }) async {
    final uid = _writer(userId, 'update');
    final countedCopies = await _countedCopies(uid, unbumps);
    final batch = firestore.batch();
    batch.update(_weekRef(week), {
      'review.undone': true,
      if (week.householdId != null)
        for (final id in marks) FieldPath(['cooked', id]): FieldValue.delete(),
      ..._revision(week),
    });
    final pantry = _pantry(uid, pantryHouseholdId);
    for (final take in takes) {
      // A merge with an increment puts the amount back on the row, and makes
      // the row again with that amount if it is gone (K5).
      batch.set(pantry.doc(take.itemId), {
        for (final e in take.row.entries)
          if (e.value != null && _restorable.contains(e.key)) e.key: e.value!,
        if (take.emptiesRow)
          for (final date in _restorableDates)
            if (take.row['${date}Ms'] case final int ms)
              date: Timestamp.fromMillisecondsSinceEpoch(ms),
        'quantity': FieldValue.increment(take.amount),
        'updatedAt': FieldValue.serverTimestamp(),
        'updatedBy': uid,
      }, SetOptions(merge: true));
    }
    final unbumped = {for (final u in unbumps) u.eventId};
    for (final id in eventIds) {
      if (!unbumped.contains(id)) batch.delete(_events(uid).doc(id));
    }
    for (final u in unbumps) {
      batch.delete(_events(uid).doc(u.eventId));
      final restored = u.lastCookedAt;
      final copyId = u.invitedCopyId;
      if (copyId != null) {
        if (countedCopies.contains(copyId)) {
          batch.update(
            InvitedMineWrite.copyOf(firestore, uid, copyId),
            InvitedMineWrite.uncooked(lastCookedAt: restored),
          );
        }
        continue;
      }
      batch.update(_recipe(uid, u.recipeId), {
        'core.cookCount': FieldValue.increment(-1),
        'core.lastCookedAt': restored == null
            ? FieldValue.delete()
            : Timestamp.fromDate(restored),
        'core.updatedAt': FieldValue.serverTimestamp(),
        'core.undoneCookEventId': u.eventId,
      });
    }
    await batch.commit();
  }

  /// The invited copies in [unbumps] that still have a count to lower. An
  /// invitation can end at any time, and the server refuses the whole batch
  /// for one copy that is gone.
  Future<Set<String>> _countedCopies(
    String uid,
    List<WeekReviewUnbump> unbumps,
  ) async {
    final counted = <String>{};
    for (final copyId in unbumps.map((u) => u.invitedCopyId).nonNulls) {
      final copy = await InvitedMineWrite.copyOf(firestore, uid, copyId).get();
      final mine = copy.data()?['mine'];
      final count = mine is Map ? mine['cookCount'] : null;
      if (count is int && count >= 1) counted.add(copyId);
    }
    return counted;
  }

  /// The row fields Ångra writes back: what names and places the row, never
  /// its note or history, which a member may have changed since. Its dates come
  /// back only on a row the settling emptied ([_restorableDates]).
  static const Set<String> _restorable = {
    'ingredientId',
    'ingredientName',
    'unit',
    'location',
    'isStaple',
  };

  /// Kept in the take as milliseconds under `<field>Ms`: without them the row
  /// would come back with an unknown age (BUT-2491).
  static const Set<String> _restorableDates = {'addedAt', 'expiryDate'};

  @override
  Future<void> setCookedMark({
    required WeekReviewTarget week,
    required String entryId,
    required bool cooked,
  }) async {
    if (week.householdId == null) {
      throw ArgumentError('A cooked mark is for a household week only');
    }
    if (currentUserId == null) {
      logPermissionCheck(
        userId: 'anonymous',
        resource: 'week_review/cooked',
        operation: 'update',
        granted: false,
        auditRepository: auditRepository,
      );
      throw PermissionDeniedException(
        'Cooked mark denied',
        resource: 'week_review',
        operation: 'update',
      );
    }
    await awaitOrLeaveQueued(
      _weekRef(week).update({
        FieldPath(['cooked', entryId]): cooked
            ? FieldValue.serverTimestamp()
            : FieldValue.delete(),
        ..._revision(week),
      }),
      what: 'cooked mark ${week.weekKey}',
    );
  }
}

/// At most one cook per dinner day: an Ångra deletes each with a recipe
/// write the rules check against that event, and nine passed the K4
/// measurement while ten did not.
const int kMaxWeekReviewCooks = 7;
