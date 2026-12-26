import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';

/// Writes of `core.nextWeekAt`, the owner's "Ta med nästa vecka" on their own
/// recipe (BUT-2541).
abstract final class NextWeekMarkWrite {
  /// `core.updatedAt` moves with it, as a cook mark's does: the live window
  /// and the owner's other devices find changed recipes by it.
  static Map<String, Object> fields(DateTime? at) => {
    'core.nextWeekAt': at == null
        ? FieldValue.delete()
        : Timestamp.fromDate(at),
    'core.updatedAt': Timestamp.fromDate(clock.now()),
  };

  static void addTo(
    WriteBatch batch,
    FirebaseFirestore firestore,
    String userId,
    Map<String, DateTime?> marks,
  ) {
    final recipes = firestore
        .collection(FirestoreCollections.users)
        .doc(userId)
        .collection(FirestoreCollections.recipes);
    for (final MapEntry(key: recipeId, value: at) in marks.entries) {
      batch.update(recipes.doc(recipeId), fields(at));
    }
  }
}
