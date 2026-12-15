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

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/repositories/firebase/queued_write.dart';
import 'package:butlery/services/offline/deleted_source_texts_store.dart';
import 'package:butlery/models/recipe_unified.dart';

class RecipeSourceTextOperations {
  RecipeSourceTextOperations({
    required this.firestore,
    required this.requireCurrentUserId,
    this.deletedStore = const DeletedSourceTextsStore(),
    Future<void> Function()? waitForPendingWrites,
  }) : _waitForPendingWrites =
           waitForPendingWrites ?? firestore.waitForPendingWrites;

  final FirebaseFirestore firestore;
  final String Function() requireCurrentUserId;

  /// The recipes whose text the owner deleted and the server has not yet
  /// confirmed, on the device. A queued send that read the device row before
  /// the delete still carries the text, and its write would put the text back
  /// after the delete; the list survives a restart.
  final DeletedSourceTextsStore deletedStore;

  /// Settles when no write of this device waits for the server; a seam for
  /// tests, since the fake Firestore holds no pending writes.
  final Future<void> Function() _waitForPendingWrites;

  static const Duration _pendingWritesPatience = Duration(seconds: 5);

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
    try {
      final uid = requireCurrentUserId();
      if (await _stillDeleted(uid, recipe.id)) return;
      if (deletedStore.heldInProcess(uid, recipe.id)) return;
      await _doc(uid, recipe.id).set(writeMap(text));
    } catch (e) {
      AppLogger.warning(
        'Recipe page text not saved for ${recipe.id}: ${e.runtimeType}',
      );
    }
  }

  /// Whether the owner's delete of [recipeId]'s text still holds back a write.
  /// An id this process put on the list does until the server answers. One
  /// left from an earlier process is looked at only once this device has no
  /// write waiting (a queued delete would otherwise make the text look gone),
  /// and is dropped when the server then shows the text gone; while a write is
  /// still waiting, the text is still there, or the server cannot be read, the
  /// id stays.
  Future<bool> _stillDeleted(String uid, String recipeId) async {
    if (!await deletedStore.contains(uid, recipeId)) return false;
    if (deletedStore.heldInProcess(uid, recipeId)) return true;
    try {
      await _waitForPendingWrites().timeout(_pendingWritesPatience);
      final snap = await _doc(
        uid,
        recipeId,
      ).get(const GetOptions(source: Source.server));
      // A delete asked for while this was reading must not lose its entry.
      if (snap.exists || deletedStore.heldInProcess(uid, recipeId)) return true;
      await deletedStore.remove(uid, recipeId);
      return false;
    } catch (e) {
      AppLogger.warning(
        'Deleted page text not checked on the server for $recipeId: '
        '${e.runtimeType}',
      );
      return true;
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
    try {
      final uid = requireCurrentUserId();
      await deletedStore.add(uid, recipeId);
      final write = _doc(uid, recipeId).delete();
      // Cleared only on the server's answer, however late it comes; a refused
      // delete keeps the id, so no text is written for it meanwhile.
      unawaited(
        write.then((_) => deletedStore.remove(uid, recipeId), onError: (_) {}),
      );
      await awaitOrLeaveQueued(write, what: 'recipe source text delete');
      return true;
    } catch (e) {
      AppLogger.warning(
        'Recipe page text not deleted for $recipeId: ${e.runtimeType}',
      );
      return false;
    }
  }
}
