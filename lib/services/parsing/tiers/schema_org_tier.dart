import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:clock/clock.dart';
import 'package:html/dom.dart' show Document;
import 'package:html/parser.dart' as html_parser;
import 'package:html_unescape/html_unescape.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/models/nutrition_info.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/tier_result.dart';
import 'package:butlery/services/import/parsers/line_role.dart';
import 'package:butlery/services/import/parsers/never_food_rows.dart';
import 'package:butlery/services/parsing/heading_food.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/tiers/parsing_tier.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/utils/recipe_html_headings.dart';
import 'package:butlery/utils/recipe_scraper.dart';

/// Tier 1: Schema.org JSON-LD and Microdata extraction.
///
/// This tier wraps the existing RecipeScraper to extract structured
/// data from HTML content. It's the fastest and most reliable tier
/// for websites that implement schema.org Recipe markup.
class SchemaOrgTier extends ParsingTier with QualityScoring {
  static final _unescape = HtmlUnescape();
  final IngredientParsingStrategy _ingredientStrategy;

  final FeatureFlagService? Function() _getFeatureFlags;

  final Set<String>? Function()? _knownIngredients;

  SchemaOrgTier({
    IngredientParsingStrategy? ingredientStrategy,
    required FeatureFlagService? Function() getFeatureFlags,
    Set<String>? Function()? knownIngredients,
  }) : _ingredientStrategy = ingredientStrategy ?? IngredientParsingStrategy(),
       _getFeatureFlags = getFeatureFlags,
       _knownIngredients = knownIngredients;

  @override
  FeatureFlagService? Function() get featureFlagsSource => _getFeatureFlags;

  static const tierIdentifier = 'SchemaOrg';

  @override
  String get tierName => tierIdentifier;

  @override
  int get priority => 1;

  @override
  Duration get defaultTimeout => const Duration(seconds: 5);

  @override
  double get minQualityScore => 0.0;

  @override
  bool shouldSkip(ParsingContext context) {
    // Only works for URL sources with HTML content
    if (context.source != ImportSource.url) return true;
    if (context.sanitizedContent.isEmpty) return true;

    // Skip if content doesn't look like HTML
    if (!context.sanitizedContent.contains('<')) return true;

    return false;
  }

  @override
  Future<TierResult> parse(ParsingContext context) async {
    final stopwatch = Stopwatch()..start();

    // Use existing RecipeScraper with detailed result
    final page = html_parser.parse(context.sanitizedContent);
    final extraction = extractRecipeFromDocument(page);

    if (extraction.data == null) {
      if (extraction.hadStructuredData) {
        return TierResult.failure(
          tierName: tierName,
          reason: TierFailureReason.parseError,
          duration: stopwatch.elapsed,
        );
      }
      return TierResult.noData(
        tierName: tierName,
        duration: stopwatch.elapsed,
      );
    }

    final data = extraction.data!;

    // Cache JSON-LD data in context for other tiers
    context.jsonLdData = data;

    // Convert schema.org data to ParsedRecipe
    final recipe = await _convertToRecipe(data, context, page);

    if (recipe == null) {
      return TierResult.failure(
        tierName: tierName,
        reason: TierFailureReason.parseError,
        duration: stopwatch.elapsed,
      );
    }

    return TierResult.success(
      tierName: tierName,
      recipe: recipe,
      duration: stopwatch.elapsed,
    );
  }

