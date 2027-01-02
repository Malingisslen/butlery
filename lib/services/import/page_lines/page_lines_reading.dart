import 'dart:async';

import 'package:clock/clock.dart';

import 'package:butlery/core/extensions/default_value_extensions.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/import_cancel.dart';
import 'package:butlery/services/import/import_strategy.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/page_lines/left_out_food.dart';
import 'package:butlery/services/import/page_lines/pointed_recipe.dart';
import 'package:butlery/services/import/page_lines/skipped_food_lines.dart';
import 'package:butlery/services/import/parsers/bare_food_row.dart';
import 'package:butlery/services/import/post_text/dish_name_allergens.dart';
import 'package:butlery/services/import/post_text/post_food_words.dart';
import 'package:butlery/services/import/post_text/reading_cover.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/parsing/food_heading_rows.dart';
import 'package:butlery/services/parsing/yield_portions.dart';
import 'package:butlery/services/tagging/composite_food.dart';
import 'package:butlery/utils/text/structured_ingredient_deriver.dart';

/// How the page-line question ended for one import.
class PageLinesOutcome {
  const PageLinesOutcome._({
    this.result,
    this.cost = 0,
    this.reachedAi = false,
    this.consentMissing = false,
    this.asksConsent = false,
  });

  final ImportResult? result;
  final double cost;

  /// Whether the question was put to the AI. It may then be paid for, so the
  /// import asks the AI nothing more about this page.
  final bool reachedAi;

  /// Nothing was sent, since the user has not said yes to AI.
  final bool consentMissing;

  /// Whether the import may ask for that yes: the user has not said no before.
  final bool asksConsent;

  /// `usedLlm` and `llmCost`, ready to merge into the import's result.
  Map<String, dynamic> get llmUse =>
      reachedAi ? {'usedLlm': true, 'llmCost': cost} : const {};
}

/// Reads a web page whose recipe data is missing or incomplete by asking the
/// AI which lines are the recipe (BUT-2609). The AI only points: every word
/// comes from the page, every food it leaves out is asked about once more, and
/// what is still in doubt keeps the recipe from reading as free from anything.
class PageLinesReading {
  const PageLinesReading({
    required LlmEnhancementService? Function() llmEnhancement,
    required Future<AiNotRead?> Function() whyNoAi,
    required Future<bool> Function() saidNo,
    required AllergenReader allergensOf,
  }) : _lookUpLlm = llmEnhancement,
       _whyNoAi = whyNoAi,
       _saidNo = saidNo,
       _allergensOf = allergensOf;

  final LlmEnhancementService? Function() _lookUpLlm;

  /// Null when the AI may be asked, otherwise what is missing.
  final Future<AiNotRead?> Function() _whyNoAi;

  /// Whether the user has answered no when an import asked about AI.
  final Future<bool> Function() _saidNo;

  final AllergenReader _allergensOf;

  static const _firstAnswer = Duration(seconds: 25);
  static const _secondAnswer = Duration(seconds: 10);
  static const _leastTime = Duration(seconds: 2);

  static const tierName = 'PageLines';

