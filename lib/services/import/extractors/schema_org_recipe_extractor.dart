import 'package:butlery/models/recipe/meal_types.dart';
import 'package:clock/clock.dart';
import 'package:html_unescape/html_unescape.dart';
import 'package:uuid/uuid.dart';
import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/utils/recipe_scraper.dart';

/// Extracts Recipe objects from schema.org JSON-LD data.
class SchemaOrgRecipeExtractor {
  static const _uuid = Uuid();
  static final _unescape = HtmlUnescape();

  SchemaOrgRecipeExtractor._();

  /// Creates a Recipe from schema.org structured data.
  static Recipe createRecipe(Map<String, dynamic> data, String sourceUrl) {
    final recipeYield = extractYield(data);
    final headings = <String>[];
    final instructions = extractInstructions(data, sections: headings);
    final fromSite = RecipeCore.instructionSectionsFromRaw(
      data['instructionSections'],
    );
    final labels = headings.any((s) => s.isNotEmpty) ? headings : fromSite;
    final level = data['difficulty'] ?? data['proficiencyLevel'];
    return Recipe(
      core: RecipeCore(
        id: _uuid.v4(),
        title: extractTitle(data),
        description: extractDescription(data),
        ingredients: extractIngredients(data),
        instructions: instructions,
        instructionSections: labels?.length == instructions.length
            ? labels
            : null,
        difficulty:
            level is String && level.trim().isNotEmpty && level.length <= 100
            ? level.trim()
            : null,
        portions: recipeYield.portions,
        yieldText: recipeYield.makes,
        timeMinutes: extractTime(data),
        // A category that is not a meal type ("Kycklingrätter") is not
        // stored as one.
        mealType: MealTypes.match(extractCategory(data).orEmpty()) ?? 'Middag',
        imageUrls: extractImages(data),
        sourceUrl: sourceUrl,
        sourceAuthor: extractAuthor(data),
        createdAt: clock.now(),
        updatedAt: clock.now(),
        createdBy: '',
        prepTimeMinutes: parseDuration(data['prepTime']),
        cookTimeMinutes: parseDuration(data['cookTime']),
        cuisine: extractCuisine(data),
        nutritionInfo: extractNutrition(data),
      ),
      type: RecipeType.personal,
    );
  }

  static String extractTitle(Map<String, dynamic> data) {
    final name = data['name'];
    if (name != null && name.toString().trim().isNotEmpty) {
      return _unescape.convert(name.toString().trim());
    }
    return AppLocale.current.importedRecipeLabel;
  }

  static const maxAuthorLength = 120;

  /// The recipe's writer from schema.org `author`, which sites publish as a
  /// string, a Person/Organization object or a list of either. A bare
  /// `@id` reference into `@graph` carries no name and yields null.
  static String? extractAuthor(Map<String, dynamic> data) {
    final author = data['author'];
    final names = <String>[
      for (final entry in author is List ? author : [author])
        ?_authorName(entry),
    ];
    if (names.isEmpty) return null;
    final joined = names.toSet().join(', ');
    return joined.length <= maxAuthorLength
        ? joined
        : joined.substring(0, maxAuthorLength).trimRight();
  }