  /// Convert schema.org data to ParsedRecipe.
  Future<ParsedRecipe?> _convertToRecipe(
    Map<String, dynamic> data,
    ParsingContext context,
    Document page,
  ) async {
    // Extract title
    final title = _extractTitle(data);
    if (!title.hasValue) return null;

    // Extract portions
    final recipeYield = readYield(
      data['recipeYield'],
      max: ParsingTier.kMaxPortions,
    );

    // Extract ingredients
    final ingredients = await _extractIngredients(data, context, page);

    // Extract instructions
    final sections = <String>[];
    final instructions = _extractInstructions(data, page, sections);

    // Extract time
    final totalTime = _extractTotalTime(data);
    final prepTime = _extractPrepTime(data);
    final cookTime = _extractCookTime(data);

    // Extract new Schema.org fields
    final cuisine = _extractCuisine(data);
    final category = _extractCategory(data);
    final difficulty = _extractDifficulty(data);
    final nutrition = _extractNutrition(data);

    // Extract image
    final imageUrl = _extractImageUrl(data);

    // Extract description
    final description = _extractDescription(data);

    // Create metadata
    final metadata = ParseMetadata(
      source: context.source,
      domain: context.domain,
      sourceUrl: context.sourceUrl,
      parserVersion: context.parserVersion,
      timestamp: clock.now(),
      totalParseTime: context.elapsed,
      tierResults: const [],
    );

    return ParsedRecipe(
      title: title,
      portions: recipeYield.portions != null
          ? FieldResult.success(recipeYield.portions!)
          : FieldResult.failed('No portions found'),
      yieldText: recipeYield.makes,
      ingredients: ingredients,
      instructions: instructions,
      instructionSections: sections.any((s) => s.isNotEmpty) ? sections : null,
      totalTime: totalTime,
      prepTime: prepTime,
      cookTime: cookTime,
      cuisine: cuisine,
      category: category,
      difficulty: difficulty,
      nutrition: nutrition,
      metadata: metadata,
      imageUrl: imageUrl,
      description: description,
    );
  }

  FieldResult<String> _extractTitle(Map<String, dynamic> data) {
    final name = data['name'];
    if (name is String && name.isNotEmpty) {
      return FieldResult.success(_unescape.convert(name.trim()));
    }

    // Fallback to headline
    final headline = data['headline'];
    if (headline is String && headline.isNotEmpty) {
      return FieldResult.success(_unescape.convert(headline.trim()));
    }

    return FieldResult.failed('No title in schema.org data');
  }

  Future<FieldResult<List<ParsedIngredient>>> _extractIngredients(
    Map<String, dynamic> data,
    ParsingContext context,
    Document page,
  ) async {
    final rawIngredients = _rowTexts(data['recipeIngredient']).toList();

    if (rawIngredients.isEmpty) {
      return FieldResult.failed('No ingredients in schema.org data');
    }

    final rawLines = rawIngredients
        .map((s) => _stripPriceAnnotation(decodeHtmlEntities(s).trim()))
        .where((s) => s.isNotEmpty)
        .toList();

    // Conservative heading pre-scan: some sites emit component headings
    // ("Deg:", "Fyllning:") as their own recipeIngredient entries. Pull those
    // out as section context so they don't become phantom ingredients, and
    // stamp the group onto the lines that follow. Fail-open: every uncertain
    // line stays an ingredient (a false heading would drop an allergen-bearing
    // line from tagging — the one direction we must never err).
    final (lines, sections) = _splitHeadings(rawLines, page);

    final parsed = await _ingredientStrategy.parseLines(
      lines,
      ocrCorrection: context.isOcrSource,
    );
    return _applySections(parsed, sections);
  }

  /// The rows of a recipeIngredient value. Schema.org says a list of strings;
  /// one string with a row per line, an object with the row as its name, and a
  /// list inside the list are read too, since an entry left out here is gone
  /// without a trace (BUT-2699).
  static Iterable<String> _rowTexts(Object? value, {int depth = 0}) sync* {
    if (depth > _maxRowDepth) return;
    if (value is String) {
      // Inside a list a line break is only how the page is laid out.
      yield* depth == 0 ? value.split(_lineBreak) : [value];
    } else if (value is List) {
      for (final entry in value) {
        yield* _rowTexts(entry, depth: depth + 1);
      }
    } else if (value is Map) {
      final rows = value['itemListElement'];
      final text = value['text'] ?? value['name'] ?? value['item'];
      if (text is String || rows == null) {
        yield* _rowTexts(text, depth: depth + 1);
      }
      if (rows != null) yield* _rowTexts(rows, depth: depth + 1);
    }
  }

  static final _lineBreak = RegExp(r'[\r\n]+');

  /// The page writes the data, so how deep it nests is not ours to trust.
  static const _maxRowDepth = 6;

