import 'package:collection/collection.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/allergen_diet_tag.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';

/// What an invited person changed in a suggestion (BUT-2660): the fields and
/// tags the owner takes in, everything else staying the owner's.
///
/// It lies inside the suggestion's own map, beside `recipe`, because
/// firestore.rules admits no new key on the row itself.
class RecipeSuggestionChanges {
  const RecipeSuggestionChanges({
    this.fields = const {},
    this.tagsAdded = const [],
    this.tagsRemoved = const [],
  });

  static const fieldsKey = 'changedFields';
  static const tagsKey = 'tagChanges';

  static const source = 'sourceUrl';
  static const photo = 'imageUrls';

  /// In the order the form and the comparison show them.
  static const knownFields = [
    'title',
    photo,
    'portions',
    'timeMinutes',
    'mealType',
    'description',
    'ingredients',
    'instructions',
    source,
  ];

  /// Both are held when read too, since the row is written by a client.
  static const maxTags = 20;
  static const maxTagLength = 40;

  final Set<String> fields;
  final List<String> tagsAdded;
  final List<String> tagsRemoved;

  bool get isEmpty =>
      fields.isEmpty && tagsAdded.isEmpty && tagsRemoved.isEmpty;

  bool get hasTags => tagsAdded.isNotEmpty || tagsRemoved.isNotEmpty;

  /// What [edited] changes in [original], the recipe the form was opened with.
  factory RecipeSuggestionChanges.between(Recipe original, Recipe edited) {
    final before = effectiveTags(original);
    final after = effectiveTags(edited);
    return RecipeSuggestionChanges(
      fields: {
        for (final field in knownFields)
          if (_differs(field, original, edited)) field,
      },
      tagsAdded: after.difference(before).toList()..sort(),
      tagsRemoved: before.difference(after).toList()..sort(),
    );
  }

  /// The changes [suggestion] lists, or null when it lists none at all: it was
  /// then made without them and carries the recipe's whole text.
  ///
  /// A tag about an allergen or a diet is left out, so it is neither shown nor
  /// taken in whoever wrote it.
  static RecipeSuggestionChanges? of(Map<String, dynamic> suggestion) {
    final listed = suggestion[fieldsKey];
    if (listed is! List) return null;
    final tags = suggestion[tagsKey];
    return RecipeSuggestionChanges(
      fields: {
        for (final field in knownFields)
          if (listed.contains(field)) field,
      },
      tagsAdded: tags is Map ? _tags(tags['added']) : const [],
      tagsRemoved: tags is Map ? _tags(tags['removed']) : const [],
    );
  }

  Map<String, dynamic> toMap() => {
    fieldsKey: [
      for (final field in knownFields)
        if (fields.contains(field)) field,
    ],
    tagsKey: {'added': tagsAdded, 'removed': tagsRemoved},
  };

  /// [source] of a suggested recipe when it may be taken in: a web address, or
  /// empty when the source was removed.
  static bool isUsableSource(String? url) =>
      url.orEmpty().trim().isEmpty || isSafeExternalUrl(url!.trim());

  static Set<String> effectiveTags(Recipe recipe) =>
      (recipe.tagOverrides ?? const TagOverrides()).getEffectiveTags(
        recipe.tagResult?.tags ?? const {},
      );

  static List<String> _tags(Object? stored) {
    if (stored is! List) return const [];
    return stored
        .whereType<String>()
        .map((t) => t.trim())
        .where(
          (t) =>
              t.isNotEmpty &&
              t.length <= maxTagLength &&
              !isAllergenOrDietTag(t),
        )
        .toSet()
        .take(maxTags)
        .toList();
  }

  static bool _differs(String field, Recipe a, Recipe b) => switch (field) {
    'title' => a.title.trim() != b.title.trim(),
    'description' => a.description.trim() != b.description.trim(),
    'portions' => a.portions != b.portions || a.yieldText != b.yieldText,
    'timeMinutes' => a.timeMinutes != b.timeMinutes,
    'mealType' => a.mealType != b.mealType,
    'ingredients' =>
      !_same(_lines(a.ingredients), _lines(b.ingredients)) ||
          !_same(_ingredientHeadings(a), _ingredientHeadings(b)),
    'instructions' =>
      !_same(_lines(a.instructions), _lines(b.instructions)) ||
          !_same(_stepHeadings(a), _stepHeadings(b)),
    source => a.sourceUrl.orEmpty().trim() != b.sourceUrl.orEmpty().trim(),
    photo => b.imageUrls.any((url) => !a.imageUrls.contains(url)),
    _ => false,
  };

  static bool _same(List<String> a, List<String> b) =>
      const ListEquality<String>().equals(a, b);

  static List<String> _lines(List<String> lines) => [
    for (final line in lines)
      if (line.trim().isNotEmpty) line.trim(),
  ];

  static List<String> _ingredientHeadings(Recipe r) =>
      _headings([for (final i in r.structuredIngredients) i.section]);

  static List<String> _stepHeadings(Recipe r) =>
      _headings(r.core.alignedInstructionSections ?? const []);

  static List<String> _headings(List<String?> stored) {
    final headings = readHeadings(stored);
    return headings.every((h) => h.isEmpty) ? const [] : headings;
  }

  /// The heading each row stands under. A row without one of its own belongs to
  /// the heading above it, which is how the form writes it back.
  static List<String> readHeadings(List<String?> stored) {
    var current = '';
    return [
      for (final h in stored)
        current = h.orEmpty().trim().isEmpty ? current : h!.trim(),
    ];
  }
}
