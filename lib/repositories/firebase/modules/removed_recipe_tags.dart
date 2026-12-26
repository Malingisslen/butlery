/// BUT-2690: which personal tags have been deleted from under a recipe, so a
/// save made from an older copy does not put them back.
///
/// Deleting or merging a tag takes it off every recipe without raising `rev`,
/// so such a save is not refused as a conflict. The write that takes the tag
/// off therefore also leaves its id on the recipe, and every save takes the ids
/// left there out of what it writes. A deleted tag's id is never used again.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';

abstract final class RemovedRecipeTags {
  /// Top-level on the user's own recipe: `{tagId}` for a deleted tag,
  /// `{tagId, into}` for one merged into another.
  static const String field = 'removedPersonalTags';

  /// What the write that takes [tagId] off a recipe also writes.
  static Map<String, dynamic> mark(String tagId, {String? into}) => {
    field: FieldValue.arrayUnion([
      {'tagId': tagId, 'into': ?into},
    ]),
  };

  /// [recipe] without the tags the server's document [data] at [ref] says are
  /// deleted, and with the tag a merged one went into.
  ///
  /// The tag document goes after the recipes, so a delete that stopped halfway
  /// leaves a marked tag the user still has and may put back. [exists] is
  /// asked about each marked tag [recipe] holds, and one still there is kept.
  static Future<Recipe> takenOff(
    Recipe recipe,
    Map<String, dynamic> data,
    DocumentReference<Map<String, dynamic>> ref,
    Future<bool> Function(DocumentReference<Map<String, dynamic>> tag) exists,
  ) async {
    final ids = recipe.core.personalTagIds ?? const <String>[];
    final into = {
      for (final mark in _maps(data[field]))
        if (mark['tagId'] case final String id) id: mark['into'] as String?,
    };
    final tags = ref.parent.parent?.collection(
      FirestoreCollections.userPersonalTags,
    );
    final gone = <String>{
      for (final id in ids)
        if (into.containsKey(id) &&
            !(tags != null && await exists(tags.doc(id))))
          id,
    };
    if (gone.isEmpty) return recipe;

    final kept = [
      for (final id in ids)
        if (!gone.contains(id)) id,
    ];
    final merged = {for (final id in gone) ?_endOf(id, into)}..removeAll(kept);
    final core = data['core'];
    final names = {
      if (core is Map)
        for (final tag in _maps(core['personalTags']))
          tag['tagId']: tag['name'],
    };
    return recipe.copyWith(
      personalTagIds: [...kept, ...merged],
      personalTags: recipe.core.personalTags == null
          ? null
          : [
              for (final tag in recipe.core.personalTags!)
                if (!gone.contains(tag.tagId)) tag,
              // A tag without a known name carries its id as name.
              for (final id in merged)
                RecipePersonalTag.manual(
                  tagId: id,
                  name: names[id] as String? ?? id,
                ),
            ],
      // A new time would make a repeated send look like an edit.
      updatedAt: recipe.updatedAt,
    );
  }

  /// The tag [id] was merged into, through later merges; null when that one
  /// was deleted.
  static String? _endOf(String id, Map<String, String?> into) {
    final left = {...into};
    String? tag = id;
    while (left.containsKey(tag)) {
      tag = left.remove(tag);
    }
    return tag;
  }

  static Iterable<Map<dynamic, dynamic>> _maps(Object? list) =>
      list is List ? list.whereType<Map<dynamic, dynamic>>() : const [];
}
