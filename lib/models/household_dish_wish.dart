/// A dish someone in the household wishes for (hushållet del 6), stored at
/// `households/{hid}/dish_wishes/{recipeOwnerId}_{recipeId}`.
library;

import 'package:butlery/core/utils/serialization_utils.dart';

/// One wished dish and the hearts it has. The document id is the recipe
/// owner's uid and the recipe id, so a household holds one wish per recipe
/// and two people wishing for the same dish heart the same document.
class HouseholdDishWish {
  /// The most wishes a household holds; `onHouseholdDishWishCreated` deletes
  /// a new one above it.
  static const int cap = 30;

  /// How long a wish is shown and placed. The weekly family sweep deletes
  /// older ones (`purgeOldHouseholdDishWishes`).
  static const Duration maxAge = Duration(days: 28);

  /// The rules' bounds on the text and the lists.
  static const int maxTitleLength = 200;
  static const int maxVotes = 30;
  static const int maxProfiles = 10;
  static const int maxContributors = 50;

  final String id;
  final String recipeId;
  final String recipeOwnerId;

  /// Kept on the wish: the recipe may not be readable by every member.
  final String recipeTitle;

  /// Who wished for it first. Null once that person left the household or
  /// erased their account; the wish stays for the others.
  final String? proposedBy;

  /// Account members who gave it a heart.
  final List<String> votedInBy;

  /// Diner profiles (children without an account) an adult gave a heart for.
  final List<String> forProfileIds;

  /// Everyone who wrote to the wish, kept so erasure can find it.
  final List<String> contributorUserIds;

  /// Null only while the server timestamp of a fresh write is pending.
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const HouseholdDishWish({
    required this.id,
    required this.recipeId,
    required this.recipeOwnerId,
    required this.recipeTitle,
    this.proposedBy,
    this.votedInBy = const [],
    this.forProfileIds = const [],
    this.contributorUserIds = const [],
    this.createdAt,
    this.updatedAt,
  });

  /// The document id the rules require: `{recipeOwnerId}_{recipeId}`.
  static String idFor(String recipeOwnerId, String recipeId) =>
      '${recipeOwnerId}_$recipeId';

  int get heartCount => votedInBy.length + forProfileIds.length;

  bool hasHeartFrom(String userId) => votedInBy.contains(userId);

  /// Whether the wish is still shown and placed at [now]. A wish whose
  /// creation time is still pending was just written, so it counts as new.
  bool isFresh(DateTime now) {
    final created = createdAt;
    return created == null || now.difference(created) <= maxAge;
  }

  /// [wishes] in the order they are shown and placed: most hearts first,
  /// then the oldest, then by id so the order never depends on the read.
  static List<HouseholdDishWish> ordered(Iterable<HouseholdDishWish> wishes) {
    final list = wishes.toList();
    list.sort((a, b) {
      final hearts = b.heartCount.compareTo(a.heartCount);
      if (hearts != 0) return hearts;
      final aAt = a.createdAt, bAt = b.createdAt;
      if (aAt != null && bAt != null) {
        final age = aAt.compareTo(bAt);
        if (age != 0) return age;
      } else if (aAt != bAt) {
        // A pending creation time is the newest wish.
        return aAt == null ? 1 : -1;
      }
      return a.id.compareTo(b.id);
    });
    return list;
  }

  static String clampTitle(String title) => title.length > maxTitleLength
      ? title.substring(0, maxTitleLength)
      : title;

  factory HouseholdDishWish.fromMap(String id, Map<String, dynamic> data) =>
      HouseholdDishWish(
        id: id,
        recipeId: SerializationUtils.safeString(data, 'recipeId'),
        recipeOwnerId: SerializationUtils.safeString(data, 'recipeOwnerId'),
        recipeTitle: SerializationUtils.safeString(data, 'recipeTitle'),
        proposedBy: SerializationUtils.safeNullableString(data, 'proposedBy'),
        votedInBy: SerializationUtils.safeStringList(data, 'votedInBy'),
        forProfileIds: SerializationUtils.safeStringList(data, 'forProfileIds'),
        contributorUserIds: SerializationUtils.safeStringList(
          data,
          'contributorUserIds',
        ),
        createdAt: SerializationUtils.safeDateTime(data, 'createdAt'),
        updatedAt: SerializationUtils.safeDateTime(data, 'updatedAt'),
      );
}
