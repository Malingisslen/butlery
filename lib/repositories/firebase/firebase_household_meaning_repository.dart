import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/household.dart';
import 'package:butlery/models/ingredient_meanings.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/interfaces/household_meaning_repository.dart';

/// `households/{hid}.ingredientMeanings`. Any adult member writes, a `view`
/// member included, and `firestore.rules` decides who is adult; the checks
/// here are membership, the shapes and the bound, so a bad answer is refused
/// before it is sent. Creating, deleting and every other household write
/// belong to `FirebaseHouseholdRepository`.
class FirebaseHouseholdMeaningRepository
    extends BaseFirebaseRepository<Household>
    implements HouseholdMeaningRepository {
  FirebaseHouseholdMeaningRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
  });

  /// As `FirebaseHouseholdRepository` caps the same query.
  static const int _maxHouseholdsPerUser = 50;
  static const Duration _budget = Duration(seconds: 10);
  static const Set<String> _offlineCodes = {'unavailable', 'deadline-exceeded'};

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
  ) async => entity?.isMember(userId) ?? false;

  /// [entity] is the stored household, never one the caller supplies.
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

  Query<Map<String, dynamic>> _ownQuery(String userId) => collection
      .where('memberUserIds', arrayContains: userId)
      .limit(_maxHouseholdsPerUser);

  bool _isCaller(String userId, String operation) {
    final callerId = requireCurrentUserId();
    if (callerId == userId) return true;
    logPermissionCheck(
      userId: callerId,
      resource: collectionName,
      operation: operation,
      granted: false,
      details: 'asked for another account',
      auditRepository: auditRepository,
    );
    return false;
  }

  @override
  Stream<HouseholdsSnapshot> watchForUser(String userId) {
    if (!_isCaller(userId, 'watchForUser')) return const Stream.empty();
    // Without the metadata changes, a listener is never told that the server
    // confirmed an answer that is the same as the stored one.
    return _ownQuery(userId)
        .snapshots(includeMetadataChanges: true)
        .map(
          (snap) => (
            households: [for (final doc in snap.docs) fromFirestore(doc)],
            fromCache: snap.metadata.isFromCache,
          ),
        );
  }

  @override
  Future<List<Household>> readForUserFromServer(String userId) async {
    if (!_isCaller(userId, 'readForUserFromServer')) return const [];
    return _typed('read', userId, () async {
      final snap = await _ownQuery(
        userId,
      ).get(const GetOptions(source: Source.server)).timeout(_budget);
      return [for (final doc in snap.docs) fromFirestore(doc)];
    });
  }

  @override
  Future<void> setMeaning({
    required String householdId,
    required String key,
    required String? ingredientId,
  }) async {
    if (!IngredientMeanings.keyShape.hasMatch(key)) {
      throw ArgumentError.value(key, 'key', 'not an ingredient meaning key');
    }
    if (ingredientId != null &&
        !IngredientMeanings.idShape.hasMatch(ingredientId)) {
      throw ArgumentError.value(ingredientId, 'ingredientId', 'not an id');
    }
    final userId = requireCurrentUserId();
    final ref = collection.doc(householdId);
    await _typed('update', userId, () async {
      // A transaction rather than an update: offline it fails instead of
      // waiting in Firestore's queue, so nothing unsaved is shown as saved.
      await runTransactionKeepingHandlerError<void>(
        budgetedTransactionRunner(firestore, _budget),
        (tx) async {
          final snap = await tx.get(ref);
          final stored = snap.exists ? fromFirestore(snap) : null;
          final allowed =
              stored != null &&
              await validateUpdatePermission(userId, householdId, stored);
          if (!allowed) {
            logPermissionCheck(
              userId: userId,
              resource: 'Household/ingredientMeanings',
              operation: 'update',
              granted: false,
              auditRepository: auditRepository,
            );
            throw const HouseholdMeaningException(
              HouseholdMeaningFailure.refused,
            );
          }
          final answers = stored.ingredientMeanings;
          if (ingredientId != null &&
              !answers.containsKey(key) &&
              answers.length >= IngredientMeanings.maxEntries) {
            throw const HouseholdMeaningException(HouseholdMeaningFailure.full);
          }
          tx.update(ref, {
            FieldPath(['ingredientMeanings', key]):
                ingredientId ?? FieldValue.delete(),
            'ingredientMeaningKey': key,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        },
      );
    });
    logPermissionCheck(
      userId: userId,
      resource: 'Household/$householdId/ingredientMeanings',
      operation: 'update',
      granted: true,
      auditRepository: auditRepository,
    );
  }

  Future<T> _typed<T>(
    String operation,
    String userId,
    Future<T> Function() op,
  ) async {
    try {
      return await op();
    } on TimeoutException {
      throw const HouseholdMeaningException(HouseholdMeaningFailure.offline);
    } on FirebaseException catch (e) {
      if (_offlineCodes.contains(e.code)) {
        throw const HouseholdMeaningException(HouseholdMeaningFailure.offline);
      }
      if (e.code == 'permission-denied') {
        logPermissionCheck(
          userId: userId,
          resource: 'Household/ingredientMeanings',
          operation: operation,
          granted: false,
          details: 'refused by the server',
          auditRepository: auditRepository,
        );
        throw const HouseholdMeaningException(HouseholdMeaningFailure.refused);
      }
      throw const HouseholdMeaningException(HouseholdMeaningFailure.unknown);
    }
  }
}
