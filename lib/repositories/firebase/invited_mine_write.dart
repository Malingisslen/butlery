import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/models/tagging/recipe_personal_tag.dart';

/// The updates an invited person may make to their copy of someone else's
/// recipe, `users/{uid}/invited_recipes/{copyId}`, whose rule admits `mine`
/// and nothing else.
///
/// Each names single fields under `mine` and never the whole map: two phones
/// offline at once then each keep their change, and a count is added to rather
/// than replaced. The rule wants all five keys on the document after the
/// write; the server puts them there when the copy is made.
abstract final class InvitedMineWrite {
  /// As the rule counts them.
  static const int maxPersonalTags = 100;

  static Map<String, Object?> favorite({required bool isFavorite}) => {
    'mine.isFavorite': isFavorite,
  };

  static Map<String, Object?> personalTags(List<RecipePersonalTag> tags) {
    final byId = {for (final tag in tags) tag.tagId: tag};
    if (byId.length > maxPersonalTags) {
      throw ArgumentError.value(
        byId.length,
        'tags',
        'more than the rule takes',
      );
    }
    return {
      'mine.personalTagIds': byId.keys.toList(),
      'mine.personalTags': [for (final tag in byId.values) tag.toMap()],
    };
  }

  /// One more time cooked. [lastCookedAt] is null when a later one is already
  /// recorded and should stand.
  static Map<String, Object?> cooked({DateTime? lastCookedAt}) => {
    'mine.cookCount': FieldValue.increment(1),
    if (lastCookedAt != null)
      'mine.lastCookedAt': Timestamp.fromDate(lastCookedAt),
  };

  /// Undoes [cooked]; [lastCookedAt] is the date that stood before it.
  static Map<String, Object?> uncooked({required DateTime? lastCookedAt}) => {
    'mine.cookCount': FieldValue.increment(-1),
    'mine.lastCookedAt': lastCookedAt == null
        ? null
        : Timestamp.fromDate(lastCookedAt),
  };
}
