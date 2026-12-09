/// The page text a link import read (`RecipeCore.sourceText`), kept for the
/// recipe's owner only in `users/{uid}/recipe_source_texts/{recipeId}`
/// (källtext, Malin 2026-12-09).
///
/// The recipe document never carries the text: everyone the recipe is shared
/// with reads that document, and rules cannot hide one field. The text is
/// written after the recipe, as a step of its own that never fails or holds
/// up the recipe's save. A recipe that carries no text leaves a stored one as
/// it is; the server deletes it with the recipe (`onRecipeDeleted`,
/// `onTrashItemDeleted`) and with the account.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/models/recipe_unified.dart';

class RecipeSourceTextOperations {
  RecipeSourceTextOperations({
    required this.firestore,
    required this.requireCurrentUserId,
  });

  final FirebaseFirestore firestore;
  final String Function() requireCurrentUserId;

  /// The recipes whose text the owner deleted in this process. A queued send
  /// that read the device row before that delete still carries the text, and
  /// its write would put the text back after the delete; the app's queue
  /// lives in the same process, so the memory outlasts any such send.
  final Set<String> _deleted = {};

  static const String textField = 'text';
  static const String updatedAtField = 'updatedAt';

  /// What a write sends; `firestore.rules` allows exactly these keys.
  static Map<String, dynamic> writeMap(String text) => {
    textField: text,
    updatedAtField: FieldValue.serverTimestamp(),
  };

  DocumentReference<Map<String, dynamic>> _doc(String uid, String recipeId) =>
      firestore
          .collection(FirestoreCollections.users)
          .doc(uid)
          .collection(FirestoreCollections.recipeSourceTexts)
          .doc(recipeId);

  /// Writes [recipe]'s page text for the signed-in user, once the recipe
  /// itself is written. Does nothing for a recipe without one. Never throws:
  /// a refused or failed write is logged and the recipe stays saved. Offline,
  /// Firestore's own queue sends it, and the returned future completes when
  /// the server answers.
  Future<void> writeAfterRecipe(Recipe recipe) async {
    final text = recipe.core.sourceText;
    if (text == null || text.isEmpty) return;
    if (_deleted.contains(recipe.id)) return;
    try {
      await _doc(requireCurrentUserId(), recipe.id).set(writeMap(text));
    } catch (e) {
      AppLogger.warning(
        'Recipe page text not saved for ${recipe.id}: ${e.runtimeType}',
      );
    }
  }

  /// The signed-in user's stored page text for [recipeId], or null when
  /// there is none.
  Future<String?> read(String recipeId) async {
    final snap = await _doc(requireCurrentUserId(), recipeId).get();
    final data = snap.data();
    if (!snap.exists || data == null) return null;
    final text = SerializationUtils.safeNullableString(data, textField);
    return text == null || text.isEmpty ? null : text;
  }

  /// Deletes the signed-in user's stored page text for [recipeId]; the
  /// recipe is not touched. True when the delete went through, also when
  /// there was nothing to delete, and when the server has not answered within
  /// the queued-write patience (the delete then stays queued). Never throws: a
  /// refused or failed delete is logged and returns false.
  Future<bool> delete(String recipeId) async {
    _deleted.add(recipeId);
    try {
      await awaitOrLeaveQueued(
        _doc(requireCurrentUserId(), recipeId).delete(),
        what: 'recipe source text delete',
      );
      return true;
    } catch (e) {
      AppLogger.warning(
        'Recipe page text not deleted for $recipeId: ${e.runtimeType}',
      );
      return false;
    }
  }
}