  /// Splits a flat recipeIngredient list into (ingredient lines, per-line
  /// section labels). Heading entries are set as the current group for
  /// subsequent lines. A trailing heading (no ingredient follows) is dropped
  /// entirely — it groups nothing.
  (List<String>, List<String?>) _splitHeadings(
    List<String> rawLines,
    Document page,
  ) {
    // The kill switch turns off GROUPING. A block title or a word that is
    // never food leaves the list on both sides of it.
    if (!isSectionCaptureEnabled) {
      final entries = [
        for (final line in rawLines)
          if (LineRoles.of(line) case final role
              when role.kind != LineRoleKind.blockMarker &&
                  !NeverFoodRows.matches(line))
            role.kind == LineRoleKind.ingredient ? role.label! : line,
      ];
      return (entries, const <String?>[]);
    }
    final lines = <String>[];
    final sections = <String?>[];
    final onPage = _pageHeadings(page, rawLines);
    String? current;
    for (final (i, line) in rawLines.indexed) {
      // Skipped here and not before the loop: [_pageHeadings] compares a
      // heading with the entry right above it on the page.
      if (NeverFoodRows.isUtensil(line)) continue;
      final role = LineRoles.of(line);
      switch (role.kind) {
        case LineRoleKind.blockMarker:
          current = null;
        case LineRoleKind.heading:
          current = role.label;
        case LineRoleKind.ingredient:
          // BUT-1714/BUT-2242: the row re-enters WITHOUT its colon — lookup
          // strips no punctuation, so "Mjöl:" would query `mjol:` and leave
          // the row unmatched.
          lines.add(role.label!);
          sections.add(current);
        case LineRoleKind.undecided:
          if (onPage.contains(i)) {
            current = line;
            // A heading whose food no row repeats also stays a row: tagging
            // reads only the rows, so "Räkor" would become free of shellfish.
            final group = _group(rawLines, i, onPage);
            final known = _knownIngredients?.call();
            if (headingFoodIsInRows(line, group, known: known) ||
                headingNamesOnlyItsRows(line, group, known: known)) {
              break;
            }
          }
          lines.add(line);
          sections.add(current);
      }
    }
    return (lines, sections);
  }

  /// The entries under the heading at [index], up to the next heading.
  Iterable<String> _group(
    List<String> lines,
    int index,
    Set<int> onPage,
  ) sync* {
    for (var i = index + 1; i < lines.length && !onPage.contains(i); i++) {
      final kind = LineRoles.of(lines[i]).kind;
      if (kind == LineRoleKind.heading || kind == LineRoleKind.blockMarker) {
        return;
      }
      yield lines[i];
    }
  }

  /// Entries the page itself draws as group headings (BUT-2621). Each must
  /// also pass the shared rule for a colon-terminated heading.
  Set<int> _pageHeadings(Document page, List<String> lines) => {
    for (final i in entriesShownAsHeadings(page, lines))
      if (LineRoles.of('${lines[i]}:').kind == LineRoleKind.heading) i,
  };

  /// Stamps detected groups onto the parsed ingredients, index-aligned.
  /// Fails open on any length mismatch (a parser that merged/dropped lines):
  /// a wrong section is worse than none. Only non-null groups are stamped.
  FieldResult<List<ParsedIngredient>> _applySections(
    FieldResult<List<ParsedIngredient>> ingredients,
    List<String?> sections,
  ) {
    final parsed = ingredients.value;
    if (parsed == null ||
        sections.isEmpty ||
        sections.length != parsed.length ||
        sections.every((s) => s == null)) {
      return ingredients;
    }
    final stamped = [
      for (var i = 0; i < parsed.length; i++)
        sections[i] == null
            ? parsed[i]
            : parsed[i].copyWith(section: sections[i]),
    ];
    return FieldResult(
      value: stamped,
      confidence: ingredients.confidence,
      failureReason: ingredients.failureReason,
    );
  }

