import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/menu/box_swaps.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/household_meal_box_writes.dart';
import 'package:butlery/repositories/firebase/meal_box_tidy.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/meal_box_repository.dart';

/// `users/{uid}/meal_boxes/{id}`. Ownership is structural (the user's own
/// subcollection, owner-only in `firestore.rules`), as for the pantry. The
/// [FirebaseMealBoxRepository.household] form reads and writes
/// `households/{hid}/household_meal_boxes` instead, with the writer in
/// `updatedBy` on every write (BUT-2561).
///
/// Writes wait for the server at most [queuedWritePatience] and are otherwise
/// left in Firestore's queue, as the pantry's are (BUT-2288), so the fridge
/// list works without a connection.
class FirebaseMealBoxRepository extends BaseFirebaseRepository<MealBox>
    with UserScopedFirebaseRepository<MealBox>
    implements MealBoxRepository {
  FirebaseMealBoxRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  }) : _householdId = null;

  /// The boxes of household [householdId], the same shape plus `updatedBy`.
  /// A refusal by the server is noted as an audit row (refusals only).
  FirebaseMealBoxRepository.household(
    String householdId, {
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  }) : _householdId = householdId;

  /// Set for a household's boxes; null for the person's own.
  final String? _householdId;

  static const int defaultListLimit = 200;

  /// What a household's list reads, at most; the merge refuses past it.
  static const int householdListLimit = 300;

  @override
  CollectionReference<Map<String, dynamic>> getCollectionRef() {
    final householdId = _householdId;
    if (householdId == null) return super.getCollectionRef();
    return firestore
        .collection(FirestoreCollections.households)
        .doc(householdId)
        .collection(FirestoreCollections.householdMealBoxes);
  }

  /// The writer's stamp on a household write; nothing on an own box.
  Map<String, Object> _stamp() => _householdId == null
      ? const {}
      : HouseholdMealBoxWrites.stamp(requireCurrentUserId());

  /// Runs a write, noting a household write the server refused as an audit
  /// row.
  Future<T> _noting<T>(String operation, Future<T> Function() write) async {
    try {
      return await write();
    } on FirebaseException catch (e) {
      final householdId = _householdId;
      if (householdId != null && e.code == 'permission-denied') {
        logPermissionCheck(
          userId: currentUserId.orEmpty(),
          resource:
              '${FirestoreCollections.households}/$householdId/$collectionName',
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
  String get collectionName => _householdId == null
      ? FirestoreCollections.mealBoxes
      : FirestoreCollections.householdMealBoxes;

  @override
  MealBox fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      MealBox.fromMap(doc.id, doc.data() ?? const {});

  @override
  Map<String, dynamic> toFirestore(MealBox entity) => {
    if (entity.recipeId != null) 'recipeId': entity.recipeId,
    'recipeTitle': MealBox.clampTitle(entity.recipeTitle),
    'location': entity.location.name,
    'storedOn': Timestamp.fromDate(entity.storedOn),
    'count': entity.count.clamp(0, MealBox.maxCount),
    if (entity.swaps.isNotEmpty) 'swaps': BoxSwaps.toList(entity.swaps),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  @override
  String getId(MealBox entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(String userId, MealBox entity) async =>
      true;

  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    MealBox? entity,
  ) async => true;

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    MealBox entity,
  ) async => true;

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => true;

  @override
  Future<List<MealBox>> list({int limit = defaultListLimit}) async {
    final cap = _householdId == null
        ? limit
        : math.max(limit, householdListLimit);
    final snapshot = await getCollectionRef().limit(cap).get();
    return snapshot.docs.map(fromFirestore).toList();
  }

  /// How many boxes there are, as one aggregate read.
  Future<int> countAll() async {
    final snapshot = await getCollectionRef().count().get();
    return snapshot.count ?? 0;
  }

  @override
  Future<String> add(MealBox box) async {
    final ref = getCollectionRef().doc();
    await _noting(
      'add',
      () => awaitOrLeaveQueued(
        ref.set({...toFirestore(box), ..._stamp()}),
        what: 'meal box add ${ref.id}',
      ),
    );
    return ref.id;
  }

  @override
  Future<void> setCount(String id, int count) => _noting(
    'setCount',
    () => awaitOrLeaveQueued(
      getCollectionRef().doc(_checked(id)).update({
        'count': count.clamp(0, MealBox.maxCount),
        'updatedAt': FieldValue.serverTimestamp(),
        ..._stamp(),
      }),
      what: 'meal box count $id',
    ),
  );

  @override
  Future<void> adjustCount(String id, int delta) => _noting(
    'adjustCount',
    () => awaitOrLeaveQueued(
      getCollectionRef().doc(_checked(id)).update({
        'count': FieldValue.increment(delta),
        'updatedAt': FieldValue.serverTimestamp(),
        ..._stamp(),
      }),
      what: 'meal box step $id',
    ),
  );

  @override
  Future<void> foldTakes(MealBox box, Iterable<String> eatenKeys) {
    final keys = eatenKeys.where(box.takes.containsKey).toList();
    if (keys.isEmpty) return Future.value();
    final eaten = keys.fold(0, (total, k) => total + box.takes[k]!);
    return _noting(
      'foldTakes',
      () => awaitOrLeaveQueued(
        getCollectionRef().doc(_checked(box.id)).update({
          'count': math.max(0, box.count - eaten),
          for (final k in keys) FieldPath(['takes', k]): FieldValue.delete(),
          // A tidy never moves a household box's `updatedAt`.
          if (_householdId == null) 'updatedAt': FieldValue.serverTimestamp(),
          ..._stamp(),
        }),
        what: 'meal box fold ${box.id}',
      ),
    );
  }

  @override
  Future<MealBox?> tidy(
    MealBox box, {
    required DateTime today,
    required Duration emptyGrace,
  }) async {
    if (_householdId != null) {
      return _noting(
        'tidy',
        () => HouseholdMealBoxWrites.tidy(
          firestore,
          getCollectionRef().doc(_checked(box.id)),
          writerId: requireCurrentUserId(),
          box: box,
          today: today,
          grace: emptyGrace,
        ),
      );
    }
    final plan = MealBoxTidyPlan.of(
      box,
      today: today,
      grace: emptyGrace,
      foldedUpdatedAt: today,
    );
    if (plan.eatenKeys.isNotEmpty) await foldTakes(box, plan.eatenKeys);
    if (plan.delete) {
      await delete(box.id);
      return null;
    }
    return plan.result;
  }

  @override
  Future<void> delete(String id) => _noting(
    'delete',
    () => awaitOrLeaveQueued(
      getCollectionRef().doc(_checked(id)).delete(),
      what: 'meal box delete $id',
    ),
  );

  @override
  Future<void> restore(MealBox box) {
    final ref = getCollectionRef().doc(_checked(box.id));
    if (_householdId != null) {
      return _noting(
        'restore',
        () => HouseholdMealBoxWrites.restore(
          firestore,
          ref,
          writerId: requireCurrentUserId(),
          data: restoreWriteMap(box),
        ),
      );
    }
    return awaitOrLeaveQueued(
      ref.set(restoreWriteMap(box)),
      what: 'meal box restore ${box.id}',
    );
  }

  @override
  Future<void> setStoredOn(String id, DateTime storedOn) => _noting(
    'setStoredOn',
    () => awaitOrLeaveQueued(
      getCollectionRef().doc(_checked(id)).update({
        'storedOn': Timestamp.fromDate(storedOn),
        'updatedAt': FieldValue.serverTimestamp(),
        ..._stamp(),
      }),
      what: 'meal box date $id',
    ),
  );

  @override
  Future<String> move(
    MealBox box,
    MealBoxLocation to,
    DateTime storedOn,
  ) async {
    final source = getCollectionRef().doc(_checked(box.id));
    final target = getCollectionRef().doc();
    final batch = firestore.batch()
      ..set(target, {
        ...toFirestore(
          box.copyWith(
            id: target.id,
            location: to,
            storedOn: storedOn,
            count: box.remaining,
            takes: const {},
          ),
        ),
        ..._stamp(),
      });
    if (box.takes.isEmpty) {
      batch.delete(source);
    } else {
      batch.update(source, {
        'count': box.taken.clamp(0, MealBox.maxCount),
        'updatedAt': FieldValue.serverTimestamp(),
        ..._stamp(),
      });
    }
    await _noting(
      'move',
      () => awaitOrLeaveQueued(
        batch.commit(),
        what: 'meal box move ${box.id} -> ${target.id}',
      ),
    );
    return target.id;
  }

  @override
  Future<void> undoMove(MealBox original, String movedId) {
    final movedRef = getCollectionRef().doc(_checked(movedId));
    final originalRef = getCollectionRef().doc(_checked(original.id));
    if (_householdId != null) {
      return _noting(
        'undoMove',
        () => HouseholdMealBoxWrites.undoMove(
          firestore,
          movedRef: movedRef,
          originalRef: originalRef,
          writerId: requireCurrentUserId(),
          originalData: restoreWriteMap(original),
        ),
      );
    }
    final batch = firestore.batch()
      ..delete(movedRef)
      ..set(originalRef, restoreWriteMap(original));
    return awaitOrLeaveQueued(
      batch.commit(),
      what: 'meal box undo move ${original.id}',
    );
  }

  /// The whole box, its planned lunches included, as [restore] writes it.
  static Map<String, dynamic> restoreWriteMap(MealBox box) => {
    if (box.recipeId != null) 'recipeId': box.recipeId,
    'recipeTitle': MealBox.clampTitle(box.recipeTitle),
    'location': box.location.name,
    'storedOn': Timestamp.fromDate(box.storedOn),
    'count': box.count.clamp(0, MealBox.maxCount),
    if (box.takes.isNotEmpty) 'takes': box.takes,
    if (box.swaps.isNotEmpty) 'swaps': BoxSwaps.toList(box.swaps),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// The box a lunch take writes to, under [userId], or under household
  /// [householdId] when the boxes are shared.
  static DocumentReference<Map<String, dynamic>> takeRef(
    FirebaseFirestore firestore,
    String userId,
    MealBoxTake take, {
    String? householdId,
  }) {
    final base = householdId == null
        ? firestore
              .collection(FirestoreCollections.users)
              .doc(userId)
              .collection(FirestoreCollections.mealBoxes)
        : firestore
              .collection(FirestoreCollections.households)
              .doc(householdId)
              .collection(FirestoreCollections.householdMealBoxes);
    return base.doc(_checked(take.boxId));
  }

  /// The `set(merge)` map of one lunch take. It names the box in full, so it
  /// succeeds, recreating the box without a count, when the document is gone:
  /// a deleted box must never stop the week's save it rides with. [writerId]
  /// is set for a household's box, whose rules bind `updatedBy` to the writer.
  static Map<String, dynamic> takeWriteMap(
    MealBoxTake take, {
    String? writerId,
  }) => {
    if (take.recipeId != null) 'recipeId': take.recipeId,
    'recipeTitle': MealBox.clampTitle(take.recipeTitle),
    'location': take.location.name,
    'storedOn': Timestamp.fromDate(take.storedOn),
    'takes': {take.key: take.portions ?? FieldValue.delete()},
    if (take.swaps.isNotEmpty) 'swaps': BoxSwaps.toList(take.swaps),
    'updatedAt': FieldValue.serverTimestamp(),
    if (writerId != null) ...HouseholdMealBoxWrites.stamp(writerId),
  };

  static String _checked(String id) {
    if (!MealBox.isValidId(id)) {
      throw ArgumentError.value(id, 'id', 'not a meal box id');
    }
    return id;
  }
}
