/// Intent tests for [LlmEnhancementService].
///
/// What this file proves (one bullet per behaviour, in order of group):
/// - canEnhance gate: a partial result without enough data must NOT spend an
///   LLM call — it should fail fast with parsingFailed, no rate-limit check,
///   no LlmService invocation.
/// - Rate-limit gate: when the limiter denies, the service must short-circuit
///   to `ImportFailure.rateLimited` carrying the limiter's retryAfter and
///   swedishMessage — LlmService must NOT be called.
/// - Happy path (enhance): on a successful LlmService response, the returned
///   ImportSuccess carries the *next* tier (partial.tier + 1), the documented
///   confidence (0.85), `usedLlm = true`, `requiresReview = true`, and the
///   metadata block with originalConfidence/missingFields/llmCost.
/// - Meal-type inference: tags from the LLM are routed to the correct
///   mealType.
/// - Unknown portions and time: when the LLM states none (or an implausible
///   value), the recipe stores none, never a guessed 4 portions or 0 minutes.
/// - LlmException → ImportFailure: rate-limited LlmException maps to
///   `llmQuotaExceeded`, others to `parsingFailed`, retryAfter is preserved.
/// - Non-LlmException error path: unexpected throws are caught and surfaced
///   as `ImportErrorCode.unknown` with `technicalDetails` populated (the bug
///   class where errors silently disappear).
/// - LlmService says `success: false`: returns ImportFailure carrying the
///   server-provided error message, NOT a fabricated success with empty
///   recipe.
/// - `extractFromImage` happy path → ImportSuccess(tier=4, pipeline='photo').
/// - `extractFromImage` raw-text-only response → ImportNeedsAssistance with
///   the raw text and the original image bytes preserved.
/// - `extractFromImage` neither success nor rawText → ImportFailure with
///   ocrFailed code.
/// - `extractFromPageText` happy path → ImportSuccess with currentTier+1.
/// - `extractFromTranscript` falls back to ImportNeedsAssistance (NOT
///   ImportFailure) when LLM yields no recipe — videoTitle becomes the
///   suggested title.
/// - `isAvailable` is a pure passthrough to LlmService.isAvailable.
///
/// Mocking strategy: configurable `Fake` implementations of `LlmService` and
/// `ImportRateLimiter`. We never mock the subject. The fakes record their
/// invocations so each test can assert what was/wasn't called.
library;

import 'dart:typed_data';

import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/import/llm/llm_enhancement_service.dart';
import 'package:butlery/services/import/import_rate_limiter.dart';
import 'package:butlery/services/import/models/ai_not_read.dart';
import 'package:butlery/services/import/models/import_result_v2.dart';
import 'package:butlery/services/import/models/rate_limit_models.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/parsing/tiers/parsing_tier.dart';
import 'package:butlery/viewmodels/recipe_form/recipe_form_state.dart';
import 'package:flutter_test/flutter_test.dart';

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

class _FakeRateLimiter extends Fake implements ImportRateLimiter {
  RateLimitResult result = const RateLimitAllowed(
    remainingInWindow: 999,
    limitType: LimitType.perMinute,
  );
  final List<ImportOperation> seenOperations = [];

  @override
  Future<RateLimitResult> checkLimit(ImportOperation operation) async {
    seenOperations.add(operation);
    return result;
  }
}

class _FakeLlmService extends Fake implements LlmService {
  // Configurable responses per method.
  StructureRecipeResponse? structureResponse;
  Object? structureThrow;
  int structureCalls = 0;
  StructureRecipeRequest? lastStructureRequest;
  // Capture per-arg detail
  String? lastStructureText;
  StructureMode? lastStructureMode;
  Map<String, dynamic>? lastStructurePartialData;
  String? lastStructureSourceUrl;

  OcrRecipeImageResponse? ocrResponse;
  Object? ocrThrow;
  int ocrCalls = 0;
  Uint8List? lastOcrBytes;
  String? lastOcrContext;
  bool? lastOcrIsHandwritten;

  bool isAvailableValue = true;
  int isAvailableCalls = 0;

  @override
  Future<StructureRecipeResponse> structureRecipe({
    required String text,
    StructureMode mode = StructureMode.extract,
    Map<String, dynamic>? partialData,
    String? sourceUrl,
  }) async {
    structureCalls++;
    lastStructureText = text;
    lastStructureMode = mode;
    lastStructurePartialData = partialData;
    lastStructureSourceUrl = sourceUrl;
    if (structureThrow != null) throw structureThrow!;
    return structureResponse ??
        const StructureRecipeResponse(success: false, estimatedCost: 0.0);
  }

  @override
  Future<OcrRecipeImageResponse> ocrRecipeImage({
    Uint8List? imageBytes,
    String? imageUrl,
    String? mimeType,
    String? context,
    bool isHandwritten = false,
  }) async {
    ocrCalls++;
    lastOcrBytes = imageBytes;
    lastOcrContext = context;
    lastOcrIsHandwritten = isHandwritten;
    if (ocrThrow != null) throw ocrThrow!;
    return ocrResponse ??
        const OcrRecipeImageResponse(success: false, estimatedCost: 0.0);
  }

  @override
  Future<bool> isAvailable() async {
    isAvailableCalls++;
    return isAvailableValue;
  }
}

