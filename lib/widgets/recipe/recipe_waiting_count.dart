import 'package:butlery/models/recipe_comment.dart';

/// How many things wait for the recipe's owner: suggestions, an open share
/// request and comments by others written after the owner last had the
/// comments open.
class RecipeWaitingCount {
  const RecipeWaitingCount._();

  /// A null [lastSeen] counts no comment: the first visit sets the marker, so an
  /// old thread on a recipe the owner has not opened before is not "unread".
  static int of({
    required int suggestions,
    required bool shareRequestPending,
    required List<RecipeComment> comments,
    required String? ownUserId,
    required DateTime? lastSeen,
  }) {
    return suggestions +
        (shareRequestPending ? 1 : 0) +
        unreadComments(comments, ownUserId: ownUserId, lastSeen: lastSeen);
  }

  static int unreadComments(
    List<RecipeComment> comments, {
    required String? ownUserId,
    required DateTime? lastSeen,
  }) {
    if (lastSeen == null) return 0;
    return comments
        .where(
          (c) =>
              !c.isDeleted &&
              c.authorId != ownUserId &&
              c.createdAt.isAfter(lastSeen),
        )
        .length;
  }
}
