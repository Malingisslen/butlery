import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/utils/stored_display_name.dart';
import 'package:butlery/models/social_request.dart';

/// The request a tap on "X wants to see your recipe" is about: the newest one
/// still open for [recipeId], or null when there is none left to answer
/// (BUT-2662).
///
/// The name on it is the sender's profile name from [nameOf], the one the
/// notice showed. The name stored on the request was written by the sender's
/// own app, so a request could pose as someone else.
Future<SocialRequest?> findTappedShareRequest(
  String recipeId, {
  required Future<List<SocialRequest>> Function(String recipeId) pendingFor,
  required bool Function(String userId) isBlocked,
  required Future<String?> Function(String userId) nameOf,
}) async {
  final open = (await pendingFor(
    recipeId,
  )).where((r) => !r.isExpired && !isBlocked(r.fromUserId));
  final request = open.firstOrNull;
  if (request == null) return null;

  return SocialRequest(
    id: request.id,
    type: request.type,
    fromUserId: request.fromUserId,
    toUserId: request.toUserId,
    status: request.status,
    sentAt: request.sentAt,
    expiresAt: request.expiresAt,
    recipeId: request.recipeId,
    recipeTitle: request.recipeTitle,
    fromUserName: storedNameOr(
      await nameOf(request.fromUserId),
      AppLocale.current.displayUnknownUser,
    ),
  );
}
