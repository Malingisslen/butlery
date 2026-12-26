import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';

/// The part of a recipe that stays the owner's while "Samarbete" is on
/// (BUT-2607). Members read the whole recipe document and rules cannot hide
/// one field, so these are moved to the owner's own document when the recipe
/// becomes shared and back when it stops being shared.
///
/// A new [RecipeCore] field stays on the recipe, where members read it,
/// unless it is added here.
class RecipeOwnerFields {
  const RecipeOwnerFields._();

  static const _rating = 'rating';
  static const _personalTags = 'personalTags';
  static const _relatedRecipeIds = 'relatedRecipeIds';
  static const _embeddedParts = 'embeddedParts';
  static const _tagOverrides = 'tagOverrides';

  /// Kept fields that go back as they were when the recipe has no newer value.
  static const List<String> _whole = [
    _rating,
    'familyAverage',
    'familyRatingCount',
    'familyLowest',
    'ownLatestStars',
    'sourceArtefact',
    'heirloom',
    'nextWeekAt',
  ];

  /// What a menu dish leaves out besides what [sharedCore] takes off: the
  /// owner's own marks and history. `NON_DISH_KEYS` in the function
  /// `dish-creator.ts` names the same keys.
  static const Set<String> notInDish = {
    ..._whole,
    _personalTags,
    'personalTagIds',
    'personalTagVersion',
    _relatedRecipeIds,
    'showOnProfile',
    'showOnProfileChangedAt',
    'isFavorite',
    'cookCount',
    'lastCookedAt',
  };

  /// [core] as a menu other people read stores it.
  static Map<String, dynamic> dishOf(RecipeCore core) =>
      sharedCore(core)
          .copyWith(
            updatedAt: core.updatedAt,
            tagResult: core.tagResult?.withoutHousehold(),
          )
          .toFirestore()
        ..removeWhere((key, _) => notInDish.contains(key));

  /// [core] as the members read it. `personalTagIds` stays, so the owner's
  /// tag filter and a tag's deletion still find the recipe.
  static RecipeCore sharedCore(RecipeCore core) => core.copyWith(
    rating: null,
    familyAverage: null,
    familyRatingCount: null,
    familyLowest: null,
    ownLatestStars: null,
    personalTags: null,
    relatedRecipeIds: null,
    sourceArtefact: null,
    heirloom: null,
    nextWeekAt: null,
    tagOverrides: _split(core.tagOverrides).shared,
    // The status stays, so a missing part stays missing (BUT-2519).
    embeddedParts: core.embeddedParts
        ?.map((p) => p.withoutSourceLink())
        .toList(),
  );

  /// What [sharedCore] takes off [core], as Firestore stores it. Empty when
  /// there is nothing to keep.
  static Map<String, dynamic> of(RecipeCore core) {
    final stored = core.toFirestore();
    final kept = <String, dynamic>{
      for (final key in [..._whole, _personalTags, _relatedRecipeIds])
        if (stored[key] != null) key: stored[key],
      _tagOverrides: ?_split(core.tagOverrides).kept?.toJson(),
    };
    if (core.embeddedParts?.any((p) => p.sourceRecipeId != null) ?? false) {
      kept[_embeddedParts] = stored[_embeddedParts];
    }
    return kept;
  }

