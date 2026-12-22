/// BUT-2607: a recipe changes between personal and shared in place, under its
/// own id, so its photos, comments, cook count and menu places stay with it.
///
/// What is the owner's alone ([RecipeOwnerFields]) is kept meanwhile in
/// `users/{uid}/settings/shared_recipe_{recipeId}`. `settings` is owner-only
/// in `firestore.rules`, erased whole with the account and exported whole.
/// The recipe and that document change in one transaction, so neither is ever
/// written without the other; without a connection both are left as they were.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/recipe/recipe_owner_fields.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';
import 'package:butlery/repositories/firebase/modules/recipe_revision_operations.dart';

class RecipeSharingStateOperations {
  RecipeSharingStateOperations({
    required this.firestore,
    required this.toFirestore,
    required this.checkOwner,
  });

  final FirebaseFirestore firestore;

  /// The repository's sanitizing serializer (BUT-1819).
  final Map<String, dynamic> Function(Recipe recipe) toFirestore;

  /// Throws unless the signed-in user owns [existing], the server's copy.
  final Future<void> Function(Recipe existing) checkOwner;

  static const String _recipeIdField = 'recipeId';
  static const String _coreField = 'core';

  /// Where [uid]'s own part of the shared recipe [recipeId] is kept.
  static DocumentReference<Map<String, dynamic>> keptRef(
    FirebaseFirestore firestore,
    String uid,
    String recipeId,
  ) => firestore
      .collection(FirestoreCollections.users)
      .doc(uid)
      .collection(FirestoreCollections.userSettings)
      .doc('shared_recipe_$recipeId');

  /// The [RecipeOwnerFields] stored in [snap], empty when there are none.
  static Map<String, dynamic> keptIn(
    DocumentSnapshot<Map<String, dynamic>> snap,
  ) => SerializationUtils.safeNullableMap(snap.data() ?? {}, _coreField) ?? {};

  /// Shares the server's recipe with the people in [socialData] and returns it
  /// as written.
  Future<Recipe> share(
    DocumentReference<Map<String, dynamic>> ref,
    String uid,
    RecipeSocialData socialData,
  ) => _change(ref, uid, (server, kept) {
    if (server.isCollaborative) {
      throw StateError('Recipe ${ref.id} is already shared');
    }
    return (
      core: RecipeOwnerFields.sharedCore(server.core),
      type: RecipeType.collaborative,
      socialData: socialData,
      // Leftovers in [kept] were never put back, so they are still the
      // owner's only copy.
      kept: {...kept, ...RecipeOwnerFields.of(server.core)},
    );
  });

  /// Makes the server's recipe personal again, with the owner's part back, and
  /// returns it as written.
  Future<Recipe> unshare(
    DocumentReference<Map<String, dynamic>> ref,
    String uid,
  ) => _change(
    ref,
    uid,
    (server, kept) => (
      core: RecipeOwnerFields.restoredTo(server.core, kept),
      type: RecipeType.personal,
      socialData: null,
      kept: const {},
    ),
  );

  Future<Recipe> _change(
    DocumentReference<Map<String, dynamic>> ref,
    String uid,
    ({
      RecipeCore core,
      RecipeType type,
      RecipeSocialData? socialData,
      Map<String, dynamic> kept,
    })
    Function(Recipe server, Map<String, dynamic> kept)
    change,
  ) {
    final keptDoc = keptRef(firestore, uid, ref.id);
    return runTransactionWithNativeErrors<Recipe>(firestore, (tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (!snap.exists || data == null) {
        throw ResourceNotFoundException(
          'Recipe not found',
          resourceType: 'recipe',
          resourceId: ref.id,
        );
      }
      final keptSnap = await tx.get(keptDoc);
      final server = Recipe.fromMap(snap.id, data);
      await checkOwner(server);

      final next = change(server, keptIn(keptSnap));
      final rev = (server.rev ?? 0) + 1;
      final written = RecipeRevisionOperations.prepare(
        Recipe(
          // A new `updatedAt`, which the other devices' listeners order by.
          core: next.core.copyWith(),
          type: next.type,
          socialData: next.socialData,
          rev: rev,
        ),
      );
      tx.update(ref, {
        ...toFirestore(written),
        RecipeRevisionOperations.revField: rev,
      });
      if (next.kept.isNotEmpty) {
        tx.set(keptDoc, {_recipeIdField: ref.id, _coreField: next.kept});
      } else if (keptSnap.exists) {
        tx.delete(keptDoc);
      }
      return written;
    });
  }
}
