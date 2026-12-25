import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/base_firebase_repository.dart';
import 'package:butlery/repositories/firebase/public_recipe_mapper.dart';
import 'package:butlery/repositories/interfaces/public_recipe_repository.dart';

/// Reads `users/{uid}/public_recipes` and `users/{uid}/public_recipe_stats`.
/// The server alone writes both, so every write is refused here.
class FirebasePublicRecipeRepository extends BaseFirebaseRepository<Recipe>
    implements PublicRecipeRepository {
  FirebasePublicRecipeRepository({
    super.firestore,
    required super.authRepository,
    super.auditRepository,
    super.timestampProvider,
  });

  /// The one document in `public_recipe_stats`, written by
  /// functions/src/recipes/public-recipe-saves.ts.
  static const String _savesDoc = 'saves';

  @override
  String get collectionName => FirestoreCollections.userPublicRecipes;

  @override
  Recipe fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) =>
      recipeFromPublicCopy(
        doc.reference.parent.parent!.id,
        doc.id,
        doc.data() ?? const {},
      );

  @override
  Map<String, dynamic> toFirestore(Recipe entity) =>
      throw UnsupportedError('A profile copy is written by the server');

  @override
  String getId(Recipe entity) => entity.id;

  @override
  Future<bool> validateCreatePermission(String userId, Recipe entity) async =>
      false;

  /// The rules decide who may read a profile copy.
  @override
  Future<bool> validateReadPermission(
    String userId,
    String resourceId,
    Recipe? entity,
  ) async => true;

  @override
  Future<bool> validateUpdatePermission(
    String userId,
    String resourceId,
    Recipe entity,
  ) async => false;

  @override
  Future<bool> validateDeletePermission(
    String userId,
    String resourceId,
  ) async => false;

  @override
  Future<Recipe?> fetchPublicRecipe({
    required String ownerId,
    required String recipeId,
  }) async {
    requireCurrentUserId();
    if (!_isDocId(ownerId) || !_isDocId(recipeId)) return null;
    try {
      final doc = await getUserCollection(ownerId).doc(recipeId).get();
      return doc.exists ? fromFirestore(doc) : null;
    } on FirebaseException catch (e) {
      // As in fetchPublicUserRecipes: a refusal reads as "not there", never as
      // an error that tells the reader why.
      if (e.code == 'permission-denied') return null;
      rethrow;
    }
  }

  @override
  Future<Map<String, int>> fetchSaveCounts(String ownerId) async {
    await validateOwnership(
      currentUserId: requireCurrentUserId(),
      resourceOwnerId: ownerId,
      resourceType: FirestoreCollections.userPublicRecipeStats,
    );
    final doc = await firestore
        .collection(FirestoreCollections.users)
        .doc(ownerId)
        .collection(FirestoreCollections.userPublicRecipeStats)
        .doc(_savesDoc)
        .get();
    return {
      for (final MapEntry(:key, :value) in (doc.data() ?? const {}).entries)
        if (value is num && value > 0) key: value.toInt(),
    };
  }

  static bool _isDocId(String id) => id.isNotEmpty && !id.contains('/');
}