  /// [lines] is the page, and [byRules] what the app's own rules make of it,
  /// read only once there is an answer to fill in. The import as a whole has a
  /// time limit, after which the user loses the rules' reading too, so both
  /// answers have to come [within] what is left of it.
  Future<PageLinesOutcome> read({
    required List<String> lines,
    required String pageTitle,
    required String url,
    required String strategyName,
    required Future<Recipe?> Function() byRules,
    Duration within = const Duration(seconds: 40),
  }) async {
    final spent = clock.stopwatch()..start();
    final LlmEnhancementService? llm;
    final AiNotRead? refused;
    try {
      llm = _lookUpLlm();
      if (llm == null ||
          llm.isSwitchedOff ||
          within < _leastTime ||
          !PageLinesRequest.fits(lines)) {
        return const PageLinesOutcome._();
      }
      refused = await _whyNoAi();
      if (refused == AiNotRead.consentMissing) return await _noConsent();
      if (refused != null || !await llm.isAvailable()) {
        return const PageLinesOutcome._();
      }
    } catch (e) {
      AppLogger.debug('PageLinesReading: AI not asked: $e');
      return const PageLinesOutcome._();
    }

    final PageLinesResponse first;
    try {
      first = await llm
          .askAboutPageLines(
            PageLinesRequest(
              lines: lines,
              pageTitle: pageTitle,
              sourceUrl: url,
            ),
          )
          .timeout(within < _firstAnswer ? within : _firstAnswer);
    } on LlmException catch (e) {
      AppLogger.info('PageLinesReading: not read - ${e.code}');
      if (e.code == LlmException.aiConsentRequiredCode) return _noConsent();
      // Any other error can come after the model was asked.
      return PageLinesOutcome._(
        reachedAi: !e.isRefusal && !_neverSent.contains(e.code),
      );
    } on TimeoutException {
      AppLogger.info('PageLinesReading: no answer in time');
      return const PageLinesOutcome._(reachedAi: true);
    }
    final pointed = first.recipe;
    if (!first.success || pointed == null) {
      return PageLinesOutcome._(
        cost: first.estimatedCost,
        reachedAi: first.estimatedCost > 0,
      );
    }

    final reading = PointedReading.of(pointed, lines);
    final food = LeftOutFood(_allergensOf, title: reading.title);
    Recipe? ruled;
    try {
      ruled = await byRules();
    } catch (e) {
      // The page has been read and paid for, whatever the rules make of it.
      AppLogger.warning('PageLinesReading: the rules failed: $e');
    }
    final skipped = await SkippedFoodLines.find(
      lines,
      reading,
      food: food,
      ruled: ruled?.ingredients ?? const [],
    );
    var cost = first.estimatedCost;
    Map<int, SkippedKind>? verdicts;
    final left = within - spent.elapsed;
    if (skipped.lines.isNotEmpty &&
        left >= _leastTime &&
        !ImportCancel.requested) {
      try {
        final second = await llm
            .askAboutPageLines(
              PageLinesRequest.skipped(
                lines: lines,
                pageTitle: pageTitle,
                sourceUrl: url,
                chosen: {for (final row in reading.rows) ...row.lines}.toList(),
                asked: skipped.lines,
              ),
            )
            .timeout(left < _secondAnswer ? left : _secondAnswer);
        cost += second.estimatedCost;
        verdicts = second.success ? second.skipped : null;
      } on Exception catch (e) {
        // Without an answer every skipped food comes along.
        AppLogger.info('PageLinesReading: second question unanswered: $e');
      }
    }

    final whole = await skipped.withAnswer(verdicts);
    // An allergen named only in a heading is in no row, and tagging reads the
    // rows.
    final rows = withFoodHeadingsAsRows([
      for (final row in whole.rows)
        ExtractedIngredient(name: row.text, section: row.section),
    ], isNeeded: await _addsFood(whole.rows, food));
    if (rows.isEmpty) {
      return PageLinesOutcome._(cost: cost, reachedAi: true);
    }
    final title = reading.title.isNotEmpty
        ? reading.title
        : ruled?.title ?? pageTitle;
    final description = (ruled?.description).orEmpty();
    final instructions = reading.steps.isNotEmpty
        ? reading.steps
        : ruled?.instructions ?? const [];
    final mayLackFood =
        reading.mayLackFood ||
        whole.mayLackFood ||
        await food.mentionsLeaveDoubt(
          [
            if (reading.title.isEmpty && title.isNotEmpty) title,
            if (description.isNotEmpty) description,
            if (reading.steps.isEmpty) ...instructions,
          ],
          [for (final row in rows) row.name],
          shownTitle: title,
        );
    final recipe = _recipe(
      reading,
      rows,
      ruled: ruled,
      pageTitle: pageTitle,
      url: url,
      mayLackFood: mayLackFood,
    );
    return PageLinesOutcome._(
      result: ImportResult.success(
        recipe,
        metadata: {
          'strategy': strategyName,
          'extraction_method': 'page_lines',
          if (first.commentsOmitted) 'commentsOmitted': true,
          'url': url,
          'requiresReview': true,
          'usedLlm': true,
          'llmCost': cost,
        },
      ),
      cost: cost,
      reachedAi: true,
    );
  }

