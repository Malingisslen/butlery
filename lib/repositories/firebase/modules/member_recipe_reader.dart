import 'dart:async';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

typedef RecipeDocument = DocumentSnapshot<Map<String, dynamic>>;

/// Reads another person's recipe: the copy the server keeps for the people it
/// is shared with (`users/{owner}/member_recipes/{id}`, BUT-2651), which holds
/// nothing of the owner's own, and the recipe itself where that copy is
/// missing or refused. A household reader has no right to the copy, and a
/// recipe shared before the copies existed may have none.
class MemberRecipeReader {
  MemberRecipeReader(
    this._firestore, {
    this.retryDelays = const [
      Duration(milliseconds: 300),
      Duration(milliseconds: 700),
      Duration(milliseconds: 1500),
    ],
  });

  final FirebaseFirestore _firestore;

  /// How long to wait between looks for a copy that is on its way: the server
  /// writes it a moment after the owner shares.
  final List<Duration> retryDelays;

  DocumentReference<Map<String, dynamic>> _doc(
    String ownerId,
    String collection,
    String recipeId,
  ) => _firestore
      .collection(FirestoreCollections.users)
      .doc(ownerId)
      .collection(collection)
      .doc(recipeId);

  DocumentReference<Map<String, dynamic>> _copy(String owner, String id) =>
      _doc(owner, FirestoreCollections.userMemberRecipes, id);

  DocumentReference<Map<String, dynamic>> _recipe(String owner, String id) =>
      _doc(owner, FirestoreCollections.recipes, id);

  static bool _isDenied(Object error) =>
      error is FirebaseException && error.code == 'permission-denied';

  /// The recipe as [readerId] may see it, or null when it is gone or not
  /// shared with them. The owner always gets their own recipe, never the copy.
  Future<RecipeDocument?> read({
    required String ownerId,
    required String recipeId,
    required String? readerId,
  }) async {
    if (ownerId == readerId) return _readRecipe(ownerId, recipeId);

    var copyDenied = false;
    try {
      final copy = await _copy(ownerId, recipeId).get();
      if (copy.exists) return copy;
    } on FirebaseException catch (e) {
      copyDenied = _isDenied(e);
      // Offline the copy may never have been seen while the recipe has.
      if (!copyDenied && e.code != 'unavailable') rethrow;
    }

    try {
      final recipe = await _recipe(ownerId, recipeId).get();
      return recipe.exists ? recipe : null;
    } on FirebaseException catch (e) {
      if (!_isDenied(e)) rethrow;
      if (copyDenied) return null;
    }
    return _awaitCopy(ownerId, recipeId);
  }

  Future<RecipeDocument?> _readRecipe(String ownerId, String recipeId) async {
    try {
      final recipe = await _recipe(ownerId, recipeId).get();
      return recipe.exists ? recipe : null;
    } on FirebaseException catch (e) {
      if (_isDenied(e)) return null;
      rethrow;
    }
  }

  Future<RecipeDocument?> _awaitCopy(String ownerId, String recipeId) async {
    for (final delay in retryDelays) {
      await Future<void>.delayed(delay);
      try {
        final copy = await _copy(ownerId, recipeId).get();
        if (copy.exists) return copy;
      } on FirebaseException catch (e) {
        if (_isDenied(e)) return null;
        rethrow;
      }
    }
    return null;
  }

  /// [read], live. Null means the reader has lost the recipe: it is gone, or
  /// both the copy and the recipe are refused. A copy that is merely missing
  /// is never null, since the recipe form locks on it.
  Stream<RecipeDocument?> watch({
    required String ownerId,
    required String recipeId,
    required String? readerId,
  }) {
    final copyRef = _copy(ownerId, recipeId);
    final recipeRef = _recipe(ownerId, recipeId);
    StreamSubscription<RecipeDocument>? copySub;
    StreamSubscription<RecipeDocument>? recipeSub;
    var copyDenied = ownerId == readerId;
    var recipeDenied = false;
    var hasCopy = false;
    late final StreamController<RecipeDocument?> out;

    void emit(RecipeDocument? doc) {
      if (out.hasListener) out.add(doc);
    }

    // The copy is missing and the recipe refused: either the copy is on its
    // way, or the share has just been withdrawn and the open listener has not
    // been told. Only the server can tell the two apart.
    Future<void> settleRefusal() async {
      for (final delay in retryDelays) {
        await Future<void>.delayed(delay);
        if (!out.hasListener || hasCopy || copyDenied) return;
        try {
          final copy = await copyRef.get(
            const GetOptions(source: Source.server),
          );
          if (copy.exists) return;
        } on FirebaseException catch (e) {
          if (!_isDenied(e)) return;
          if (!hasCopy && !copyDenied) {
            copyDenied = true;
            emit(null);
          }
          return;
        }
      }
    }

    void watchRecipe() {
      if (recipeSub != null || recipeDenied) return;
      recipeSub = recipeRef.snapshots().listen(
        (doc) => emit(doc.exists ? doc : null),
        onError: (Object error, StackTrace stack) {
          if (!_isDenied(error)) {
            out.addError(error, stack);
            return;
          }
          recipeDenied = true;
          unawaited(recipeSub?.cancel());
          recipeSub = null;
          if (copyDenied) {
            emit(null);
          } else {
            unawaited(settleRefusal());
          }
        },
      );
    }

    void watchCopy() {
      copySub = copyRef.snapshots().listen(
        (doc) {
          hasCopy = doc.exists;
          if (doc.exists) {
            unawaited(recipeSub?.cancel());
            recipeSub = null;
            // A share given back opens the recipe again too.
            recipeDenied = false;
            emit(doc);
          } else if (recipeDenied) {
            unawaited(settleRefusal());
          } else {
            watchRecipe();
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!_isDenied(error)) {
            out.addError(error, stack);
            return;
          }
          hasCopy = false;
          copyDenied = true;
          if (recipeDenied) {
            emit(null);
          } else {
            watchRecipe();
          }
        },
      );
    }

    out = StreamController<RecipeDocument?>(
      onListen: copyDenied ? watchRecipe : watchCopy,
      onCancel: () async {
        await copySub?.cancel();
        await recipeSub?.cancel();
      },
    );
    return out.stream;
  }
}