  FieldResult<List<String>> _extractInstructions(
    Map<String, dynamic> data,
    Document page,
    List<String> sections,
  ) {
    final rawInstructions = data['recipeInstructions'];

    if (rawInstructions == null) {
      return FieldResult.failed('No instructions in schema.org data');
    }

    final instructions = <String>[];

    if (rawInstructions is String) {
      // Single string, split by newlines or periods
      final lines = decodeHtmlEntities(rawInstructions)
          .split(RegExp(r'\n+|(?<=[.!?])\s+'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
      instructions.addAll(lines);
    } else if (rawInstructions is List || rawInstructions is Map) {
      final labels = <String>[];
      final steps = recipeInstructionTexts(rawInstructions, sections: labels);
      final headings = isSectionCaptureEnabled
          ? _pageHeadings(page, steps)
          : const <int>{};
      var inlineHeading = '';
      for (final (i, step) in steps.indexed) {
        if (headings.contains(i)) {
          inlineHeading = step;
          continue;
        }
        if (_portionCalculator.hasMatch(step)) continue;
        instructions.add(step);
        sections.add(labels[i].isEmpty ? inlineHeading : labels[i]);
      }
    }

    if (instructions.isEmpty) {
      return FieldResult.failed('Could not parse instructions');
    }

    // Clean up numbered prefixes if present
    final cleaned = instructions.map((s) {
      return s.replaceFirst(RegExp(r'^\d+[\.\)]\s*'), '');
    }).toList();

    return FieldResult.success(cleaned);
  }

  /// What a site tells the reader about its own portion buttons.
  static final _portionCalculator = RegExp(
    r'när du ändrar antalet portioner',
    caseSensitive: false,
  );

  FieldResult<Duration> _extractTotalTime(Map<String, dynamic> data) {
    // Check totalTime, then cookTime + prepTime
    final totalTime = data['totalTime'];
    if (totalTime is String) {
      final duration = _parseIsoDuration(totalTime);
      if (duration != null && duration.inMinutes > 0) {
        return FieldResult.success(duration);
      }
    }

    // Try combining prepTime and cookTime
    final prepTime = data['prepTime'];
    final cookTime = data['cookTime'];

    Duration combined = Duration.zero;

    if (prepTime is String) {
      final prep = _parseIsoDuration(prepTime);
      if (prep != null) combined += prep;
    }

    if (cookTime is String) {
      final cook = _parseIsoDuration(cookTime);
      if (cook != null) combined += cook;
    }

    if (combined.inMinutes > 0) {
      return FieldResult.mediumConfidence(
        combined,
        'Calculated from prep + cook time',
      );
    }

    return FieldResult.failed('No time in schema.org data');
  }

  /// Parse ISO 8601 duration format (PT30M, PT1H30M, etc.)
  Duration? _parseIsoDuration(String iso) {
    // Handle common formats: PT30M, PT1H30M, PT1H, P0DT1H30M
    final regex = RegExp(
      r'P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?',
      caseSensitive: false,
    );

    final match = regex.firstMatch(iso);
    if (match == null) return null;

    final days = int.tryParse(match.group(1).orEmpty()) ?? 0;
    final hours = int.tryParse(match.group(2).orEmpty()) ?? 0;
    final minutes = int.tryParse(match.group(3).orEmpty()) ?? 0;
    final seconds = int.tryParse(match.group(4).orEmpty()) ?? 0;

    if (days == 0 && hours == 0 && minutes == 0 && seconds == 0) {
      return null;
    }

    return Duration(
      days: days,
      hours: hours,
      minutes: minutes,
      seconds: seconds,
    );
  }

  FieldResult<Duration> _extractPrepTime(Map<String, dynamic> data) {
    final prepTime = data['prepTime'];
    if (prepTime is String) {
      final duration = _parseIsoDuration(prepTime);
      if (duration != null && duration.inMinutes > 0) {
        return FieldResult.success(duration);
      }
    }
    return FieldResult.failed('No prep time in schema.org data');
  }

  FieldResult<Duration> _extractCookTime(Map<String, dynamic> data) {
    final cookTime = data['cookTime'];
    if (cookTime is String) {
      final duration = _parseIsoDuration(cookTime);
      if (duration != null && duration.inMinutes > 0) {
        return FieldResult.success(duration);
      }
    }
    return FieldResult.failed('No cook time in schema.org data');
  }

  FieldResult<String> _extractCuisine(Map<String, dynamic> data) {
    final cuisine = data['recipeCuisine'];
    if (cuisine is String && cuisine.trim().isNotEmpty) {
      return FieldResult.success(_sanitizeString(cuisine.trim(), 100));
    }
    if (cuisine is List && cuisine.isNotEmpty) {
      final first = cuisine.first;
      if (first is String && first.trim().isNotEmpty) {
        return FieldResult.success(_sanitizeString(first.trim(), 100));
      }
    }
    return FieldResult.failed('No cuisine in schema.org data');
  }

  FieldResult<String> _extractCategory(Map<String, dynamic> data) {
    final category = data['recipeCategory'];
    if (category is String && category.trim().isNotEmpty) {
      return FieldResult.success(_sanitizeString(category.trim(), 100));
    }
    if (category is List && category.isNotEmpty) {
      final first = category.first;
      if (first is String && first.trim().isNotEmpty) {
        return FieldResult.success(_sanitizeString(first.trim(), 100));
      }
    }
    return FieldResult.failed('No category in schema.org data');
  }

  FieldResult<String> _extractDifficulty(Map<String, dynamic> data) {
    // Schema.org doesn't have a standard difficulty field, but some sites use it
    final difficulty = data['difficulty'] ?? data['proficiencyLevel'];
    if (difficulty is String && difficulty.trim().isNotEmpty) {
      return FieldResult.success(_sanitizeString(difficulty.trim(), 100));
    }
    return FieldResult.failed('No difficulty in schema.org data');
  }

  FieldResult<NutritionInfo> _extractNutrition(Map<String, dynamic> data) {
    final nutrition = data['nutrition'];
    if (nutrition is Map<String, dynamic>) {
      final info = NutritionInfo.fromSchemaOrg(nutrition);
      if (!info.isEmpty) {
        return FieldResult.success(info);
      }
    }
    if (nutrition is Map) {
      final info = NutritionInfo.fromSchemaOrg(
        Map<String, dynamic>.from(nutrition),
      );
      if (!info.isEmpty) {
        return FieldResult.success(info);
      }
    }
    return FieldResult.failed('No nutrition in schema.org data');
  }

  /// Sanitize external string: unescape HTML entities, strip tags, cap length.
  String _sanitizeString(String input, int maxLength) {
    var s = _unescape.convert(input);
    // Strip HTML tags
    s = s.replaceAll(RegExp(r'<[^>]*>'), '');
    return s.length > maxLength ? s.substring(0, maxLength) : s;
  }

  String? _extractImageUrl(Map<String, dynamic> data) {
    final image = data['image'];

    if (image is String && image.startsWith('http')) {
      return image;
    }

    if (image is List && image.isNotEmpty) {
      final first = image.first;
      if (first is String && first.startsWith('http')) {
        return first;
      }
      if (first is Map && first['url'] is String) {
        return first['url'] as String;
      }
    }

    if (image is Map && image['url'] is String) {
      return image['url'] as String;
    }

    return null;
  }

  String? _extractDescription(Map<String, dynamic> data) {
    final description = data['description'];
    if (description is String && description.trim().isNotEmpty) {
      return description.trim();
    }
    return null;
  }

  /// Strips price annotations like "($0.18)", "$7.95*" from ingredient text.
  static String _stripPriceAnnotation(String s) {
    // Remove any dollar-amount pattern (with optional trailing asterisks)
    var cleaned = s.replaceAll(RegExp(r'\s*\$[\d.,]+\*{0,2}'), '');
    // Remove standalone empty parens left behind: "()"
    cleaned = cleaned.replaceAll(RegExp(r'\s*\(\s*\)'), '');
    // Clean up dangling comma before closing paren: "(foo, )" → "(foo)"
    cleaned = cleaned.replaceAll(RegExp(r',\s*\)'), ')');
    return cleaned.trim();
  }
}
