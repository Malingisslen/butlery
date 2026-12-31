import 'package:butlery/repositories/firebase/modules/firestore_transaction_boundary.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/models/family_rating.dart';
import 'package:butlery/repositories/interfaces/family_rating_repository.dart';

class FamilySummaryModule {
  FamilySummaryModule(this._firestoreRepository);
  final FirestoreRepository _firestoreRepository;
  Future<FamilyRatingSummary?> update(
    String uid,
    String householdId,
    String recipeId,
    FamilyRatingRepository source,
  ) async {
    final firestore = _firestoreRepository.firestore;
    final recipeRef = firestore
        .collection(FirestoreCollections.users)
        .doc(uid)
        .collection(FirestoreCollections.recipes)
        .doc(recipeId);

    return runTransactionWithNativeErrors<FamilyRatingSummary?>(firestore, (
      txn,
    ) async {
      // Conflict anchor: a concurrent denormalization writing this same
      // recipe doc forces the transaction to retry and recompute from the
      // authoritative rating store below.
      final snap = await txn.get(recipeRef);
      if (!snap.exists) return null;

      final ratings = await source.getForRecipe(householdId, recipeId);
      final summary = FamilyRatingSummary.fromRatings(recipeId, ratings);

      // Partial update — only the denormalized family fields, so a
      // concurrent edit to any other recipe field is never clobbered.
      txn.update(recipeRef, {
        'core.familyAverage': summary.hasRatings ? summary.familyAverage : null,
        'core.familyRatingCount': summary.hasRatings
            ? summary.familyRatingCount
            : null,
        'core.familyLowest': summary.hasRatings ? summary.familyLowest : null,
      });
      return summary;
    });
  }
}
