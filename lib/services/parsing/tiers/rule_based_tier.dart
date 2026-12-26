import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/parsing/parsed_recipe.dart';
import 'package:butlery/models/parsing/tier_result.dart';
import 'package:butlery/services/import/layout/line_reflow.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/parsers/page_text_rows.dart';
import 'package:butlery/services/import/parsers/recipe_evidence.dart';
import 'package:butlery/services/import/parsers/recipe_section_detector.dart';
import 'package:butlery/services/parsing/ingredient_parsing_strategy.dart';
import 'package:butlery/services/parsing/line_classifier/neural_line_classifier.dart';
import 'package:butlery/services/parsing/parsers/swedish_line_classifier.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';
import 'package:butlery/services/parsing/recipe_page_content.dart';
import 'package:butlery/services/parsing/sanitizers/html_sanitizer.dart';
import 'package:butlery/services/parsing/tiers/parsing_tier.dart';

/// Tier 3: Rule-based Swedish text parsing.
///
/// Uses the SwedishLineClassifier (or NeuralLineClassifier when available)
/// to parse unstructured text from Instagram, TikTok, YouTube descriptions,
/// and other social media sources. Also serves as fallback for URL content
/// that lacks structured data.
class RuleBasedTier extends ParsingTier with QualityScoring {
  final IngredientParsingStrategy _ingredientStrategy;
  final NeuralLineClassifier? _neuralClassifier;

  final FeatureFlagService? Function() _getFeatureFlags;

  RuleBasedTier({
    IngredientParsingStrategy? ingredientStrategy,
    NeuralLineClassifier? neuralClassifier,
    required FeatureFlagService? Function() getFeatureFlags,
  }) : _ingredientStrategy = ingredientStrategy ?? IngredientParsingStrategy(),
       _neuralClassifier = neuralClassifier,
       _getFeatureFlags = getFeatureFlags;

  @override
  FeatureFlagService? Function() get featureFlagsSource => _getFeatureFlags;

  static const tierIdentifier = 'RuleBased';

  @override
  String get tierName => tierIdentifier;

  @override
  int get priority => 3;

  @override
  Duration get defaultTimeout => const Duration(seconds: 15);

  @override
  double get minQualityScore => 0.3;

  @override
  bool shouldSkip(ParsingContext context) {
    // Works for any text-based source
    if (context.sanitizedContent.isEmpty) return true;

    return false;
  }

  @override
  Future<TierResult> parse(ParsingContext context) async {
    final stopwatch = Stopwatch()..start();

    final content = context.sanitizedContent;
    ParsedRecipe? recipe;
    if (content.contains('<')) {
      final page = readRecipePage(content);
      if (page.html case final article?) {
        recipe = await _readText(
          joinBrokenSteps(HtmlSanitizer.stripToPlainText(article)),
          context,
          pageTitle: page.title,
        );
      }
      // Without a recipe in the article alone, the whole page is read.
      recipe ??= await _readText(
        joinBrokenSteps(HtmlSanitizer.stripToPlainText(content)),
        context,
        pageTitle: page.title,
      );
    } else {
      recipe = await _readText(content, context);
    }

    if (recipe == null) {
      return TierResult.noData(
        tierName: tierName,
        duration: stopwatch.elapsed,
      );
    }

    return TierResult.success(
      tierName: tierName,
      recipe: recipe,
      duration: stopwatch.elapsed,
    );
  }

  /// "Linsgryta" or, as the page's own name has it, "Linsgryta | Matbloggen".
  static bool _saysOnly(String line, String title) =>
      line == title || line.startsWith('$title | ');

  Future<ParsedRecipe?> _readText(
    String text,
    ParsingContext context, {
    String? pageTitle,
  }) async {
    if (pageTitle != null && !BareFoodRow.matches(pageTitle)) {
      // The post often repeats its title over the list, where it reads as a
      // food ("Farmors äppelkaka"). A title that is a food can be a row.
      final title = pageTitle.toLowerCase();
      var inList = false;
      text = [
        for (final line in text.split('\n'))
          if ((inList |=
                  RecipeSectionDetector.isIngredientHeader(line.trim()) ||
                  PageTextRows.opensWithAmountOfFood(line)) ||
              !_saysOnly(line.trim().toLowerCase(), title))
            line,
      ].join('\n');
    }
    if (text.isEmpty) return null;

    // Classify and parse (cached across tiers). Thread the kill switch so
    // that with capture OFF, heading lines are RETAINED as ingredients (not
    // dropped) — the flag now fully reverts this tier, matching the others.
    final structure = await context.parseStructureCachedAsync(
      text,
      neuralClassifier: _neuralClassifier,
      captureSubHeadings: isSectionCaptureEnabled,
    );
    if (!structure.isValid) return null;

    var ingredients = await _ingredientStrategy.parseLines(
      structure.ingredients,
      ocrCorrection: context.isOcrSource,
    );
    if (ingredients.value == null || ingredients.value!.isEmpty) {
      return null;
    }

    ingredients = _applySections(ingredients, structure);

    // Defense-in-depth: reject nav garbage from URL sources.
    // Real ingredients nearly always have quantities; nav text never does.
    // Asked of the classifier's own rows, without the ones [IngredientBlock]
    // added.
    if (context.source == ImportSource.url &&
        structure.classifierRows.length > 3) {
      final linesWithQuantity = structure.classifierRows
          .where((l) => l.contains(RegExp(r'\d')))
          .length;
      if (linesWithQuantity / structure.classifierRows.length < 0.4) {
        return null;
      }
    }

    final instructions = parseInstructionLines(structure.instructions);
    if (instructions.value == null || instructions.value!.isEmpty) {
      return null;
    }

    if (context.source == ImportSource.url &&
        !RecipeEvidence.holds(
          pageText: text,
          ingredients: structure.ingredients,
          steps: structure.instructions,
        )) {
      return null;
    }

    return buildRecipeFromStructure(
      structure: structure,
      text: text,
      context: context,
      ingredients: ingredients,
      instructions: instructions,
      pageTitle: pageTitle,
    );
  }

  /// Stamps the detected component group onto each parsed ingredient.
  ///
  /// Gated by the [isSectionCaptureEnabled] kill switch. Fails OPEN on any
  /// length mismatch between the parsed ingredients and the detected section
  /// list (e.g. a parser that merged/dropped lines): sections are skipped
  /// entirely rather than misaligned — a wrong section is worse than none.
  /// Only non-null groups are stamped; ungrouped lines keep their null
  /// section (so ParsedIngredient.copyWith's inability to clear is moot).
  FieldResult<List<ParsedIngredient>> _applySections(
    FieldResult<List<ParsedIngredient>> ingredients,
    ParsedRecipeStructure structure,
  ) {
    if (!isSectionCaptureEnabled) return ingredients;
    final sections = structure.ingredientSections;
    final parsed = ingredients.value;
    if (parsed == null ||
        sections.isEmpty ||
        sections.length != parsed.length) {
      return ingredients;
    }
    if (sections.every((s) => s == null)) return ingredients;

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
}
