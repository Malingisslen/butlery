import 'package:butlery/core/utils/external_link.dart';
import 'package:butlery/core/utils/serialization_utils.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/meal_types.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

final _linkCode = RegExp(r'^[A-Za-z0-9]{22}$');

/// Whether [value] has the shape of a recipe link's code, as `isLinkCode` in
/// `functions/src/recipes/recipe-link-store.ts`. A short link's code is
/// shorter.
bool isRecipeLinkCode(String? value) =>
    value != null && _linkCode.hasMatch(value);

/// What an open recipe link leads to (BUT-681).
class LinkedRecipe {
  /// The signed-in user's own recipe, to open as any other of theirs.
  const LinkedRecipe.own(this.recipe) : isOwn = true, photoUrl = null;

  const LinkedRecipe._shared(this.recipe, this.photoUrl) : isOwn = false;

  /// Someone else's recipe has no owner to name: `createdBy` is
  /// [RecipeOrigin.linkCreator], and the id is new each time, so neither the
  /// link's code nor the owner's recipe id is in it.
  final Recipe recipe;

  final bool isOwn;

  /// Where the owner's photo can be shown from while the link is open. Kept
  /// off [recipe], since the address holds the link's code: nothing that saves,
  /// shares or logs the recipe may carry it.
  final String? photoUrl;

  /// Reads the answer of `getLinkedRecipe`, field by field and nothing else.
  ///
  /// Throws a [FormatException] when the rows or the missing parts cannot be
  /// read: a row left out in silence would let the recipe read as free from
  /// what the row held.
  factory LinkedRecipe.fromAnswer(Map<Object?, Object?> answer) {
    final fields = <String, dynamic>{
      for (final MapEntry(:key, :value) in answer.entries)
        if (key is String) key: value,
    };
    final title = fields['title'];
    if (title is! String || title.trim().isEmpty) {
      throw const FormatException('linked recipe: title');
    }
    final ingredients = _rows(fields['ingredients'], 'ingredients');
    final steps = _rows(fields['steps'], 'steps');
    final minutes = SerializationUtils.safeNullableInt(fields, 'timeMinutes');
    final portions = SerializationUtils.safeNullableInt(fields, 'portions');
    final yieldText = fields['yieldText'];
    final photoUrl = fields['photoUrl'];
    return LinkedRecipe._shared(
      Recipe(
        core: RecipeCore(
          title: title.trim(),
          description: '',
          portions: (portions ?? 0) > 0 ? portions : null,
          yieldText: yieldText is String ? yieldText : null,
          timeMinutes: (minutes ?? 0) > 0 ? minutes : null,
          ingredients: ingredients.lines,
          structuredIngredients: StructuredIngredientDeriver.deriveAll(
            ingredients.lines,
            sections: ingredients.headings,
          ),
          instructions: steps.lines,
          instructionSections: steps.headings.any((h) => h.isNotEmpty)
              ? steps.headings
              : null,
          embeddedParts: _missingParts(fields['missingParts']),
          // The answer names none; this is what a recipe without one reads as.
          mealType: MealTypes.middag,
          sourceUrl: _source(fields['source']),
          createdBy: RecipeOrigin.linkCreator,
        ),
        type: RecipeType.personal,
      ),
      photoUrl is String && isSafeExternalUrl(photoUrl) ? photoUrl : null,
    );
  }

  static ({List<String> lines, List<String> headings}) _rows(
    Object? raw,
    String field,
  ) {
    final lines = <String>[];
    final headings = <String>[];
    if (raw is! List) throw FormatException('linked recipe: $field');
    for (final section in raw) {
      final rows = section is Map ? section['rows'] : null;
      if (rows is! List || rows.any((row) => row is! String)) {
        throw FormatException('linked recipe: $field');
      }
      final heading = (section as Map)['heading'];
      for (final row in rows.cast<String>()) {
        lines.add(row);
        headings.add(heading is String ? heading.trim() : '');
      }
    }
    return (lines: lines, headings: headings);
  }

  static List<EmbeddedPart>? _missingParts(Object? raw) {
    if (raw is! List || raw.any((name) => name is! String)) {
      throw const FormatException('linked recipe: missingParts');
    }
    // The server can give two parts the same name; the editor keys its rows
    // on it.
    final names = {for (final name in raw.cast<String>()) name.trim()};
    if (names.isEmpty) return null;
    return [
      for (final name in names)
        EmbeddedPart(
          heading: name,
          sourceTitle: name,
          status: EmbeddedPartStatus.missing,
        ),
    ];
  }

  /// The page the recipe came from, or only the site's name when the server
  /// gave no address to open.
  static String? _source(Object? raw) {
    if (raw is! Map) return null;
    final url = raw['url'];
    if (url is String && isSafeExternalUrl(url)) return url;
    final site = raw['site'];
    return site is String && site.trim().isNotEmpty ? site.trim() : null;
  }
}

/// Why a link could not be opened.
enum LinkedRecipeFailure {
  /// The server has nothing to show for the code. It never says which of the
  /// reasons it was, so neither may the app.
  gone,

  offline,

  /// The user has opened too many links in the last minute or day.
  rateLimited,

  /// Nobody is signed in.
  signedOut,

  other,
}

class LinkedRecipeException implements Exception {
  const LinkedRecipeException(this.failure);

  final LinkedRecipeFailure failure;

  @override
  String toString() => 'LinkedRecipeException(${failure.name})';
}
