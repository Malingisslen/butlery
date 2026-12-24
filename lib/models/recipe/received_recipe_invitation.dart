import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/social_request.dart';

/// An invitation to someone else's recipe that waits for the signed-in user's
/// answer (BUT-2660).
///
/// It names whose recipe it is and has no "from": a `social_requests` row that
/// came through a group is stored without `fromUserId`.
class ReceivedRecipeInvitation {
  const ReceivedRecipeInvitation({
    required this.id,
    required this.ownerId,
    required this.ownerDisplayName,
    required this.recipeId,
    required this.recipeTitle,
    required this.sentAt,
    required this.expiresAt,
    this.recipeImageUrl,
    this.timeMinutes,
    this.portions,
    this.message,
    this.viaGroupName,
  });

  /// What to accept or decline.
  final String id;

  final String ownerId;
  final String ownerDisplayName;

  /// The recipe's id at its owner's; the user cannot read it before a yes.
  final String recipeId;
  final String recipeTitle;
  final DateTime sentAt;
  final DateTime expiresAt;
  final String? recipeImageUrl;
  final int? timeMinutes;
  final int? portions;
  final String? message;

  /// The group it came through, null when the user was picked by name.
  final String? viaGroupName;

  bool get isExpired => clock.now().isAfter(expiresAt);

  /// Null when [request] is not a recipe invitation, or does not say whose
  /// recipe it is or which.
  static ReceivedRecipeInvitation? fromRequest(SocialRequest request) {
    final ownerId = request.recipeOwnerId.orEmpty();
    final recipeId = request.recipeId.orEmpty();
    if (!request.isRecipeInvitation || ownerId.isEmpty || recipeId.isEmpty) {
      return null;
    }
    return ReceivedRecipeInvitation(
      id: request.id,
      ownerId: ownerId,
      ownerDisplayName: request.fromUserName.orEmpty(),
      recipeId: recipeId,
      recipeTitle: request.recipeTitle.orEmpty(),
      sentAt: request.sentAt,
      expiresAt: request.expiresAt,
      recipeImageUrl: request.recipeImageUrl,
      timeMinutes: request.timeMinutes,
      portions: request.portions,
      message: request.message,
      viaGroupName: request.viaGroupName,
    );
  }
}
