// lib/services/unified/operations/modules/comment_reactions_system.dart

import 'package:butlery/repositories/firebase/modules/comment_reactions_module.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/utils/log_sanitizer.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:get_it/get_it.dart';

/// Focused module for comment emoji reactions.
/// Handles toggling emoji reactions on comments using atomic Firestore
/// array operations. Each reaction type stores a list of user IDs
/// under `reactions.<emoji>` in the comment document.
class CommentReactionsSystem {
  static FirestoreRepository get _firestoreRepository =>
      GetIt.instance<FirestoreRepository>();

  /// Toggle an emoji reaction on a comment.
  /// Adds the user if not present, removes if already reacted.
  /// Uses FieldValue.arrayUnion/arrayRemove for atomic updates.
  static Future<bool> toggleCommentReaction({
    required String commentId,
    required String recipeId,
    required String userId,
    required String emoji,
  }) async {
    try {
      AppLogger.info(
        'Toggling reaction "$emoji" on comment $commentId for user ${userId.maskedUserId}',
      );

      await CommentReactionsModule(
        _firestoreRepository,
      ).toggle(commentId, userId, emoji);
      return true;
    } catch (e) {
      AppLogger.error('Failed to toggle comment reaction', e);
      return false;
    }
  }

  /// Get all reactions for a comment.
  /// Returns a map of emoji key to list of user IDs.
  static Future<Map<String, List<String>>> getCommentReactions({
    required String commentId,
  }) async {
    try {
      return await CommentReactionsModule(_firestoreRepository).read(commentId);
    } catch (e) {
      AppLogger.error('Failed to get comment reactions', e);
      return {};
    }
  }
}