  /// [shared] with [kept] back. A value the recipe got while it was shared
  /// is newer and wins.
  static RecipeCore restoredTo(RecipeCore shared, Map<String, dynamic> kept) {
    final stored = shared.toFirestore();
    final keptCore = RecipeCore.fromMap(shared.id, {
      ...stored,
      ...kept,
      // A tag taken off meanwhile leaves the kept names out of step with it.
      'personalTagIds': null,
    });
    final merged = RecipeCore.fromMap(shared.id, {
      ...stored,
      for (final key in _whole) key: stored[key] ?? kept[key],
    });
    return merged.copyWith(
      updatedAt: shared.updatedAt,
      origin: shared.origin,
      personalTags: kept[_personalTags] == null
          ? shared.personalTags
          : _tags(shared, keptCore.personalTags),
      relatedRecipeIds: kept[_relatedRecipeIds] == null
          ? shared.relatedRecipeIds
          : {
              ...?keptCore.relatedRecipeIds,
              ...?shared.relatedRecipeIds,
            }.toList(),
      embeddedParts: kept[_embeddedParts] == null
          ? shared.embeddedParts
          : _parts(shared.embeddedParts, keptCore.embeddedParts),
      tagOverrides: kept[_tagOverrides] == null
          ? shared.tagOverrides
          : shared.tagOverrides?.over(keptCore.tagOverrides) ??
                keptCore.tagOverrides,
    );
  }

  /// [content]'s fields as they go over [current], whose sharing the recipe
  /// has now. Where one of the two is shared and the other is not, the owner's
  /// fields may have moved between them. Two shared versions are not told
  /// apart, so a switch between "Dela" and "Samarbete" is missed (BUT-2651).
  /// Where the recipe came from is not content: it stays as [current] has it.
  static RecipeCore coreOver(Recipe content, Recipe current) {
    if (content.type == current.type) {
      final origin = current.core.origin;
      return identical(content.core.origin, origin)
          ? content.core
          : content.core.copyWith(
              origin: origin,
              updatedAt: content.core.updatedAt,
            );
    }
    return restoredTo(
      current.type == RecipeType.collaborative
          ? sharedCore(content.core)
          : content.core,
      of(current.core),
    ).copyWith(
      updatedAt: content.core.updatedAt,
      origin: current.core.origin,
      sourceText: content.core.sourceText,
      removedPhotoUrls: content.core.removedPhotoUrls,
    );
  }

  /// [core]'s corrections on a recipe [ownerId] is to own. Only corrections on
  /// a recipe that already names [ownerId] stay their own; any other loses the
  /// times that say so, and one that names someone else brings its allergen
  /// corrections alone.
  static TagOverrides? correctionsFor(RecipeCore core, String? ownerId) {
    final creator = core.createdBy;
    if (creator == null || creator.isEmpty) {
      return core.tagOverrides?.copyWith(allergenEditedAt: const {});
    }
    return creator == ownerId
        ? core.tagOverrides
        : core.tagOverrides?.forAnotherOwner;
  }

  static ({TagOverrides? shared, TagOverrides? kept}) _split(
    TagOverrides? all,
  ) => all?.splitForSharing() ?? (shared: null, kept: null);

  /// One tag per id still on the recipe. A tag read without its name carries
  /// its id as name, which is not a newer value.
  static List<RecipePersonalTag>? _tags(
    RecipeCore shared,
    List<RecipePersonalTag>? kept,
  ) {
    final ids = shared.personalTagIds;
    if (ids == null || ids.isEmpty) return shared.personalTags;
    final byId = {
      for (final tag in kept ?? const <RecipePersonalTag>[])
        if (ids.contains(tag.tagId)) tag.tagId: tag,
      for (final tag in shared.personalTags ?? const <RecipePersonalTag>[])
        if (tag.name != tag.tagId) tag.tagId: tag,
    };
    for (final id in ids) {
      byId.putIfAbsent(id, () => RecipePersonalTag.manual(tagId: id, name: id));
    }
    return byId.values.toList();
  }

  /// The shared recipe's own parts, each with its link back where the kept
  /// one is the same part.
  static List<EmbeddedPart>? _parts(
    List<EmbeddedPart>? shared,
    List<EmbeddedPart>? kept,
  ) => shared?.map((part) {
    if (part.sourceRecipeId != null) return part;
    for (final own in kept ?? const <EmbeddedPart>[]) {
      if (own.heading == part.heading &&
          own.sourceTitle == part.sourceTitle &&
          own.status == part.status) {
        return own.copyWith(scale: part.scale);
      }
    }
    return part;
  }).toList();
}
