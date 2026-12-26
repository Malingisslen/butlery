import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/models/parsing/field_result.dart';
import 'package:butlery/models/parsing/parse_metadata.dart';
import 'package:butlery/models/parsing/parsed_ingredient.dart';
import 'package:butlery/models/parsing/tier_result.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/llm/llm_models.dart';
import 'package:butlery/services/llm/llm_service.dart';
import 'package:butlery/services/parsing/swedish_units.dart';
import 'package:butlery/services/parsing/tiers/llm_tier.dart';
import 'package:butlery/services/parsing/tiers/parsing_context.dart';

/// Mock LlmService that returns canned responses.
class MockLlmService implements LlmService {
  StructureRecipeResponse? nextResponse;
  Exception? nextError;
  int callCount = 0;

  @override
  Future<StructureRecipeResponse> structureRecipe({
    required String text,
    StructureMode mode = StructureMode.extract,
    String? sourceUrl,
    Map<String, dynamic>? partialData,
  }) async {
    callCount++;
    if (nextError != null) throw nextError!;
    return nextResponse ??
        const StructureRecipeResponse(
          success: false,
          estimatedCost: 0.0,
        );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockFeatureFlags extends Mock implements FeatureFlagService {}

void main() {
  late MockLlmService mockLlmService;
  late LlmTier tier;

  ParsingContext createContext({
    String content =
        'A long enough recipe text for testing purposes that exceeds the minimum length requirement of fifty chars',
  }) {
    return ParsingContext.fromText(
      text: content,
      source: ImportSource.text,
      userId: 'test-user',
      parserVersion: '2.0.0',
    );
  }

  ExtractedRecipe validRecipe({
    String title = 'Pannkakor',
    int? portions = 4,
    String? yieldText,
    int? prepTime = 10,
    int? cookTime = 20,
    List<ExtractedIngredient>? ingredients,
    List<String>? instructions,
  }) {
    return ExtractedRecipe(
      title: title,
      portions: portions,
      yieldText: yieldText,
      prepTimeMinutes: prepTime,
      cookTimeMinutes: cookTime,
      ingredients:
          ingredients ??
          const [
            ExtractedIngredient(name: 'mjol', amount: 3, unit: 'dl'),
            ExtractedIngredient(name: 'mjolk', amount: 6, unit: 'dl'),
            ExtractedIngredient(name: 'agg', amount: 3),
          ],
      instructions:
          instructions ??
          const [
            'Blanda mjol och halva mjolken till en slat smet.',
            'Tillsatt resten av mjolken och aggen.',
            'Stek tunna pannkakor i smor.',
          ],
    );
  }

  setUp(() {
    mockLlmService = MockLlmService();
    tier = LlmTier(llmService: mockLlmService, getFeatureFlags: () => null);
  });

  group('LlmTier retry policy (BUT-1397)', () {
    // The retry predicate must inspect the typed LlmException, not its
    // localized toString(). Rate-limit + permanent errors must NOT be retried
    // (the old string-match predicate retried every error, hammering a denied
    // backend); only genuinely transient codes are retried.
    test(
      'does NOT retry a rate-limited LlmException — attempted once',
      () async {
        mockLlmService.nextError = const LlmException(
          'overloaded',
          code: 'resource-exhausted',
          isRateLimited: true,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isFalse);
        expect(mockLlmService.callCount, equals(1));
      },
    );

    test('does NOT retry a permanent invalid-argument LlmException', () async {
      mockLlmService.nextError = const LlmException(
        'bad input',
        code: 'invalid-argument',
      );

      await tier.parse(createContext());

      expect(mockLlmService.callCount, equals(1));
    });

    test('retries a transient unavailable LlmException', () async {
      mockLlmService.nextError = const LlmException(
        'backend down',
        code: 'unavailable',
      );

      await tier.parse(createContext());

      // maxRetries:2 ⇒ 2 total attempts for a retryable error.
      expect(mockLlmService.callCount, equals(2));
    });
  });

  group('LlmTier', () {
    test('returns medium confidence for all fields (not high)', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isTrue);
      final recipe = result.recipe!;

      // Title should be medium, not high
      expect(recipe.title.confidence, ParseConfidence.medium);
      expect(recipe.portions.confidence, ParseConfidence.medium);
      expect(recipe.ingredients.confidence, ParseConfidence.medium);
      expect(recipe.instructions.confidence, ParseConfidence.medium);

      // Per-ingredient confidence should be medium
      for (final ing in recipe.ingredients.value!) {
        expect(ing.confidence, ParseConfidence.medium);
      }
    });

    test('validates empty title triggers validation failure', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(title: ''),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      // Should still succeed with partial result (has valid ingredients)
      expect(result.success, isTrue);
      expect(result.recipe, isNotNull);
      expect(result.recipe!.title.confidence, ParseConfidence.failed);
      expect(result.recipe!.ingredients.hasValue, isTrue);
    });

    test('validates unreasonable portions triggers validation', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(portions: 999),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      // Should succeed with partial result — portions invalid but rest valid
      expect(result.success, isTrue);
      expect(result.recipe, isNotNull);
      // An out-of-range count is not stated, so no portions are stored.
      expect(result.recipe!.portions.value, isNull);
      expect(result.recipe!.portions.confidence, ParseConfidence.failed);
    });

