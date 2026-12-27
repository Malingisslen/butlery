/// BUT-2690: which personal tags have been deleted from under a recipe, so a
/// save made from an older copy does not put them back.
///
/// Deleting or merging a tag takes it off every recipe without raising `rev`,
/// so such a save is not refused as a conflict. The write that takes the tag
/// off therefore also leaves its id on the recipe, and every save takes the ids
/// left there out of what it writes. A deleted tag's id is never used again.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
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
  /// deleted, with the tag a merged one went into, and with each tag named as
  /// the server's copy has it: a rename reaches the recipes without raising
  /// `rev`, so an older copy would write the old name back (BUT-2715).
  ///
  /// The tag document goes after the recipes, so a delete that stopped halfway
  /// leaves a marked tag the user still has and may put back. [exists] is
  /// asked about each marked tag [recipe] holds, and one still there is kept.
  /// Null from it means nobody could say: the mark then holds, and the tag a
  /// merged one went into stays.
  static Future<Recipe> takenOff(
    Recipe recipe,
    Map<String, dynamic> data,
    DocumentReference<Map<String, dynamic>> ref,
    Future<bool?> Function(DocumentReference<Map<String, dynamic>> tag) exists,
  ) async {
    final core = data['core'];
    final onServer = {
      if (core is Map)
        for (final map in _maps(core['personalTags']))
          if (map['tagId'] case final String id)
            id: RecipePersonalTag.fromMap(Map<String, dynamic>.from(map)),
    };
    recipe = _named(recipe, {
      for (final tag in onServer.values) tag.tagId: tag.name,
    });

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
            !(tags != null && await exists(tags.doc(id)) == true))
          id,
    };
    if (gone.isEmpty) return recipe;

    final kept = [
      for (final id in ids)
        if (!gone.contains(id)) id,
    ];
    final targets = {for (final id in gone) ?_endOf(id, into)}..removeAll(kept);
    final merged = [
      for (final id in targets)
        if (onServer.containsKey(id) ||
            tags == null ||
            await exists(tags.doc(id)) != false)
          id,
    ];
    return recipe.copyWith(
      personalTagIds: [...kept, ...merged],
      personalTags: recipe.core.personalTags == null
          ? null
          : [
              for (final tag in recipe.core.personalTags!)
                if (!gone.contains(tag.tagId)) tag,
              // A tag without a known name carries its id as name.
              for (final id in merged)
                onServer[id] ?? RecipePersonalTag.manual(tagId: id, name: id),
            ],
      // A new time would make a repeated send look like an edit.
      updatedAt: recipe.updatedAt,
    );
  }

  /// [recipe] with only the tags [names] holds, by id, under those names: what
  /// a recipe from the trash or a backup keeps of tags that may have been
  /// deleted or renamed since.
  static Recipe onlyExisting(Recipe recipe, Map<String, String> names) {
    final ids = recipe.core.personalTagIds;
    final tags = recipe.core.personalTags;
    final held = {...?ids, for (final tag in tags ?? const []) tag.tagId};
    if (held.isEmpty) return recipe;
    if (held.every(names.containsKey)) return _named(recipe, names);
    return _named(
      recipe.copyWith(
        personalTagIds: ids?.where(names.containsKey).toList(),
        personalTags: tags?.where((t) => names.containsKey(t.tagId)).toList(),
        updatedAt: recipe.updatedAt,
      ),
      names,
    );
  }

  static Recipe _named(Recipe recipe, Map<String, String> names) {
    final tags = recipe.core.personalTags;
    if (tags == null) return recipe;
    final named = withNames(tags, names);
    if (identical(named, tags)) return recipe;
    return recipe.copyWith(personalTags: named, updatedAt: recipe.updatedAt);
  }

  /// [tags] under the names [names] has for them, by id; [tags] itself when
  /// nothing changes. An empty name says nothing.
  static List<RecipePersonalTag> withNames(
    List<RecipePersonalTag> tags,
    Map<String, String> names,
  ) {
    String nameOf(RecipePersonalTag tag) {
      final name = names[tag.tagId].orEmpty();
      return name.isEmpty ? tag.name : name;
    }

    return tags.every((tag) => nameOf(tag) == tag.name)
        ? tags
        : [for (final tag in tags) tag.withName(nameOf(tag))];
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