  static String? _authorName(Object? entry) {
    final raw = switch (entry) {
      final String s => s,
      final Map<dynamic, dynamic> m => m['name']?.toString(),
      _ => null,
    };
    if (raw == null) return null;
    final text = _unescape
        .convert(raw.replaceAll(RegExp('<[^>]*>'), ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.isEmpty ? null : text;
  }

  static String extractDescription(Map<String, dynamic> data) {
    final desc = data['description'];
    final raw = (desc?.toString().trim()).orEmpty();
    return raw.isNotEmpty ? _unescape.convert(raw) : '';
  }

  static List<String> extractIngredients(Map<String, dynamic> data) {
    final ingredients = data['recipeIngredient'];

    if (ingredients == null) return [];

    if (ingredients is List) {
      return ingredients
          .map((e) => _cleanIngredient(e.toString()))
          .where((e) => e.isNotEmpty && !NeverFoodRows.matches(e))
          .toList();
    }

    if (ingredients is String && ingredients.trim().isNotEmpty) {
      return [_cleanIngredient(ingredients)];
    }

    return [];
  }

  static List<String> extractInstructions(
    Map<String, dynamic> data, {
    List<String>? sections,
  }) {
    final instructions = data['recipeInstructions'];

    if (instructions == null) return [];

    if (instructions is List || instructions is Map) {
      return recipeInstructionTexts(instructions, sections: sections);
    }

    if (instructions is String && instructions.trim().isNotEmpty) {
      final decoded = decodeHtmlEntities(instructions);
      final steps = decoded
          .split(RegExp(r'\.\s+(?=[A-Z])'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();

      if (steps.length > 1) {
        return steps.map((s) => s.endsWith('.') ? s : '$s.').toList();
      }

      return [decoded.trim()];
    }

    return [];
  }

  /// Strips price annotations like "($0.18)", "$7.95*" from ingredient text.
  static String _cleanIngredient(String raw) {
    var cleaned = decodeHtmlEntities(
      raw,
    ).replaceAll(RegExp(r'\s*\$[\d.,]+\*{0,2}'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s*\(\s*\)'), '');
    cleaned = cleaned.replaceAll(RegExp(r',\s*\)'), ')');
    return cleaned.trim();
  }

  static RecipeYield extractYield(Map<String, dynamic> data) =>
      readYield(data['recipeYield']);

  static int? extractTime(Map<String, dynamic> data) {
    final duration = data['totalTime'];

    if (duration == null) {
      final prepTime = parseDuration(data['prepTime']);
      final cookTime = parseDuration(data['cookTime']);

      if (prepTime != null || cookTime != null) {
        return (prepTime ?? 0) + (cookTime ?? 0);
      }

      return null;
    }

    return parseDuration(duration);
  }

  static int? parseDuration(dynamic duration) {
    if (duration == null) return null;

    final durationStr = duration.toString().trim();

    if (!durationStr.startsWith('PT')) return null;

    int totalMinutes = 0;

    final hoursMatch = RegExp(r'(\d+)H').firstMatch(durationStr);
    if (hoursMatch != null) {
      totalMinutes += (int.tryParse(hoursMatch.group(1)!) ?? 0) * 60;
    }

    final minutesMatch = RegExp(r'(\d+)M').firstMatch(durationStr);
    if (minutesMatch != null) {
      totalMinutes += int.tryParse(minutesMatch.group(1)!) ?? 0;
    }

    return totalMinutes > 0 ? totalMinutes : null;
  }

  static String? extractCuisine(Map<String, dynamic> data) {
    final cuisine = data['recipeCuisine'];
    if (cuisine is String && cuisine.trim().isNotEmpty) {
      return _unescape.convert(cuisine.trim());
    }
    if (cuisine is List && cuisine.isNotEmpty) {
      final first = cuisine.first;
      if (first is String && first.trim().isNotEmpty) {
        return _unescape.convert(first.trim());
      }
    }
    return null;
  }

  static String? extractCategory(Map<String, dynamic> data) {
    final category = data['recipeCategory'];
    if (category is String && category.trim().isNotEmpty) {
      return _unescape.convert(category.trim());
    }
    if (category is List && category.isNotEmpty) {
      final first = category.first;
      if (first is String && first.trim().isNotEmpty) {
        return _unescape.convert(first.trim());
      }
    }
    return null;
  }

  static NutritionInfo? extractNutrition(Map<String, dynamic> data) {
    final nutrition = data['nutrition'];
    if (nutrition is Map) {
      final info = NutritionInfo.fromSchemaOrg(
        Map<String, dynamic>.from(nutrition),
      );
      return info.isEmpty ? null : info;
    }
    return null;
  }

  static List<String> extractImages(Map<String, dynamic> data) {
    final image = data['image'];

    if (image == null) return [];

    if (image is String && image.trim().isNotEmpty) {
      return [image.trim()];
    }

    if (image is List) {
      return image
          .map((e) {
            if (e is String) return e.trim();
            if (e is Map && e['url'] != null) return e['url'].toString().trim();
            return null;
          })
          .whereType<String>()
          .where((url) => url.isNotEmpty)
          .toList();
    }

    if (image is Map && image['url'] != null) {
      final url = image['url'].toString().trim();
      if (url.isNotEmpty) {
        return [url];
      }
    }

    return [];
  }
}
