import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/shared_recipe.dart';

/// Finds the copies of one recipe its owner has sent the signed-in user
/// (BUT-2660). It reads the reader's own rows, never the recipe.
///
/// The reader is the signed-in user, never a parameter: `firestore.rules`
/// lets a recipient list the rows that name them in `sharedToUserIds`. A block
/// takes them off that list, so a held copy is not found.
class ReceivedCopyLookup {
  ReceivedCopyLookup(this._shares, this._currentUserId);

  /// A changed recipe sent again is a row of its own. The query has no order,
  /// since that would need an index, so above this the newest can be missed.
  static const maxVersions = 50;

  final CollectionReference<Map<String, dynamic>> _shares;
  final String Function() _currentUserId;

  /// Newest first, without those that cannot be read.
  Future<List<SharedRecipe>> find({
    required String ownerId,
    required String recipeId,
  }) async {
    final snapshot = await _shares
        .where(SharedRecipe.copySenderIdKey, isEqualTo: ownerId)
        .where('originalRecipeId', isEqualTo: recipeId)
        .where('sharedToUserIds', arrayContains: _currentUserId())
        .limit(maxVersions)
        .get();
    return [
      for (final doc in snapshot.docs)
        if (SharedRecipe.fromMap(doc.id, doc.data()) case final shared
            when shared.sentCopy != null)
          shared,
    ]..sort((a, b) => b.sharedAt.compareTo(a.sharedAt));
  }
}