// ---------------------------------------------------------------------------
// Builders
// ---------------------------------------------------------------------------

ExtractedRecipe _extracted({
  String title = 'Pasta Carbonara',
  String? description = 'Klassisk italiensk',
  int? portions = 4,
  String? yieldText,
  int? prepTime,
  int? cookTime,
  List<ExtractedIngredient>? ingredients,
  List<String>? instructions,
  List<String>? tags,
  String? source,
}) {
  return ExtractedRecipe(
    title: title,
    description: description,
    portions: portions,
    yieldText: yieldText,
    prepTimeMinutes: prepTime,
    difficulty: 'easy',
    cookTimeMinutes: cookTime,
    ingredients:
        ingredients ??
        const [
          ExtractedIngredient(amount: 200, unit: 'g', name: 'spaghetti'),
          ExtractedIngredient(amount: 100, unit: 'g', name: 'pancetta'),
        ],
    instructions: instructions ?? const ['Koka pasta.', 'Stek pancetta.'],
    tags: tags ?? const [],
    source: source,
  );
}

ImportPartial _partial({
  Map<String, dynamic>? partialData,
  String? extractedText = 'Pasta carbonara with eggs and pancetta',
  String? rawHtml,
  double confidence = 0.6,
  String pipeline = 'website',
  int tier = 2,
  List<String> missingFields = const ['portions', 'timeMinutes'],
}) {
  return ImportPartial(
    partialData: partialData ?? const {'title': 'Pasta carbonara'},
    extractedText: extractedText,
    rawHtml: rawHtml,
    confidence: confidence,
    pipeline: pipeline,
    tier: tier,
    missingFields: missingFields,
  );
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  late _FakeLlmService llm;
  late _FakeRateLimiter limiter;
  late LlmEnhancementService service;

  setUp(() {
    llm = _FakeLlmService();
    limiter = _FakeRateLimiter();
    service = LlmEnhancementService(llmService: llm, rateLimiter: limiter);
  });

  group('enhance — canEnhance gate', () {
    /// A partial result with no extracted text AND no rawHtml fails the
    /// canEnhance contract. We must reject WITHOUT consuming a rate-limit
    /// slot or an LLM call — silently spending budget here is the exact
    /// kind of regression this test exists to catch.
    test(
      'rejects fast when partial.canEnhance is false (no text and no html)',
      () async {
        final partial = _partial(
          partialData: const {'title': 'x'},
          extractedText: null,
          rawHtml: null,
        );
        expect(
          partial.canEnhance,
          isFalse,
          reason: 'precondition: partial must not be enhanceable',
        );

        final result = await service.enhance(partial);

        expect(result, isA<ImportFailure>());
        expect(
          (result as ImportFailure).errorCode,
          ImportErrorCode.parsingFailed,
        );
        expect(result.pipeline, partial.pipeline);
        expect(result.tier, partial.tier);
        expect(
          limiter.seenOperations,
          isEmpty,
          reason: 'rate-limit slot must NOT be consumed for invalid input',
        );
        expect(
          llm.structureCalls,
          0,
          reason: 'LLM must NOT be invoked when canEnhance is false',
        );
      },
    );

    /// A partial with confidence below the canEnhance floor (0.3) is also
    /// rejected — protects against feeding garbage into the model.
    test('rejects fast when confidence below the canEnhance floor', () async {
      final partial = _partial(confidence: 0.1);
      expect(partial.canEnhance, isFalse);

      final result = await service.enhance(partial);

      expect(result, isA<ImportFailure>());
      expect(llm.structureCalls, 0);
    });
  });

  group('enhance — rate-limit gate', () {
    /// When the limiter denies, the failure must (a) carry the limiter's
    /// swedishMessage and retryAfter so the UI can show real copy, and
    /// (b) NEVER call the LLM service.
    test(
      'short-circuits to ImportFailure.rateLimited; LLM not called',
      () async {
        limiter.result = const RateLimitDenied(
          message: 'too fast',
          retryAfter: Duration(seconds: 17),
          limitType: LimitType.perMinute,
          suggestedAction: FallbackAction.retryLater,
        );

        final result = await service.enhance(_partial());

        expect(result, isA<ImportFailure>());
        final failure = result as ImportFailure;
        expect(failure.errorCode, ImportErrorCode.rateLimited);
        expect(failure.retryAfter, const Duration(seconds: 17));
        expect(
          llm.structureCalls,
          0,
          reason: 'denied limit must never spend an LLM call',
        );
      },
    );

    /// The operation handed to the limiter must mark itself as LLM with
    /// llmType=enhancement — otherwise rate-limit accounting becomes
    /// wrong and LLM-budget gates won't apply.
    test('asks the limiter with the correct LLM operation type', () async {
      await service.enhance(_partial());

      expect(limiter.seenOperations, hasLength(1));
      final op = limiter.seenOperations.single;
      expect(op.requiresLlm, isTrue);
      expect(op.llmType, LlmOperationType.enhancement);
    });
  });

  group('enhance — happy path mapping', () {
    test('success returns ImportSuccess with tier+1, confidence 0.85, '
        'usedLlm/requiresReview true, and metadata block', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(title: 'Carbonara Deluxe'),
        estimatedCost: 0.012,
      );
      final partial = _partial(
        confidence: 0.55,
        tier: 2,
        missingFields: const ['portions'],
      );

      final result = await service.enhance(partial);

      expect(result, isA<ImportSuccess>());
      final success = result as ImportSuccess;
      expect(success.recipe.title, 'Carbonara Deluxe');
      expect(success.confidence, 0.85);
      expect(
        success.tier,
        3,
        reason: 'LLM enhancement must bump tier (partial.tier + 1)',
      );
      expect(success.pipeline, partial.pipeline);
      expect(success.method, 'llm-enhancement');
      expect(success.usedLlm, isTrue);
      expect(success.requiresReview, isTrue);
      expect(success.metadata, isNotNull);
      expect(success.metadata!['originalConfidence'], 0.55);
      expect(success.metadata!['missingFields'], ['portions']);
      expect(success.metadata!['llmCost'], 0.012);
    });

    /// LlmService is invoked with mode=enhance and the partial's
    /// partialData payload — otherwise the model is given no context to
    /// merge with.
    test('invokes structureRecipe with mode=enhance and partial.partialData '
        'payload', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(),
        estimatedCost: 0,
      );
      final partial = _partial(
        partialData: const {
          'title': 'X',
          'ingredients': ['a'],
        },
        extractedText: 'TEXT-PAYLOAD',
      );

      await service.enhance(partial);

      expect(llm.lastStructureMode, StructureMode.enhance);
      expect(llm.lastStructurePartialData, {
        'title': 'X',
        'ingredients': ['a'],
      });
      expect(llm.lastStructureText, 'TEXT-PAYLOAD');
    });

    /// rawHtml is used as the text payload when extractedText is null —
    /// fallback path. Catches the "we forgot the fallback" off-by-one.
    test('falls back to rawHtml when extractedText is null', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(),
        estimatedCost: 0,
      );
      final partial = _partial(
        extractedText: null,
        rawHtml: '<html>recipe body</html>',
      );

      await service.enhance(partial);

      expect(llm.lastStructureText, '<html>recipe body</html>');
    });
  });

  group('enhance — meal-type inference', () {
    Future<String> mealTypeFromTags(List<String> tags) async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(tags: tags),
        estimatedCost: 0,
      );
      final result = await service.enhance(_partial()) as ImportSuccess;
      expect(result.recipe.personalTagIds ?? const <String>[], isEmpty);
      return result.recipe.mealType;
    }

    test(
      'Swedish "frukost" maps to Frukost',
      () async => expect(await mealTypeFromTags(['Frukost']), 'Frukost'),
    );

    test(
      'English "breakfast" also maps to Frukost',
      () async => expect(await mealTypeFromTags(['BREAKFAST']), 'Frukost'),
    );

    test(
      '"lunch" maps to Lunch',
      () async => expect(await mealTypeFromTags(['Lunch']), 'Lunch'),
    );

    test(
      'Swedish "middag" maps to Middag',
      () async => expect(await mealTypeFromTags(['middag']), 'Middag'),
    );

    test(
      '"dessert" maps to Dessert',
      () async => expect(await mealTypeFromTags(['Dessert']), 'Dessert'),
    );

    test(
      'Swedish "efterrätt" maps to Dessert',
      () async => expect(await mealTypeFromTags(['efterrätt']), 'Dessert'),
    );

    test(
      'Swedish "mellanmål" maps to Mellanmål',
      () async => expect(await mealTypeFromTags(['mellanmål']), 'Mellanmål'),
    );

    test('unknown / empty tags default to Middag (NOT empty string)', () async {
      expect(await mealTypeFromTags(const []), 'Middag');
      expect(await mealTypeFromTags(['random']), 'Middag');
    });

    test('the written value is in the recipe form\'s offered list', () async {
      // The menu generator matches a slot's meal type exactly, so a value
      // outside the app's vocabulary is never picked for "7 middagar".
      for (final tags in [
        ['Frukost'],
        ['Lunch'],
        ['middag'],
        ['Dessert'],
        ['mellanmål'],
        <String>[],
      ]) {
        expect(
          RecipeFormState.mealTypes,
          contains(await mealTypeFromTags(tags)),
          reason: tags.toString(),
        );
      }
    });
  });

  group('enhance — extracted→recipe defaults', () {
    test('null portions from LLM stay unknown, not a guessed 4', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(portions: null),
        estimatedCost: 0,
      );

      final result = await service.enhance(_partial()) as ImportSuccess;

      expect(result.recipe.portions, isNull);
    });

    test('portions outside 1..kMaxPortions are treated as unknown', () async {
      for (final bad in [0, -2, ParsingTier.kMaxPortions + 1]) {
        llm.structureResponse = StructureRecipeResponse(
          success: true,
          recipe: _extracted(portions: bad),
          estimatedCost: 0,
        );

        final result = await service.enhance(_partial()) as ImportSuccess;

        expect(result.recipe.portions, isNull, reason: 'portions=$bad');
      }
    });

    test('portions at the edges 1 and kMaxPortions are kept', () async {
      for (final edge in [1, ParsingTier.kMaxPortions]) {
        llm.structureResponse = StructureRecipeResponse(
          success: true,
          recipe: _extracted(portions: edge),
          estimatedCost: 0,
        );

        final result = await service.enhance(_partial()) as ImportSuccess;

        expect(result.recipe.portions, edge, reason: 'portions=$edge');
      }
    });

    test('minutes above 2880 are unknown; 1 and 2880 are kept', () async {
      final cases = <(int, int), int?>{
        (2000, 881): null,
        (2000, 880): 2880,
        (1, 0): 1,
      };
      for (final MapEntry(key: (prep, cook), value: expected)
          in cases.entries) {
        llm.structureResponse = StructureRecipeResponse(
          success: true,
          recipe: _extracted(prepTime: prep, cookTime: cook),
          estimatedCost: 0,
        );

        final result = await service.enhance(_partial()) as ImportSuccess;

        expect(
          result.recipe.timeMinutes,
          expected,
          reason: 'prep=$prep cook=$cook',
        );
      }
    });

    test('stated portions are kept', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(portions: 6),
        estimatedCost: 0,
      );

      final result = await service.enhance(_partial()) as ImportSuccess;

      expect(result.recipe.portions, 6);
    });

    test('null prep+cook minutes stay unknown, not 0 minutes', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(prepTime: null, cookTime: null),
        estimatedCost: 0,
      );

      final result = await service.enhance(_partial()) as ImportSuccess;

      expect(result.recipe.timeMinutes, isNull);
    });

    test('a stated 0 + 0 minutes is unknown, not "0 min"', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(prepTime: 0, cookTime: 0),
        estimatedCost: 0,
      );

      final result = await service.enhance(_partial()) as ImportSuccess;

      expect(result.recipe.timeMinutes, isNull);
    });

    test('stated prep+cook minutes are summed and kept', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(prepTime: 10, cookTime: 25),
        estimatedCost: 0,
      );

      final result = await service.enhance(_partial()) as ImportSuccess;

      expect(result.recipe.timeMinutes, 35);
      expect(result.recipe.prepTimeMinutes, 10);
      expect(result.recipe.cookTimeMinutes, 25);
      expect(result.recipe.difficulty, 'easy');
    });

    test(
      'ingredients are converted to their formatted string representation',
      () async {
        llm.structureResponse = StructureRecipeResponse(
          success: true,
          recipe: _extracted(
            ingredients: const [
              ExtractedIngredient(amount: 2, unit: 'dl', name: 'mjölk'),
              ExtractedIngredient(name: 'salt'),
            ],
          ),
          estimatedCost: 0,
        );

        final result = await service.enhance(_partial()) as ImportSuccess;

        expect(result.recipe.ingredients, ['2 dl mjölk', 'salt']);
      },
    );
  });

  group('enhance — failure mapping', () {
    /// A rate-limited LlmException must map to llmQuotaExceeded (not the
    /// generic parsingFailed) — this distinction drives UI copy and the
    /// retry-later affordance. retryAfter must round-trip.
    test(
      'LlmException(isRateLimited=true) → llmQuotaExceeded with retryAfter',
      () async {
        llm.structureThrow = const LlmException(
          'quota burned',
          isRateLimited: true,
          retryAfter: Duration(minutes: 5),
        );

        final result = await service.enhance(_partial());

        expect(result, isA<ImportFailure>());
        final failure = result as ImportFailure;
        expect(failure.errorCode, ImportErrorCode.llmQuotaExceeded);
        expect(failure.retryAfter, const Duration(minutes: 5));
        expect(failure.message, 'quota burned');
      },
    );

    test('LlmException(non-rate-limited) → parsingFailed', () async {
      llm.structureThrow = const LlmException('model said no');

      final result = await service.enhance(_partial());

      expect(
        (result as ImportFailure).errorCode,
        ImportErrorCode.parsingFailed,
      );
    });

    /// Unexpected (non-LlmException) errors must be caught — not propagated —
    /// and surfaced as unknown with technicalDetails populated. The bug
    /// class: someone removes the bare `catch` and a StateError now crashes
    /// the import flow. This assertion would fail in that world.
    test(
      'non-LlmException error caught, mapped to unknown with technicalDetails',
      () async {
        llm.structureThrow = StateError('boom from inside');

        final result = await service.enhance(_partial());

        expect(result, isA<ImportFailure>());
        final failure = result as ImportFailure;
        expect(failure.errorCode, ImportErrorCode.unknown);
        expect(failure.technicalDetails, contains('boom from inside'));
      },
    );

    /// LLM responds with success=false. We must NOT fabricate an
    /// ImportSuccess with an empty recipe — the user-visible failure
    /// message must come from the server-provided error string.
    test('LLM success=false returns ImportFailure carrying server error '
        '(no fabricated success)', () async {
      llm.structureResponse = const StructureRecipeResponse(
        success: false,
        error: 'no recipe in input',
        estimatedCost: 0,
      );

      final result = await service.enhance(_partial());

      expect(result, isA<ImportFailure>());
      final failure = result as ImportFailure;
      expect(failure.errorCode, ImportErrorCode.parsingFailed);
      expect(failure.message, 'no recipe in input');
    });

    /// success=true but recipe=null is a subtler bug — model said OK,
    /// returned no body. Must NOT crash on .recipe! null-bang and must
    /// NOT fabricate success.
    test(
      'LLM success=true but recipe=null returns ImportFailure (not crash)',
      () async {
        llm.structureResponse = const StructureRecipeResponse(
          success: true,
          recipe: null,
          error: 'empty recipe',
          estimatedCost: 0,
        );

        final result = await service.enhance(_partial());

        expect(result, isA<ImportFailure>());
      },
    );
  });

  group('a text that says what the recipe makes', () {
    Future<Recipe> read(String text, int? portions) async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        estimatedCost: 0,
        recipe: _extracted(portions: portions),
      );
      final r = await service.extractFromPostText(text, 'u');
      return (r as ImportSuccess).recipe;
    }

    test('drops the count the AI put in portions', () async {
      final recipe = await read('Kanelbullar. Ger 20 bullar.', 20);
      expect(recipe.portions, isNull);
      expect(recipe.core.yieldText, '20 bullar');
    });

    test('also in an enhanced page and a transcript', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        estimatedCost: 0,
        recipe: _extracted(portions: 20),
      );
      const text = 'Kanelbullar med pärlsocker. Ger 20 bullar.';
      for (final r in [
        await service.enhance(_partial(extractedText: text)),
        await service.extractFromTranscript(text, 'u'),
      ]) {
        final recipe = (r as ImportSuccess).recipe;
        expect(recipe.portions, isNull);
        expect(recipe.core.yieldText, '20 bullar');
      }
    });

    test('on a photo the AI says it', () async {
      Future<Recipe> read({int? portions, String? yieldText}) async {
        llm.ocrResponse = OcrRecipeImageResponse(
          success: true,
          estimatedCost: 0,
          recipe: _extracted(portions: portions, yieldText: yieldText),
        );
        final r = await service.extractFromImage(Uint8List.fromList([1]));
        return (r as ImportSuccess).recipe;
      }

      final buns = await read(portions: 20, yieldText: '20 bullar');
      expect(buns.portions, isNull);
      expect(buns.core.yieldText, '20 bullar');

      final servings = await read(yieldText: '4 portioner');
      expect(servings.portions, 4);
      expect(servings.core.yieldText, isNull);

      final both = await read(portions: 4, yieldText: '20 bullar');
      expect(both.portions, 4);
      expect(both.core.yieldText, isNull);
    });

    test('leaves stated portions alone', () async {
      final recipe = await read('Gryta, 4 portioner', 4);
      expect(recipe.portions, 4);
      expect(recipe.core.yieldText, isNull);
    });
  });

  group('extractFromPageText says why AI did not read the text', () {
    Future<AiNotRead?> reasonFor(LlmException thrown) async {
      llm.structureThrow = thrown;
      final r = await service.extractFromPageText('Pasta och grädde', 'u');
      return (r as ImportFailure).aiNotRead;
    }

    for (final (code, reason) in [
      (LlmException.aiConsentRequiredCode, AiNotRead.consentMissing),
      (LlmException.costCeilingCode, AiNotRead.quotaUsed),
      ('resource-exhausted', AiNotRead.unavailable),
      ('unavailable', AiNotRead.unavailable),
      ('deadline-exceeded', AiNotRead.unavailable),
      ('invalid-argument', null),
      (LlmException.guestImportLimitCode, null),
      (LlmException.guestCallLimitCode, null),
      (LlmException.guestCapacityCode, null),
    ]) {
      test('$code is ${reason?.name}', () async {
        expect(await reasonFor(LlmException('x', code: code)), reason);
      });
    }

    test('a used-up quota on the phone', () async {
      limiter.result = const RateLimitDenied(
        message: 'nope',
        retryAfter: Duration(seconds: 5),
        limitType: LimitType.perDay,
        suggestedAction: FallbackAction.retryLater,
      );
      final r = await service.extractFromPageText('Pasta och grädde', 'u');
      expect((r as ImportFailure).aiNotRead, AiNotRead.quotaUsed);
    });

    test('an answer that cost nothing never reached the model, one that was '
        'paid for read the text', () async {
      for (final (cost, reason) in [
        (0.0, AiNotRead.unavailable),
        (0.001, null),
      ]) {
        llm.structureResponse = StructureRecipeResponse(
          success: false,
          error: 'nej',
          estimatedCost: cost,
        );
        final r = await service.extractFromPageText('Pasta och grädde', 'u');
        expect((r as ImportFailure).aiNotRead, reason);
      }
    });
  });

  group('extractFromImage', () {
    test('headings are kept, and a food read as one is a row', () async {
      llm.ocrResponse = OcrRecipeImageResponse(
        success: true,
        estimatedCost: 0,
        recipe: const ExtractedRecipe(
          title: 'Kanelbullar',
          ingredients: [
            ExtractedIngredient(name: 'jäst', section: 'Deg'),
            ExtractedIngredient(name: 'socker', section: 'Smör'),
          ],
          instructions: ['Baka.'],
        ),
      );
      final r = await service.extractFromImage(Uint8List.fromList([1]));
      final recipe = (r as ImportSuccess).recipe;
      expect(recipe.ingredients, ['jäst', 'Smör', 'socker']);
      expect(
        [for (final i in recipe.structuredIngredients) i.section],
        ['Deg', null, null],
      );
    });

    test('rate-limit denial short-circuits without invoking LLM', () async {
      limiter.result = const RateLimitDenied(
        message: 'nope',
        retryAfter: Duration(seconds: 5),
        limitType: LimitType.perMinute,
        suggestedAction: FallbackAction.retryLater,
      );

      final result = await service.extractFromImage(
        Uint8List.fromList([1, 2, 3]),
      );

      expect((result as ImportFailure).errorCode, ImportErrorCode.rateLimited);
      expect(llm.ocrCalls, 0);
    });

    test('asks limiter with vision operation type', () async {
      await service.extractFromImage(Uint8List.fromList([0]));
      expect(limiter.seenOperations.single.llmType, LlmOperationType.vision);
    });

    test('success returns ImportSuccess(pipeline="photo", tier=4)', () async {
      llm.ocrResponse = OcrRecipeImageResponse(
        success: true,
        recipe: _extracted(title: 'Bok Choy Bowl'),
        estimatedCost: 0.04,
      );

      final result = await service.extractFromImage(
        Uint8List.fromList([1, 2, 3]),
      );

      expect(result, isA<ImportSuccess>());
      final success = result as ImportSuccess;
      expect(success.recipe.title, 'Bok Choy Bowl');
      expect(success.pipeline, 'photo');
      expect(success.tier, 4);
      expect(success.method, 'llm-vision');
      expect(success.usedLlm, isTrue);
      expect(success.requiresReview, isTrue);
      expect(success.confidence, 0.8);
    });

    test(
      'two recipes on the photo reach the result, first one as recipe',
      () async {
        llm.ocrResponse = OcrRecipeImageResponse(
          success: true,
          recipe: _extracted(title: 'Andra'),
          recipes: [
            const ExtractedRecipe(
              title: '',
              ingredients: [],
              instructions: ['Fortsätt'],
              continuesFromPreviousPage: true,
            ),
            _extracted(title: 'Andra'),
          ],
          estimatedCost: 0.04,
          droppedRecipeCount: 2,
        );

        final result = await service.extractFromImage(
          Uint8List.fromList([1, 2, 3]),
        );

        final success = result as ImportSuccess;
        final ai = success.aiRecipes!;
        expect(ai.recipes.map((r) => r.title), ['', 'Andra']);
        expect(ai.droppedRecipeCount, 2);
        expect(identical(ai.recipes.first, success.recipe), isTrue);
        expect(ai.firstContinuesFromPreviousPage, isTrue);
      },
    );

    test(
      'an old server answer gives a one-recipe list equal to recipe',
      () async {
        llm.ocrResponse = OcrRecipeImageResponse(
          success: true,
          recipe: _extracted(title: 'Ensam'),
          estimatedCost: 0.04,
        );

        final success =
            await service.extractFromImage(Uint8List.fromList([1]))
                as ImportSuccess;

        expect(success.aiRecipes!.recipes, hasLength(1));
        expect(
          identical(success.aiRecipes!.recipes.first, success.recipe),
          isTrue,
        );
        expect(success.aiRecipes!.firstContinuesFromPreviousPage, isFalse);
      },
    );

    /// If the LLM couldn't structure a recipe but returned raw OCR text,
    /// we surface that as ImportNeedsAssistance so the user can fix it
    /// manually. The image bytes must be threaded through unchanged
    /// (the assistance UI shows the photo).
    test('raw-text-only response → ImportNeedsAssistance with image bytes '
        'preserved', () async {
      llm.ocrResponse = const OcrRecipeImageResponse(
        success: false,
        rawText: 'Pasta carbonara\nIngredients:\n200g spaghetti...',
        estimatedCost: 0.01,
      );
      final bytes = Uint8List.fromList([7, 8, 9, 10]);

      final result = await service.extractFromImage(bytes);

      expect(result, isA<ImportNeedsAssistance>());
      final assist = result as ImportNeedsAssistance;
      expect(assist.extractedText, contains('Pasta carbonara'));
      expect(assist.imageBytes, bytes);
    });

    test(
      'no structured recipe and no rawText → ImportFailure with ocrFailed',
      () async {
        llm.ocrResponse = const OcrRecipeImageResponse(
          success: false,
          estimatedCost: 0,
          error: 'couldnt see anything',
        );

        final result = await service.extractFromImage(
          Uint8List.fromList([1, 2]),
        );

        expect(result, isA<ImportFailure>());
        expect((result as ImportFailure).errorCode, ImportErrorCode.ocrFailed);
        expect(result.message, 'couldnt see anything');
      },
    );

    test(
      'LlmException(rate-limited) maps to llmQuotaExceeded (not ocrFailed)',
      () async {
        llm.ocrThrow = const LlmException(
          'quota',
          isRateLimited: true,
          retryAfter: Duration(seconds: 30),
        );

        final result = await service.extractFromImage(Uint8List.fromList([1]));

        expect(result, isA<ImportFailure>());
        final failure = result as ImportFailure;
        expect(failure.errorCode, ImportErrorCode.llmQuotaExceeded);
        expect(failure.retryAfter, const Duration(seconds: 30));
        expect(failure.tier, 4);
        expect(failure.pipeline, 'photo');
      },
    );

    test('passes context through to LlmService.ocrRecipeImage', () async {
      await service.extractFromImage(
        Uint8List.fromList([1]),
        context: 'menu page 3',
      );
      expect(llm.lastOcrContext, 'menu page 3');
    });

    test(
      'BUT-684: threads isHandwritten:true to LlmService.ocrRecipeImage',
      () async {
        await service.extractFromImage(
          Uint8List.fromList([1]),
          isHandwritten: true,
        );
        expect(llm.lastOcrIsHandwritten, isTrue);
      },
    );

    test('BUT-684: default omits handwriting flag (sends false)', () async {
      await service.extractFromImage(Uint8List.fromList([1]));
      expect(llm.lastOcrIsHandwritten, isFalse);
    });
  });

  group('extractFromPageText', () {
    test('asks limiter with fullExtraction operation type', () async {
      await service.extractFromPageText('<html/>', 'https://x.test');
      expect(
        limiter.seenOperations.single.llmType,
        LlmOperationType.fullExtraction,
      );
    });

    /// currentTier is the LAST tier that failed; the success result must
    /// be tagged with currentTier+1 so analytics can attribute the
    /// extraction to the LLM tier and not the last rule-based tier.
    test('success tier is currentTier+1 (default 3 → 4)', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(),
        estimatedCost: 0,
      );

      final result = await service.extractFromPageText(
        '<html/>',
        'https://example.com/recipe',
      );

      final success = result as ImportSuccess;
      expect(success.tier, 4);
      expect(success.pipeline, 'website');
      expect(success.method, 'llm-extraction');
      expect(success.metadata!['sourceUrl'], 'https://example.com/recipe');
    });

    test('explicit currentTier=5 → success tier is 6', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(),
        estimatedCost: 0,
      );

      final result = await service.extractFromPageText(
        '<html/>',
        'u',
        currentTier: 5,
      );

      expect((result as ImportSuccess).tier, 6);
    });

    test(
      'LLM success=false returns ImportFailure with server message',
      () async {
        llm.structureResponse = const StructureRecipeResponse(
          success: false,
          error: 'no recipe in html',
          estimatedCost: 0,
        );

        final result = await service.extractFromPageText('<html/>', 'u');

        expect(result, isA<ImportFailure>());
        expect((result as ImportFailure).message, 'no recipe in html');
      },
    );

    test(
      'a paid call that found nothing reports its cost (BUT-2239)',
      () async {
        llm.structureResponse = const StructureRecipeResponse(
          success: false,
          estimatedCost: 0.0012,
        );

        final result = await service.extractFromPageText('text', 'u');

        expect((result as ImportFailure).llmCost, 0.0012);
        expect(result.llmUse, {'usedLlm': true, 'llmCost': 0.0012});
      },
    );

    test('an answer with no cost was no call, and reports none', () async {
      llm.structureResponse = const StructureRecipeResponse(
        success: false,
        estimatedCost: 0,
      );

      final result = await service.extractFromPageText('text', 'u');

      expect((result as ImportFailure).llmCost, isNull);
      expect(result.llmUse, isEmpty);
    });

    test('passes sourceUrl through to LlmService', () async {
      await service.extractFromPageText('<html/>', 'https://src.test');
      expect(llm.lastStructureSourceUrl, 'https://src.test');
      expect(llm.lastStructureMode, StructureMode.extract);
    });
  });

  test("a post's text is read in post mode", () async {
    await service.extractFromPostText('2 ägg', 'https://src.test');
    expect(llm.lastStructureMode, StructureMode.post);
  });

  group('extractFromTranscript', () {
    /// Failure-mode test: when LLM can't structure a video transcript,
    /// we fall back to ImportNeedsAssistance (NOT ImportFailure) — the
    /// user still has the transcript text to salvage manually. The
    /// videoTitle becomes the suggestedTitle.
    test('LLM yields no recipe → ImportNeedsAssistance with transcript + '
        'videoTitle as suggested title', () async {
      llm.structureResponse = const StructureRecipeResponse(
        success: false,
        estimatedCost: 0,
      );

      final result = await service.extractFromTranscript(
        'today we are making pasta',
        'https://youtu.be/abc',
        videoTitle: 'How to make pasta',
      );

      expect(result, isA<ImportNeedsAssistance>());
      final assist = result as ImportNeedsAssistance;
      expect(assist.extractedText, 'today we are making pasta');
      expect(assist.suggestedTitle, 'How to make pasta');
    });

    test(
      'a paid call that found nothing reports its cost (BUT-2239)',
      () async {
        llm.structureResponse = const StructureRecipeResponse(
          success: false,
          estimatedCost: 0.0012,
        );

        final result = await service.extractFromTranscript('text', 'u');

        final assist = result as ImportNeedsAssistance;
        expect(assist.partialData, {'usedLlm': true, 'llmCost': 0.0012});
        expect(result.llmUse, {'usedLlm': true, 'llmCost': 0.0012});
      },
    );

    test('a transcript answered with no cost reports no call', () async {
      llm.structureResponse = const StructureRecipeResponse(
        success: false,
        estimatedCost: 0,
      );

      final result = await service.extractFromTranscript('text', 'u');

      expect((result as ImportNeedsAssistance).partialData, isEmpty);
      expect(result.llmUse, isEmpty);
    });

    test(
      'success → ImportSuccess(pipeline=video, tier=5, confidence=0.75)',
      () async {
        llm.structureResponse = StructureRecipeResponse(
          success: true,
          recipe: _extracted(),
          estimatedCost: 0.02,
        );

        final result = await service.extractFromTranscript(
          'transcript',
          'https://youtu.be/x',
          videoTitle: 'My Video',
        );

        final success = result as ImportSuccess;
        expect(success.pipeline, 'video');
        expect(success.tier, 5);
        expect(success.confidence, 0.75);
        expect(success.method, 'llm-transcript');
        expect(success.metadata!['videoTitle'], 'My Video');
      },
    );

    test('LlmException(rate-limited) → llmQuotaExceeded', () async {
      llm.structureThrow = const LlmException(
        'q',
        isRateLimited: true,
        retryAfter: Duration(seconds: 10),
      );

      final result = await service.extractFromTranscript('t', 'https://u.test');

      expect(result, isA<ImportFailure>());
      expect(
        (result as ImportFailure).errorCode,
        ImportErrorCode.llmQuotaExceeded,
      );
      expect(result.tier, 5);
      expect(result.pipeline, 'video');
    });

    test('asks in post mode, since a caption may lack steps', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(),
        estimatedCost: 0,
      );
      await service.extractFromTranscript('t', 'u');
      expect(llm.lastStructureMode, StructureMode.post);
    });
  });

  group('structured ingredients wiring (BUT-1228)', () {
    // This conversion seam builds the Recipe for ALL LLM-based imports:
    // TikTok/Instagram captions, photo vision fallback, URL Tier-6 fallback
    // and enhance mode. The Recipe it produces must PERSIST the LLM's
    // structured form (amount/unit/name), index-aligned with the raw
    // ingredient strings — the facade silently degrades misaligned data to
    // raw-only, so these assertions check core storage AND facade output.
    const structuredInput = [
      ExtractedIngredient(amount: 2, unit: 'dl', name: 'mjölk'),
      ExtractedIngredient(name: 'salt'),
      ExtractedIngredient(
        amount: 1.5,
        unit: 'tsk',
        name: 'socker',
        preparation: 'siktat',
      ),
    ];

    void expectStructuredWired(Recipe recipe) {
      final stored = recipe.core.structuredIngredients;
      expect(
        stored,
        isNotNull,
        reason:
            'structured data must be persisted on the core, '
            'not synthesized by the facade fallback',
      );
      expect(stored!.length, recipe.ingredients.length);
      for (var i = 0; i < stored.length; i++) {
        expect(
          stored[i].raw,
          recipe.ingredients[i],
          reason: 'entry $i must be index-aligned with ingredients[$i]',
        );
      }

      // Facade serves the stored data (proves alignment validation passed).
      final facade = recipe.structuredIngredients;
      expect(facade[0].amount, 2);
      expect(facade[0].unit, 'dl');
      expect(facade[0].name, 'mjölk');
      expect(
        facade[1].isStructured,
        isFalse,
        reason: 'amount-less line stays a raw-only entry',
      );
      expect(facade[1].name, 'salt');
      expect(facade[2].amount, 1.5);
      expect(facade[2].note, 'siktat');
    }

    test('extractFromTranscript (TikTok/Instagram path) recipe carries '
        'index-aligned structuredIngredients', () async {
      llm.structureResponse = StructureRecipeResponse(
        success: true,
        recipe: _extracted(ingredients: structuredInput),
        estimatedCost: 0,
      );

      final result =
          await service.extractFromTranscript(
                'caption text',
                'https://www.tiktok.com/@chef/video/1',
              )
              as ImportSuccess;

      expectStructuredWired(result.recipe);
    });

    test('extractFromImage (photo LLM fallback) recipe carries '
        'index-aligned structuredIngredients', () async {
      llm.ocrResponse = OcrRecipeImageResponse(
        success: true,
        recipe: _extracted(ingredients: structuredInput),
        estimatedCost: 0,
      );

      final result =
          await service.extractFromImage(
                Uint8List.fromList([1, 2, 3]),
              )
              as ImportSuccess;

      expectStructuredWired(result.recipe);
    });
  });

  test('a row the AI gives that is never food is left out, and the rows stay '
      'aligned (BUT-2697)', () async {
    llm.structureResponse = StructureRecipeResponse(
      success: true,
      recipe: _extracted(
        ingredients: const [
          ExtractedIngredient(amount: 3, name: 'ägg'),
          ExtractedIngredient(name: 'Dekoration'),
          ExtractedIngredient(name: 'muffinsformar'),
          ExtractedIngredient(name: 'dekoration', preparation: 'strössel'),
        ],
      ),
      estimatedCost: 0,
    );

    final result =
        await service.extractFromTranscript('caption text', 'https://u.test')
            as ImportSuccess;

    expect(result.recipe.ingredients, hasLength(2));
    expect(result.recipe.ingredients.first, contains('ägg'));
    expect(result.recipe.ingredients.last, contains('strössel'));
    expect(
      result.recipe.core.structuredIngredients!.map((i) => i.raw),
      result.recipe.ingredients,
    );
  });

  group('isAvailable', () {
    test('delegates to LlmService.isAvailable (true)', () async {
      llm.isAvailableValue = true;
      expect(await service.isAvailable(), isTrue);
      expect(llm.isAvailableCalls, 1);
    });

    test('delegates to LlmService.isAvailable (false)', () async {
      llm.isAvailableValue = false;
      expect(await service.isAvailable(), isFalse);
    });
  });
}
