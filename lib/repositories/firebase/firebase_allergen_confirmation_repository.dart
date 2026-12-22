import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/repositories/interfaces/allergen_confirmation_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/mixins/permission_validation_mixin.dart';

/// Keeps confirmations in `users/{uid}/settings/allergen_confirmations`.
/// `settings` is owner-only in `firestore.rules`, erased whole with the
/// account and exported whole.
///
/// Not a [BaseFirebaseRepository]: this is one document per user with no
/// entity to list, create or delete, so its CRUD would have no caller.
class FirebaseAllergenConfirmationRepository
    with PermissionValidationMixin
    implements AllergenConfirmationRepository {
  FirebaseAllergenConfirmationRepository({
    required FirebaseFirestore firestore,
    required AuthRepository authRepository,
  }) : _firestore = firestore,
       _authRepository = authRepository;

  static const String _recipesField = 'recipes';

  final FirebaseFirestore _firestore;
  final AuthRepository _authRepository;

  DocumentReference<Map<String, dynamic>> _doc(String userId) => _firestore
      .collection(FirestoreCollections.users)
      .doc(userId)
      .collection(FirestoreCollections.userSettings)
      .doc(FirestoreCollections.allergenConfirmationsDoc);

  @override
  Stream<AllergenConfirmations> watch(String userId) async* {
    await validateSelfOperation(
      currentUserId: _authRepository.currentUserId,
      targetUserId: userId,
      operation: 'read allergen confirmations',
    );
    yield* _doc(userId).snapshots().map((snap) => _parse(snap.data()));
  }

  @override
  Future<void> set({
    required String userId,
    required String recipeId,
    required String allergenKey,
    required String? fingerprint,
  }) async {
    await validateSelfOperation(
      currentUserId: _authRepository.currentUserId,
      targetUserId: userId,
      operation: 'write allergen confirmations',
    );
    await awaitOrLeaveQueued(
      _doc(userId).set({
        _recipesField: {
          recipeId: {allergenKey: fingerprint ?? FieldValue.delete()},
        },
      }, SetOptions(merge: true)),
      what: 'allergen confirmation',
    );
  }

  static AllergenConfirmations _parse(Map<String, dynamic>? data) {
    final recipes = data?[_recipesField];
    if (recipes is! Map) return const {};
    return {
      for (final MapEntry(key: id, value: keys) in recipes.entries)
        if (keys is Map)
          id.toString(): {
            for (final MapEntry(:key, :value) in keys.entries)
              if (value is String) key.toString(): value,
          },
    };
  }
}
