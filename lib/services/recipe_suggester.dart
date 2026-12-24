import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/services/unified/friends/friends_service_roles.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

/// Who made a suggestion. [name] is empty when it is not known.
typedef RecipeSuggester = ({String name, String? avatarUrl, bool isFriend});

/// Finds [uid] among the user's friends or, for someone invited through a group
/// (BUT-2660), by their profile. The uid is pinned to its writer by
/// firestore.rules; no name the suggester typed is ever read.
Future<RecipeSuggester> findRecipeSuggester(
  String uid, {
  FriendsReader? friends,
  ProfileDirectory? profiles,
}) async {
  final friend = friends?.friendByUid(uid);
  if (friend != null) {
    return (
      name: friend.displayName.trim(),
      avatarUrl: friend.avatarUrl,
      isFriend: true,
    );
  }
  const unknown = (name: '', avatarUrl: null, isFriend: false);
  if (friends?.blockedUsers.contains(uid) ?? false) return unknown;
  try {
    final profile = await profiles?.getUserProfile(uid);
    if (profile == null || profile.isHidden) return unknown;
    return (
      name: profile.displayName.trim(),
      avatarUrl: profile.avatarUrl,
      isFriend: false,
    );
  } catch (e) {
    AppLogger.warning('Name of a suggester not read: ${e.runtimeType}');
    return unknown;
  }
}
