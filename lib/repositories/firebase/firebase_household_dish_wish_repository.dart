import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/household_dish_wish.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/interfaces/household_dish_wish_repository.dart';

/// `households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}` (hushållet
/// del 6). Every member reads; every member who may write the household's
/// shared things hearts and creates; an adult may also heart for a child and
/// delete any wish. `firestore.rules` decides all of that, so the check here
/// is that the caller is a member of the household.
///
/// Hearts and new wishes go through a transaction on the stored wish, which
/// needs the server: offline they throw [DishWishOfflineException] instead of
/// waiting in Firestore's queue.
class FirebaseHouseholdDishWishRepository
    extends BaseFirebaseRepository<HouseholdDishWish>
    implements HouseholdDishWishRepository {
  FirebaseHouseholdDishWishRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  });

  static const Set<String> _offlineCodes = {'unavailable', 'deadline-exceeded'};

  static const int _maxIdLength = 128;

  @override
  String get collectionName => FirestoreCollections.householdDishWishes;

  CollectionReference<Map<String, dynamic>> _wishes(String householdId) =>
      firestore
          .collection(FirestoreCollections.households)
          .doc(householdId)
          .collection(FirestoreCollections.householdDishWishes);

  @override
  HouseholdDishWish fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      HouseholdDishWish.fromMap(doc.id, doc.data() ?? const {});

  /// The create shape the rules accept for a wish with [entity]'s hearts,
  /// written by the signed-in user.
  @override
  Map<String, dynamic> toFirestore(HouseholdDishWish entity) => {
    'recipeId': entity.recipeId,
    'recipeOwnerId': entity.recipeOwnerId,
    'recipeTitle': HouseholdDishWish.clampTitle(entity.recipeTitle),
    'proposedBy': requireCurrentUserId(),
    'votedInBy': entity.votedInBy,
    'forProfileIds': entity.forProfileIds,
    'contributorUserIds': [requireCurrentUserId()],
    'createdAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  @override
  String getId(HouseholdDishWish entity) => entity.id;

  /// Whether [userId] is a member of [householdId], from the household
  /// document, cache first: the screen that offers wishes has read it.
  Future<bool> _isMember(String userId, String householdId) async {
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

  static bool _validId(String id) =>
      id.isNotEmpty && id.length <= _maxIdLength && !id.contains('/');

  /// A wish whose id, recipe and title are what the rules accept.
  @override
  Future<bool> validateCreatePermission(
    String userId,
    HouseholdDishWish entity,
  ) async =>
      _validId(entity.recipeId) &&
      _validId(entity.recipeOwnerId) &&
      entity.recipeTitle.trim().isNotEmpty &&
      entity.id ==
          HouseholdDishWish.idFor(entity.recipeOwnerId, entity.recipeId);

  /// [resourceId] is the household id: every member reads its wishes.
  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    HouseholdDishWish? entity,
  ) async => _isMember(userId, resourceId);

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    HouseholdDishWish entity,
  ) async => entity.id == resourceId;

  /// [resourceId] is the household id; the rules decide which of its wishes
  /// the member may delete.
  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => _isMember(userId, resourceId);

  void _refuse(String actorId, String householdId, String operation) {
    logPermissionCheck(
      userId: actorId,
      resource: 'households/$householdId/$collectionName',
      operation: operation,
      granted: false,
      auditRepository: auditRepository,
    );
    throw PermissionDeniedException(
      'Household dish wish $operation denied',
      resource: collectionName,
      operation: operation,
    );
  }

  /// Runs [op], turning Firestore's offline answers into
  /// [DishWishOfflineException] and noting a refusal by the server.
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
        throw const DishWishOfflineException();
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
  Future<List<HouseholdDishWish>> list(String householdId) async {
    final actorId = requireCurrentUserId();
    if (!await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, 'list');
    }
    final snap = await _wishes(householdId).limit(HouseholdDishWish.cap).get();
    return snap.docs.map(fromFirestore).toList();
  }

  @override
  Future<DishWishHeartOutcome> toggleMyHeart(
    String householdId,
    DishWishRecipe recipe,
  ) => _myHeart(householdId, recipe, 'toggleMyHeart', removeIfThere: true);

  @override
  Future<DishWishHeartOutcome> addMyHeart(
    String householdId,
    DishWishRecipe recipe,
  ) => _myHeart(householdId, recipe, 'addMyHeart', removeIfThere: false);

  Future<DishWishHeartOutcome> _myHeart(
    String householdId,
    DishWishRecipe recipe,
    String operation, {
    bool addIfMissing = true,
    required bool removeIfThere,
  }) {
    final me = requireCurrentUserId();
    return _online(me, householdId, operation, () async {
      final wish = await _checkedWish(me, householdId, recipe, operation);
      final ref = _wishes(householdId).doc(wish.id);
      return runTransactionWithNativeErrors(firestore, (tx) async {
        final snap = await tx.get(ref);
        if (!snap.exists) {
          if (!addIfMissing) return DishWishHeartOutcome.unchanged;
          await _refuseAtCap(householdId);
          tx.set(ref, toFirestore(_withHearts(wish, votedInBy: [me])));
          return DishWishHeartOutcome.created;
        }
        final stored = fromFirestore(snap);
        if (!stored.hasHeartFrom(me)) {
          if (!addIfMissing) return DishWishHeartOutcome.unchanged;
          tx.update(ref, {
            'votedInBy': [...stored.votedInBy, me],
            ..._stamp(stored, me),
          });
          return DishWishHeartOutcome.hearted;
        }
        if (!removeIfThere) return DishWishHeartOutcome.unchanged;
        final votes = [
          for (final uid in stored.votedInBy)
            if (uid != me) uid,
        ];
        // The rules refuse an update that leaves no heart; a wish whose only
        // heart was mine is mine to delete.
        if (votes.isEmpty && stored.forProfileIds.isEmpty) {
          tx.delete(ref);
          return DishWishHeartOutcome.deleted;
        }
        tx.update(ref, {'votedInBy': votes, ..._stamp(stored, me)});
        return DishWishHeartOutcome.unhearted;
      });
    });
  }

  @override
  Future<DishWishHeartOutcome> removeMyHeart(
    String householdId,
    DishWishRecipe recipe,
  ) => _myHeart(
    householdId,
    recipe,
    'removeMyHeart',
    addIfMissing: false,
    removeIfThere: true,
  );

  @override
  Future<HouseholdDishWish?> wishFor(
    String householdId, {
    required String recipeOwnerId,
    required String recipeId,
  }) async {
    final actorId = requireCurrentUserId();
    if (!_validId(recipeOwnerId) || !_validId(recipeId)) return null;
    if (!await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, 'wishFor');
    }
    final snap = await _wishes(
      householdId,
    ).doc(HouseholdDishWish.idFor(recipeOwnerId, recipeId)).get();
    return snap.exists ? fromFirestore(snap) : null;
  }

  @override
  Future<DishWishHeartOutcome> addChildHeart(
    String householdId,
    DishWishRecipe recipe,
    String profileId,
  ) {
    final me = requireCurrentUserId();
    if (!_validId(profileId)) {
      throw ArgumentError.value(profileId, 'profileId', 'not a valid id');
    }
    return _online(me, householdId, 'addChildHeart', () async {
      final wish = await _checkedWish(me, householdId, recipe, 'addChildHeart');
      final ref = _wishes(householdId).doc(wish.id);
      return runTransactionWithNativeErrors(firestore, (tx) async {
        final snap = await tx.get(ref);
        if (!snap.exists) {
          await _refuseAtCap(householdId);
          tx.set(
            ref,
            toFirestore(_withHearts(wish, forProfileIds: [profileId])),
          );
          return DishWishHeartOutcome.created;
        }
        final stored = fromFirestore(snap);
        if (stored.forProfileIds.contains(profileId)) {
          return DishWishHeartOutcome.unchanged;
        }
        // Appended at the end: the rules check the earlier ids are unchanged.
        tx.update(ref, {
          'forProfileIds': [...stored.forProfileIds, profileId],
          ..._stamp(stored, me),
        });
        return DishWishHeartOutcome.hearted;
      });
    });
  }

  /// The wish for [recipe], after the membership and shape checks.
  Future<HouseholdDishWish> _checkedWish(
    String actorId,
    String householdId,
    DishWishRecipe recipe,
    String operation,
  ) async {
    final wish = HouseholdDishWish(
      id: HouseholdDishWish.idFor(recipe.ownerId, recipe.recipeId),
      recipeId: recipe.recipeId,
      recipeOwnerId: recipe.ownerId,
      recipeTitle: recipe.title.trim(),
    );
    if (!await validateCreatePermission(actorId, wish)) {
      throw ArgumentError.value(recipe.recipeId, 'recipe', 'not a valid wish');
    }
    if (!await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, operation);
    }
    return wish;
  }

  static HouseholdDishWish _withHearts(
    HouseholdDishWish wish, {
    List<String> votedInBy = const [],
    List<String> forProfileIds = const [],
  }) => HouseholdDishWish(
    id: wish.id,
    recipeId: wish.recipeId,
    recipeOwnerId: wish.recipeOwnerId,
    recipeTitle: wish.recipeTitle,
    votedInBy: votedInBy,
    forProfileIds: forProfileIds,
  );

  /// What every update writes besides the hearts: the writer joined to
  /// `contributorUserIds` (the rules want exactly the stored set plus the
  /// writer) and the server time.
  static Map<String, Object> _stamp(HouseholdDishWish stored, String me) => {
    'contributorUserIds': {...stored.contributorUserIds, me}.toList(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  /// Rules cannot count documents, so the app does not create a wish past the
  /// cap; the trigger deletes one that slips past (two creates at once).
  /// One aggregate read, only when a new wish is about to be created.
  Future<void> _refuseAtCap(String householdId) async {
    final counted = await _wishes(householdId).count().get();
    if ((counted.count ?? 0) >= HouseholdDishWish.cap) {
      throw const DishWishCapReachedException();
    }
  }

  @override
  Future<void> deleteWishes(
    String householdId,
    Iterable<String> wishIds,
  ) async {
    final ids = {
      for (final id in wishIds)
        if (id.isNotEmpty && !id.contains('/')) id,
    };
    if (ids.isEmpty) return;
    final actorId = requireCurrentUserId();
    await _online(actorId, householdId, 'deleteWishes', () async {
      if (!await validateDeletePermission(actorId, householdId)) {
        _refuse(actorId, householdId, 'deleteWishes');
      }
      final batch = firestore.batch();
      for (final id in ids) {
        batch.delete(_wishes(householdId).doc(id));
      }
      await batch.commit();
    });
  }

  @override
  Future<List<StandingDish>> dishesInSavedWeeksFrom(
    String householdId,
    String fromWeekKey, {
    int maxWeeks = 8,
  }) async {
    final actorId = requireCurrentUserId();
    if (!await validateReadPermission(actorId, householdId, null)) {
      _refuse(actorId, householdId, 'dishesInSavedWeeksFrom');
    }
    // Week keys (`2026-W51`) sort as weeks, so one range query on the
    // document id reads this week and the ones after it.
    final snap = await firestore
        .collection(FirestoreCollections.households)
        .doc(householdId)
        .collection(FirestoreCollections.householdWeeks)
        .where(FieldPath.documentId, isGreaterThanOrEqualTo: fromWeekKey)
        .limit(maxWeeks)
        .get();
    final standing = <StandingDish>[];
    for (final doc in snap.docs) {
      final week = WeeklyMenuPlan.fromMap(
        '${householdId}_${doc.id}',
        doc.data(),
      );
      for (final entry in week.entries) {
        final owner = entry.recipeOwnerId;
        if (owner == null || owner.isEmpty || entry.recipeId.isEmpty) continue;
        standing.add((
          wishId: HouseholdDishWish.idFor(owner, entry.recipeId),
          weekStart: week.weekStartDate,
          proposedBy: entry.proposedBy,
          changedAt: entry.changed?.at,
        ));
      }
    }
    return standing;
  }
}