    test(
      'a recipe the LLM reads without servings stores no portions',
      () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(portions: null),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        expect(result.recipe!.portions.value, isNull);
        expect(result.recipe!.portions.confidence, ParseConfidence.failed);
      },
    );

    test('a count the AI read as portions is what the recipe makes', () async {
      for (final title in ['Pannkakor', 'Se https://exempel.se']) {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(title: title, portions: 20),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(
          createContext(
            content:
                'Pannkakor. Ger 20 plättar. Blanda mjöl och mjölk till en '
                'slät smet och stek dem i smör.',
          ),
        );

        expect(result.recipe!.portions.value, isNull, reason: title);
        expect(result.recipe!.yieldText, '20 plättar', reason: title);
        expect(result.recipe!.toRecipeData()['yieldText'], '20 plättar');
      }
    });

    test('what the AI says it makes counts where the text reader finds '
        'nothing', () async {
      for (final title in ['Pannkakor', 'Se https://exempel.se']) {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            title: title,
            portions: null,
            yieldText: '20 plättar',
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.recipe!.yieldText, '20 plättar', reason: title);
      }
    });

    test('validates title containing URL triggers validation', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(title: 'https://evil.com/recipe'),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isTrue);
      expect(result.recipe!.title.confidence, ParseConfidence.failed);
    });

    test('validates time over 2880 minutes triggers validation', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(prepTime: 3000, cookTime: 0),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isTrue);
      expect(result.recipe!.totalTime.confidence, ParseConfidence.failed);
    });

    test('returns null when both title and ingredients are invalid', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(
          title: '',
          ingredients: const [],
        ),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isFalse);
      expect(result.failureReason, TierFailureReason.schemaValidationFailed);
    });

    test('P0-2 suspicious pattern check still works', () async {
      mockLlmService.nextResponse = StructureRecipeResponse(
        success: true,
        recipe: validRecipe(title: '<script>alert("xss")</script>'),
        estimatedCost: 0.01,
      );

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isFalse);
      expect(result.failureReason, TierFailureReason.invalidResponse);
    });

    test('handles LLM service returning unsuccessful response', () async {
      mockLlmService.nextResponse = const StructureRecipeResponse(
        success: false,
        estimatedCost: 0.01,
        error: 'Model unavailable',
      );

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isFalse);
      expect(result.failureReason, TierFailureReason.noData);
    });

    test('handles exception from LLM service', () async {
      mockLlmService.nextError = Exception('Network error');

      final context = createContext();
      final result = await tier.parse(context);

      expect(result.success, isFalse);
      expect(result.failureReason, TierFailureReason.parseError);
    });

    test('skips when content too short', () async {
      final context = createContext(content: 'too short');
      final result = await tier.parse(context);

      expect(result.success, isFalse);
      expect(result.failureReason, TierFailureReason.noData);
    });

    test('skips when llmService is null', () {
      final nullTier = LlmTier(llmService: null, getFeatureFlags: () => null);
      final context = createContext();
      expect(nullTier.shouldSkip(context), isTrue);
    });

    test(
      'threads promptVersion from response into successful TierResult',
      () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(),
          estimatedCost: 0.01,
          promptVersion: 'v3.1',
        );

        final context = createContext();
        final result = await tier.parse(context);

        expect(result.success, isTrue);
        expect(result.promptVersion, 'v3.1');
      },
    );

    test(
      'threads promptVersion into failed TierResult (no recipe path)',
      () async {
        mockLlmService.nextResponse = const StructureRecipeResponse(
          success: false,
          estimatedCost: 0.01,
          promptVersion: 'v3.1',
        );

        final context = createContext();
        final result = await tier.parse(context);

        expect(result.success, isFalse);
        expect(result.promptVersion, 'v3.1');
      },
    );

    // BUT-512: per-unit amount validation
    group('per-unit amount ceilings (BUT-512)', () {
      test('rejects 5000 kg salt as implausible', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'salt', amount: 5000, unit: 'kg'),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        // Above-ceiling kg → ingredient_amount_range → no valid ingredients
        // → partial recipe with failed ingredients → still has title.
        expect(result.recipe!.ingredients.confidence, ParseConfidence.failed);
      });

      test('keeps 2 kg flour (below ceiling)', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'mjol', amount: 2, unit: 'kg'),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        expect(result.recipe!.ingredients.value!.length, 1);
      });

      test('keeps unitless 50 (under unitless ceiling)', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'agg', amount: 50),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        expect(result.recipe!.ingredients.value!.length, 1);
      });

      test('rejects 200 dl (above per-unit ceiling 50)', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'mjolk', amount: 200, unit: 'dl'),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.recipe!.ingredients.confidence, ParseConfidence.failed);
      });
    });

    // BUT-516 kept an unknown unit out of scaling and the shopping list by
    // dropping the whole row. BUT-2699: the food stays, only the reading of
    // its amount goes.
    group('unknown unit (BUT-516, BUT-2699)', () {
      test('keeps the row and reads no amount from it', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'mjol', amount: 3, unit: 'dl'),
              ExtractedIngredient(name: 'vatten', amount: 2, unit: 'glass'),
              ExtractedIngredient(name: 'agg', amount: 3),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        final rows = result.recipe!.ingredients.value!;
        expect(rows.map((i) => i.name), ['mjol', 'vatten', 'agg']);
        expect(rows[1].originalLine, '2 glass vatten');
        expect(rows[1].quantity, isNull);
        expect(rows[1].unit, isNull);
      });

      test('keeps the potted and bunched herb units (kruka, bunt)', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'koriander', amount: 1, unit: 'kruka'),
              ExtractedIngredient(name: 'persilja', amount: 1, unit: 'bunt'),
              ExtractedIngredient(name: 'vatten', amount: 2, unit: 'glass'),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        final names = result.recipe!.ingredients.value!
            .map((i) => i.name)
            .toList();
        expect(names, ['koriander', 'persilja', 'vatten']);
        expect(result.recipe!.ingredients.value!.first.unit, 'kruka');
      });

      test('21 kruka koriander is above the herb-unit ceiling', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'koriander', amount: 21, unit: 'kruka'),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.recipe!.ingredients.confidence, ParseConfidence.failed);
      });

      test('every amount ceiling names a unit kSwedishUnits carries', () {
        expect(kSwedishUnits, containsAll(kMaxAmountByUnit.keys));
      });

      test('a recipe with only unknown units is still a recipe', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'mjölk', amount: 3, unit: 'kopp'),
              ExtractedIngredient(name: 'vatten', amount: 2, unit: 'mug'),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(
          result.recipe!.ingredients.value!.map((i) => i.originalLine),
          ['3 kopp mjölk', '2 mug vatten'],
        );
      });

      test('of two amounts of one food the known one is kept', () async {
        const known = ExtractedIngredient(name: 'mjölk', amount: 3, unit: 'dl');
        for (final other in const [
          ExtractedIngredient(name: 'mjölk', amount: 2, unit: 'mug'),
          ExtractedIngredient(name: 'mjölk'),
        ]) {
          for (final order in [
            [other, known],
            [known, other],
          ]) {
            mockLlmService.nextResponse = StructureRecipeResponse(
              success: true,
              recipe: validRecipe(ingredients: order),
              estimatedCost: 0.01,
            );
            final result = await tier.parse(createContext());
            final row = result.recipe!.ingredients.value!.single;
            expect((row.quantity, row.unit), ('3', 'dl'));
          }
        }
      });

      test('a repeat that offers another food is a row of its own', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'mjölk', amount: 2, unit: 'dl'),
              ExtractedIngredient(
                name: 'mjölk',
                amount: 1,
                unit: 'dl',
                preparation: 'eller mandeldryck',
              ),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(
          result.recipe!.ingredients.value!.map((i) => i.originalLine),
          ['2 dl mjölk', '1 dl mjölk (eller mandeldryck)'],
        );
      });

      test('keeps ingredients with empty/null unit (not unknown)', () async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(
            ingredients: const [
              ExtractedIngredient(name: 'agg', amount: 3),
              ExtractedIngredient(name: 'gurka', amount: 1, unit: ''),
            ],
          ),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        expect(result.recipe!.ingredients.value!.length, 2);
      });
    });

    // BUT-528: cap instruction count
    group('instruction count cap (BUT-528)', () {
      test('keeps recipe with exactly 50 instructions untouched', () async {
        final fifty = List.generate(
          50,
          (i) => 'Step ${i + 1}: do something useful for the recipe.',
        );
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(instructions: fifty),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        expect(result.recipe!.instructions.value!.length, 50);
      });

      test('truncates 100 instructions down to 50', () async {
        final hundred = List.generate(
          100,
          (i) => 'Step ${i + 1}: do something useful for the recipe.',
        );
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(instructions: hundred),
          estimatedCost: 0.01,
        );

        final result = await tier.parse(createContext());

        expect(result.success, isTrue);
        expect(result.recipe!.instructions.value!.length, 50);
        // Front-loaded — first 50 retained
        expect(result.recipe!.instructions.value!.first, contains('Step 1:'));
        expect(result.recipe!.instructions.value!.last, contains('Step 50:'));
      });
    });

    // BUT-540: defensive coverage for additional template-injection vectors.
    // _validateForSuspiciousPatterns runs across title, description,
    // instructions, ingredient names + preparations — any hit returns
    // failureReason: invalidResponse and drops the recipe.
    group('BUT-540: suspicious-pattern filter rejects template syntax', () {
      Future<TierResult> parseWithTitle(String title) async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(title: title),
          estimatedCost: 0.01,
        );
        return tier.parse(createContext());
      }

      test('rejects ERB / EJS template <% %>', () async {
        final result = await parseWithTitle('Pannkakor <% user.name %>');
        expect(result.success, isFalse);
        expect(result.failureReason, TierFailureReason.invalidResponse);
      });

      test('rejects Jinja / Twig template {% %}', () async {
        final result = await parseWithTitle(
          'Pannkakor {% if admin %}leak{% endif %}',
        );
        expect(result.success, isFalse);
        expect(result.failureReason, TierFailureReason.invalidResponse);
      });

      test('still rejects Mustache / Handlebars {{ }} (regression)', () async {
        final result = await parseWithTitle('Pannkakor {{user.email}}');
        expect(result.success, isFalse);
        expect(result.failureReason, TierFailureReason.invalidResponse);
      });

      test('still rejects JS template literal \${} (regression)', () async {
        final result = await parseWithTitle(r'Pannkakor ${process.env.KEY}');
        expect(result.success, isFalse);
        expect(result.failureReason, TierFailureReason.invalidResponse);
      });

      test('passes plain title with %-symbol (no template syntax)', () async {
        final result = await parseWithTitle('100% smör pannkakor');
        expect(result.success, isTrue);
      });
    });

    group('section-aware dedup (ingredient sections)', () {
      // Intention: same-name ingredients under DIFFERENT headings are
      // distinct rows (kanelbullar have smör in both Deg and Fyllning);
      // duplicates within the SAME heading still merge as before.
      Future<List<ParsedIngredient>> parseIngredients(
        List<ExtractedIngredient> ingredients,
      ) async {
        mockLlmService.nextResponse = StructureRecipeResponse(
          success: true,
          recipe: validRecipe(ingredients: ingredients),
          estimatedCost: 0.01,
        );
        final result = await tier.parse(createContext());
        expect(result.success, isTrue);
        return result.recipe!.ingredients.value!;
      }

      test('same name+unit in different sections stays two rows', () async {
        final parsed = await parseIngredients(const [
          ExtractedIngredient(
            name: 'smör',
            amount: 75,
            unit: 'g',
            section: 'Deg',
          ),
          ExtractedIngredient(
            name: 'smör',
            amount: 50,
            unit: 'g',
            section: 'Fyllning',
          ),
        ]);

        expect(parsed, hasLength(2));
        expect(parsed[0].section, 'Deg');
        expect(parsed[0].quantity, '75', reason: 'NOT summed to 125');
        expect(parsed[1].section, 'Fyllning');
        expect(parsed[1].quantity, '50');
      });

      test('duplicates within the same section still merge (sum)', () async {
        final parsed = await parseIngredients(const [
          ExtractedIngredient(
            name: 'socker',
            amount: 1,
            unit: 'dl',
            section: 'Deg',
          ),
          ExtractedIngredient(
            name: 'socker',
            amount: 0.5,
            unit: 'dl',
            section: 'Deg',
          ),
        ]);

        expect(parsed, hasLength(1));
        expect(parsed.single.quantity, '1.5');
        expect(
          parsed.single.section,
          'Deg',
          reason: 'merged entry must not lose its section',
        );
      });

      test('a food that came back only as a heading is a row', () async {
        final parsed = await parseIngredients(const [
          ExtractedIngredient(name: 'socker', section: 'Räkor'),
        ]);
        expect(
          [for (final i in parsed) (i.name, i.section)],
          [
            ('Räkor', null),
            ('socker', null),
          ],
        );
      });

      test(
        'sectionless duplicates keep merging (pre-section behavior)',
        () async {
          final parsed = await parseIngredients(const [
            ExtractedIngredient(name: 'salt', amount: 1, unit: 'tsk'),
            ExtractedIngredient(name: 'salt', amount: 1, unit: 'tsk'),
          ]);

          expect(parsed, hasLength(1));
          expect(parsed.single.quantity, '2');
          expect(parsed.single.section, isNull);
        },
      );

      test(
        'blank section collides with null section (no phantom group)',
        () async {
          final parsed = await parseIngredients(const [
            ExtractedIngredient(name: 'salt', amount: 1, unit: 'tsk'),
            ExtractedIngredient(
              name: 'salt',
              amount: 1,
              unit: 'tsk',
              section: '   ',
            ),
          ]);

          expect(parsed, hasLength(1), reason: "'   ' and null must merge");
          expect(parsed.single.section, isNull);
        },
      );

      group('kill switch OFF (acceptance criterion 19)', () {
        // With ingredient_section_capture OFF, sections are stripped BEFORE
        // dedup so same-name rows merge exactly as pre-feature — the mirror
        // of the 'stays two rows' test above.
        late _MockFeatureFlags flags;

        setUp(() {
          flags = _MockFeatureFlags();
          when(
            () => flags.isEnabled(FeatureFlags.ingredientSectionCapture),
          ).thenReturn(false);
          tier = LlmTier(
            llmService: mockLlmService,
            getFeatureFlags: () => flags,
          );
        });

        test('same name+unit across sections MERGE when capture off', () async {
          final parsed = await parseIngredients(const [
            ExtractedIngredient(
              name: 'smör',
              amount: 75,
              unit: 'g',
              section: 'Deg',
            ),
            ExtractedIngredient(
              name: 'smör',
              amount: 50,
              unit: 'g',
              section: 'Fyllning',
            ),
          ]);

          expect(
            parsed,
            hasLength(1),
            reason: 'flag off ⇒ sections stripped ⇒ rows merge as pre-feature',
          );
          expect(parsed.single.quantity, '125');
          expect(parsed.single.section, isNull);
        });

        test('a food given only as a heading is still a row', () async {
          final parsed = await parseIngredients(const [
            ExtractedIngredient(name: 'socker', section: 'Räkor'),
          ]);

          expect(parsed.map((i) => i.name), ['Räkor', 'socker']);
        });
      });
    });
  });
}