  /// A part named after its food ("Mandelfyllning") adds none when the rows
  /// have the allergens in its name.
  static Future<bool Function(String heading)> _addsFood(
    List<PageRow> rows,
    LeftOutFood food,
  ) async {
    final texts = [for (final row in rows) row.text];
    final needed = <String>{};
    for (final heading in {
      for (final row in rows) ?RecipeIngredient.normalizeSection(row.section),
    }) {
      final isDish = CompositeFood.isNamedIn(
        heading.trim().toLowerCase().replaceAll(' ', '_'),
      );
      if (BareFoodRow.matches(heading) && !isDish ||
          PostFoodWords.wordsOf(
            heading,
          ).any((word) => DishNameAllergens.addsOne(word, texts)) ||
          !isDish &&
              LeftOutFood.isShort(heading) &&
              ReadingCover.wordsMissing(heading, texts).isNotEmpty &&
              await food.addsKnownAllergen(heading, texts)) {
        needed.add(heading);
      }
    }
    return needed.contains;
  }

  Future<PageLinesOutcome> _noConsent() async => PageLinesOutcome._(
    consentMissing: true,
    asksConsent: !await _saidNo(),
  );

  /// Errors that come before the callable runs.
  static const _neverSent = {'unauthenticated', 'invalid-argument'};

  static Recipe _recipe(
    PointedReading reading,
    List<ExtractedIngredient> rows, {
    required Recipe? ruled,
    required String pageTitle,
    required String url,
    required bool mayLackFood,
  }) {
    final lines = [for (final row in rows) row.name];
    final makes = reading.makes ?? ruled?.core.yieldText;
    final title = reading.title.isNotEmpty
        ? reading.title
        : ruled?.title ?? pageTitle;
    final recipe = Recipe.personal(
      title: title,
      description: (ruled?.description).orEmpty(),
      mealType: ruled?.mealType ?? 'Middag',
      portions: portionsBesideYield(
        reading.portions ?? ruled?.portions,
        makes,
      ),
      yieldText: makes,
      timeMinutes: reading.minutes ?? ruled?.timeMinutes,
      ingredients: lines,
      structuredIngredients: StructuredIngredientDeriver.deriveAll(
        lines,
        sections: [for (final row in rows) row.section],
      ),
      instructions: reading.steps.isNotEmpty
          ? reading.steps
          : ruled?.instructions ?? const [],
      imageUrls: ruled?.imageUrls,
      sourceUrl: url,
    );
    final enriched = Recipe(
      type: recipe.type,
      core: recipe.core.copyWith(
        prepTimeMinutes: ruled?.prepTimeMinutes,
        cookTimeMinutes: ruled?.cookTimeMinutes,
        cuisine: ruled?.cuisine,
        difficulty: ruled?.difficulty,
        nutritionInfo: ruled?.nutritionInfo,
        instructionSections: reading.steps.isNotEmpty
            ? reading.stepSections
            : ruled?.core.alignedInstructionSections,
      ),
    );
    return enriched.copyWith(
      sourceAuthor: ruled?.sourceAuthor,
      sourceArtefact: SourceArtefact(
        type: SourceArtefactType.url,
        payload: url,
        fetchedAt: clock.now(),
      ),
      embeddedParts: mayLackFood ? const [EmbeddedPart.unreadFood] : null,
    );
  }
}
