import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/models/recipe/embedded_part.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/ingredient_data.dart';
import 'package:butlery/models/tagging/ingredient_lookup_result.dart';
import 'package:butlery/models/tagging/line_choices.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/interfaces/ingredient_repository.dart';
import 'package:butlery/services/tagging/config/allergen_config.dart';
import 'package:butlery/services/tagging/ingredient_lookup_service.dart';
import 'package:butlery/services/tagging/phases/tag_phase1_base.dart';
import 'package:butlery/services/tagging/phases/tag_phase2_derived.dart';
import 'package:butlery/services/tagging/phases/tag_phase3_complex.dart';
import 'package:butlery/services/tagging/phases/tag_phase4_mood.dart';
import 'package:butlery/services/tagging/phases/tag_phase5_cuisine.dart';
import 'package:butlery/services/tagging/tag_generator.dart';
import 'package:butlery/services/tagging/tagging_events_tracker.dart';
import 'package:butlery/services/tagging/tagging_service.dart';

import '../../../infrastructure/builders/recipe_builder.dart';
import '../../../infrastructure/builders/user_builder.dart';
import '../../../infrastructure/mocks/production_mocks.dart'
    show FakePermissionService;

// Mocks
class MockIngredientLookupService extends Mock
    implements IngredientLookupService {}

class MockTagGenerator extends Mock implements TagGenerator {}

class MockUserIngredientRepository extends Mock
    implements UserIngredientRepository {}

class MockTaggingEventsTracker extends Mock implements TaggingEventsTracker {}

void main() {
  late TaggingService service;
  late MockIngredientLookupService mockLookupService;
  late MockTagGenerator mockTagGenerator;
  late MockUserIngredientRepository mockUserIngredientRepo;

  setUpAll(() {
    // Register fallback values for mocktail
    registerFallbackValue(RecipeBuilder().build());
    registerFallbackValue(_createTestLookupResult());
    registerFallbackValue(const Duration(seconds: 30));
    registerFallbackValue(_createTestIngredientData());
    // BUT-1483: runPhase1/runPhase5 now take the resolved config-backed phase
    // as their first arg, so mocktail needs fallbacks for those types too.
    registerFallbackValue(TagPhase1Base());
    registerFallbackValue(TagPhase5Cuisine());
    // BUT-553: per-phase methods need Phase*Result fallbacks so mocktail
    // can match `any()` for the new runPhaseN signatures.
    registerFallbackValue(_createTestPhase1Result(_createTestLookupResult()));
    registerFallbackValue(
      Phase2Result(
        tags: const {},
        phase1: _createTestPhase1Result(_createTestLookupResult()),
      ),
    );
    registerFallbackValue(
      Phase3Result(
        tags: const {},
        phase1: _createTestPhase1Result(_createTestLookupResult()),
        phase2: Phase2Result(
          tags: const {},
          phase1: _createTestPhase1Result(_createTestLookupResult()),
        ),
      ),
    );
    registerFallbackValue(
      Phase4Result(
        tags: const {},
        phase1: _createTestPhase1Result(_createTestLookupResult()),
        phase2: Phase2Result(
          tags: const {},
          phase1: _createTestPhase1Result(_createTestLookupResult()),
        ),
        phase3: Phase3Result(
          tags: const {},
          phase1: _createTestPhase1Result(_createTestLookupResult()),
          phase2: Phase2Result(
            tags: const {},
            phase1: _createTestPhase1Result(_createTestLookupResult()),
          ),
        ),
      ),
    );
    registerFallbackValue(
      Phase5Result(
        tags: const {},
        phase4: Phase4Result(
          tags: const {},
          phase1: _createTestPhase1Result(_createTestLookupResult()),
          phase2: Phase2Result(
            tags: const {},
            phase1: _createTestPhase1Result(_createTestLookupResult()),
          ),
          phase3: Phase3Result(
            tags: const {},
            phase1: _createTestPhase1Result(_createTestLookupResult()),
            phase2: Phase2Result(
              tags: const {},
              phase1: _createTestPhase1Result(_createTestLookupResult()),
            ),
          ),
        ),
      ),
    );
    registerFallbackValue(
      Phase5ResultPartial(
        tags: const {},
        phase1: _createTestPhase1Result(_createTestLookupResult()),
      ),
    );
  });

  setUp(() {
    mockLookupService = MockIngredientLookupService();
    mockTagGenerator = MockTagGenerator();
    mockUserIngredientRepo = MockUserIngredientRepository();

    // Default stub for initialize/dispose
    when(() => mockLookupService.initialize()).thenAnswer((_) async {});
    when(() => mockLookupService.dispose()).thenAnswer((_) async {});

    // BUT-1483: the runner resolves the config-backed phase pair once per run
    // via the generator; give the mock a valid (boot) pair by default.
    when(
      () => mockTagGenerator.resolveConfigPhases(),
    ).thenReturn((
      phase1: TagPhase1Base(),
      phase5: TagPhase5Cuisine(),
      configVersion: null,
    ));

    final permissionService = FakePermissionService()
      ..setPermissionState(
        currentUser: UserBuilder().withId('injected-permission-uid').build(),
      );

    service = TaggingService(
      lookupService: mockLookupService,
      permissionService: permissionService,
      tagGenerator: mockTagGenerator,
      userIngredientRepository: mockUserIngredientRepo,
    );
  });

  group('TaggingService', () {
    group('H20: generateTags', () {
      test('returns TagResult for valid recipe', () async {
        // BUT-553: Service now delegates to TaggingPipelineRunner which
        // calls per-phase methods (runPhase1..5) on the generator instead
        // of `generate()`. The contract from the caller's view is
        // unchanged — non-null TagResult with tags from the pipeline.
        final recipe = RecipeBuilder().withTitle('Test Recipe').withIngredients(
          ['tomat', 'lök'],
        ).build();
        final lookupResult = _createTestLookupResult();
        final phase1Result = _createTestPhase1Result(lookupResult);
        final phase2Result = Phase2Result(
          tags: const {'p2'},
          phase1: phase1Result,
        );
        final phase3Result = Phase3Result(
          tags: const {'p3'},
          phase1: phase1Result,
          phase2: phase2Result,
        );
        final phase4Result = Phase4Result(
          tags: const {'p4'},
          phase1: phase1Result,
          phase2: phase2Result,
          phase3: phase3Result,
        );
        final phase5Result = Phase5Result(
          tags: const {'p5'},
          phase4: phase4Result,
        );
        final fakeAssemble = TagResult(
          tags: const {'p1', 'p2', 'p3', 'p4', 'p5'},
          allergenStatus: const {},
          dietaryStatus: const {},
          coverage: 1.0,
          unknownIngredients: const [],
          generatorVersion: kTagGeneratorVersion,
          generatedAt: DateTime.now(),
        );

        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => lookupResult);
        when(
          () => mockTagGenerator.runPhase1(any(), any(), any()),
        ).thenReturn(phase1Result);
        when(
          () => mockTagGenerator.runPhase2(any(), any()),
        ).thenReturn(phase2Result);
        when(
          () => mockTagGenerator.runPhase3(any(), any(), any()),
        ).thenReturn(phase3Result);
        when(
          () => mockTagGenerator.runPhase4(any(), any(), any(), any()),
        ).thenReturn(phase4Result);
        when(
          () => mockTagGenerator.runPhase5(any(), any(), any()),
        ).thenReturn(phase5Result);
        when(
          () => mockTagGenerator.assembleResult(
            ingredients: any(named: 'ingredients'),
            recipe: any(named: 'recipe'),
            phase1Result: any(named: 'phase1Result'),
            phase2Result: any(named: 'phase2Result'),
            phase3Result: any(named: 'phase3Result'),
            phase4Result: any(named: 'phase4Result'),
            phase5Result: any(named: 'phase5Result'),
            phase5PartialResult: any(named: 'phase5PartialResult'),
            isPartial: any(named: 'isPartial'),
            configVersion: any(named: 'configVersion'),
            phase1: any(named: 'phase1'),
          ),
        ).thenReturn(fakeAssemble);

        final result = await service.generateTags(recipe);

        expect(result, isNotNull);
        expect(result!.tags, isNotEmpty);
        verify(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: 'injected-permission-uid',
          ),
        ).called(1);
        // Each phase invoked exactly once on the happy path.
        verify(() => mockTagGenerator.runPhase1(any(), any(), any())).called(1);
        verify(() => mockTagGenerator.runPhase5(any(), any(), any())).called(1);
      });

      test('returns empty TagResult for recipe with no ingredients', () async {
        final recipe = RecipeBuilder()
            .withTitle('Empty Recipe')
            .withIngredients([])
            .build();

        final result = await service.generateTags(recipe);

        expect(result, isNotNull);
        expect(result!.tags, isEmpty);
        // Lookup should not be called for empty ingredients
        verifyNever(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        );
      });

      test(
        'returns partial result with safe defaults on lookup timeout',
        () async {
          // BUT-553: Lookup floor case — when the lookup phase errors
          // (or times out), the runner returns a safe-defaults TagResult
          // with `timeout-warning` and skips all downstream phases.
          final recipe = RecipeBuilder()
              .withTitle('Timeout Recipe')
              .withIngredients(['tomat'])
              .build();

          when(
            () => mockLookupService.lookupFromRaw(
              any(),
              userId: any(named: 'userId'),
            ),
          ).thenAnswer((_) async {
            throw TimeoutException('Lookup timeout');
          });

          final result = await service.generateTags(recipe);

          expect(result, isNotNull);
          // CRIT-4: Lookup error returns partial result with visible indicator.
          // (BUT-553 changed the generatorVersion from 'lookup_timeout' to
          // 'lookup_<outcome>' — for a TimeoutException it's still
          // 'lookup_timeout'; for other errors it's 'lookup_error'.)
          expect(result!.tags, contains('timeout-warning'));
          expect(result.isPartial, isTrue);
          expect(result.generatorVersion, 'lookup_timeout');
          expect(result.coverage, 0.0);
          expect(result.unknownIngredients, ['tomat']);
          // No phases should run when lookup fails.
          verifyNever(() => mockTagGenerator.runPhase1(any(), any(), any()));
        },
      );
    });

    group('H20: lookupIngredients', () {
      test('delegates to lookupService', () async {
        final lookupResult = _createTestLookupResult();

        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => lookupResult);

        final result = await service.lookupIngredients(['tomat', 'lök']);

        expect(result, isNotNull);
        expect(result!.matchedCount, 2);
        verify(
          () => mockLookupService.lookupFromRaw([
            'tomat',
            'lök',
          ], userId: 'injected-permission-uid'),
        ).called(1);
      });
    });

    group('BUT-2519: a missing baked-in part is never stored as FREE', () {
      const missingPart = [
        EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Sås',
          status: EmbeddedPartStatus.missing,
        ),
      ];
      const readyPart = [
        EmbeddedPart(
          heading: 'Sås',
          sourceTitle: 'Sås',
          status: EmbeddedPartStatus.ready,
        ),
      ];

      TagResult allFree() => TagResult(
        tags: const {'p1'},
        allergenStatus: const {
          'gluten': TriState.free,
          'dairy': TriState.contains,
        },
        dietaryStatus: const {
          'vegetarisk': TriState.free,
          'vegansk': TriState.contains,
        },
        coverage: 1.0,
        generatorVersion: kTagGeneratorVersion,
        generatedAt: DateTime(2026),
      );

      Recipe dish(List<EmbeddedPart> parts) => RecipeBuilder()
          .withTitle('Dillkött')
          .withIngredients(['tomat'])
          .build()
          .copyWith(embeddedParts: parts);

      void stubLookup() => when(
        () => mockLookupService.lookupFromRaw(
          any(),
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) async => _createTestLookupResult());

      void stubFullPipeline(TagResult assembled) {
        stubLookup();
        final p1 = _createTestPhase1Result(_createTestLookupResult());
        final p2 = Phase2Result(tags: const {}, phase1: p1);
        final p3 = Phase3Result(tags: const {}, phase1: p1, phase2: p2);
        final p4 = Phase4Result(
          tags: const {},
          phase1: p1,
          phase2: p2,
          phase3: p3,
        );
        when(
          () => mockTagGenerator.runPhase1(any(), any(), any()),
        ).thenReturn(p1);
        when(() => mockTagGenerator.runPhase2(any(), any())).thenReturn(p2);
        when(
          () => mockTagGenerator.runPhase3(any(), any(), any()),
        ).thenReturn(p3);
        when(
          () => mockTagGenerator.runPhase4(any(), any(), any(), any()),
        ).thenReturn(p4);
        when(
          () => mockTagGenerator.runPhase5(any(), any(), any()),
        ).thenReturn(Phase5Result(tags: const {}, phase4: p4));
        when(
          () => mockTagGenerator.assembleResult(
            ingredients: any(named: 'ingredients'),
            recipe: any(named: 'recipe'),
            phase1Result: any(named: 'phase1Result'),
            phase2Result: any(named: 'phase2Result'),
            phase3Result: any(named: 'phase3Result'),
            phase4Result: any(named: 'phase4Result'),
            phase5Result: any(named: 'phase5Result'),
            phase5PartialResult: any(named: 'phase5PartialResult'),
            isPartial: any(named: 'isPartial'),
            configVersion: any(named: 'configVersion'),
            phase1: any(named: 'phase1'),
          ),
        ).thenReturn(assembled);
      }

      test('generateTags turns the tagger\'s FREE into UNKNOWN', () async {
        stubFullPipeline(allFree());

        final result = await service.generateTags(dish(missingPart));

        expect(result!.allergenStatus, {
          'gluten': TriState.unknown,
          'dairy': TriState.contains,
        });
        expect(result.dietaryStatus, {
          'vegetarisk': TriState.unknown,
          'vegansk': TriState.contains,
        });
      });

      test(
        'the same pipeline output is kept as FREE with a ready part',
        () async {
          stubFullPipeline(allFree());

          final result = await service.generateTags(dish(readyPart));

          expect(result!.allergenStatus['gluten'], TriState.free);
          expect(result.dietaryStatus['vegetarisk'], TriState.free);
        },
      );

      test('generatePhase1Preview is capped too', () async {
        stubLookup();
        when(
          () => mockTagGenerator.generatePhase1Only(
            ingredients: any(named: 'ingredients'),
            recipe: any(named: 'recipe'),
          ),
        ).thenReturn(allFree());

        final preview = await service.generatePhase1Preview(dish(missingPart));
        final control = await service.generatePhase1Preview(dish(readyPart));

        expect(preview!.allergenStatus['gluten'], TriState.unknown);
        expect(preview.allergenStatus['dairy'], TriState.contains);
        expect(preview.dietaryStatus['vegetarisk'], TriState.unknown);
        expect(control!.allergenStatus['gluten'], TriState.free);
      });
    });

    group('BUT-2609: unmeasured allergens in steps withhold free-from', () {
      test('isNameOf matches exact/inflected or directional >=4/+3 compounds '
          'only', () {
        expect(TaggingService.isNameOf('falukorven', 'falukorv'), isTrue);
        expect(TaggingService.isNameOf('kyckling', 'kycklingfilé'), isTrue);
        expect(TaggingService.isNameOf('nudlar', 'äggnudlar'), isTrue);
        expect(TaggingService.isNameOf('korv', 'falukorv'), isTrue);
        // Directional & length guards prevent cross-allergen suppression.
        expect(TaggingService.isNameOf('äggnudlar', 'nudlar'), isFalse);
        expect(TaggingService.isNameOf('mjöl', 'mjölk'), isFalse);
        expect(TaggingService.isNameOf('mjölk', 'mjöl'), isFalse);
        expect(TaggingService.isNameOf('jordnötssmör', 'smör'), isFalse);
        expect(TaggingService.isNameOf('smördeg', 'smör'), isFalse);
        expect(TaggingService.isNameOf('mandelmjölk', 'mjölk'), isFalse);
        expect(TaggingService.isNameOf('sesampasta', 'pasta'), isFalse);
        expect(TaggingService.isNameOf('sesambröd', 'bröd'), isFalse);
        expect(TaggingService.isNameOf('ost', 'gräddost'), isFalse);
        expect(TaggingService.isNameOf('gräddost', 'ost'), isFalse);
        expect(TaggingService.isNameOf('mandel', 'grädde'), isFalse);
      });
      Recipe recipeWithStepMention() => RecipeBuilder()
          .withTitle('Tomatsoppa')
          .withIngredients(['tomat'])
          .withInstructions(['Rör ner grädde vid servering.'])
          .build();

      void stubPipelineForMentions(TagResult assembledForRecipe) {
        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => _createTestLookupResult());
        final p1 = _createTestPhase1Result(_createTestLookupResult());
        final p2 = Phase2Result(tags: const {}, phase1: p1);
        final p3 = Phase3Result(tags: const {}, phase1: p1, phase2: p2);
        final p4 = Phase4Result(
          tags: const {},
          phase1: p1,
          phase2: p2,
          phase3: p3,
        );
        when(
          () => mockTagGenerator.runPhase1(any(), any(), any()),
        ).thenReturn(p1);
        when(() => mockTagGenerator.runPhase2(any(), any())).thenReturn(p2);
        when(
          () => mockTagGenerator.runPhase3(any(), any(), any()),
        ).thenReturn(p3);
        when(
          () => mockTagGenerator.runPhase4(any(), any(), any(), any()),
        ).thenReturn(p4);
        when(
          () => mockTagGenerator.runPhase5(any(), any(), any()),
        ).thenReturn(Phase5Result(tags: const {}, phase4: p4));
        when(
          () => mockTagGenerator.assembleResult(
            ingredients: any(named: 'ingredients'),
            recipe: any(named: 'recipe'),
            phase1Result: any(named: 'phase1Result'),
            phase2Result: any(named: 'phase2Result'),
            phase3Result: any(named: 'phase3Result'),
            phase4Result: any(named: 'phase4Result'),
            phase5Result: any(named: 'phase5Result'),
            phase5PartialResult: any(named: 'phase5PartialResult'),
            isPartial: any(named: 'isPartial'),
            configVersion: any(named: 'configVersion'),
            phase1: any(named: 'phase1'),
          ),
        ).thenAnswer((invocation) {
          final r = invocation.namedArguments[#recipe] as Recipe;
          final isMention = r.core.ingredients.any(
            (line) => line.toLowerCase().contains('grädde'),
          );
          if (isMention) {
            return TagResult(
              tags: const {},
              allergenStatus: const {'mjolk': TriState.contains},
              dietaryStatus: const {},
              coverage: 1.0,
              generatorVersion: kTagGeneratorVersion,
              generatedAt: DateTime(2026),
            );
          }
          return assembledForRecipe;
        });
      }

      test(
        'turns all-FREE allergen status into UNKNOWN when step mentions dairy',
        () async {
          stubPipelineForMentions(
            TagResult(
              tags: const {'p1'},
              allergenStatus: const {'gluten': TriState.free},
              dietaryStatus: const {},
              coverage: 1.0,
              generatorVersion: kTagGeneratorVersion,
              generatedAt: DateTime(2026),
            ),
          );

          final result = await service.generateTags(recipeWithStepMention());

          expect(result!.allergenStatus['gluten'], TriState.unknown);
        },
      );

      test(
        'clears lineChoices even when top-level statuses have no FREE values',
        () async {
          const choices = LineChoices(
            lines: [
              ChoosableLine(
                index: 0,
                hash: 'abc123',
                alternatives: [
                  LineAlternative(
                    name: 'smör',
                    allergens: {'mjolk'},
                    diets: {},
                    known: true,
                  ),
                  LineAlternative(
                    name: 'olja',
                    allergens: {},
                    diets: {},
                    known: true,
                  ),
                ],
              ),
            ],
            freeAllergens: {'gluten'},
            freeDiets: {},
          );
          stubPipelineForMentions(
            TagResult(
              tags: const {'p1'},
              allergenStatus: const {},
              dietaryStatus: const {},
              coverage: 1.0,
              generatorVersion: kTagGeneratorVersion,
              generatedAt: DateTime(2026),
              lineChoices: choices,
            ),
          );

          final result = await service.generateTags(recipeWithStepMention());

          expect(result!.lineChoices, isNull);
        },
      );

      test(
        'clears household free-from even when top-level statuses have no FREE values',
        () async {
          const household = HouseholdTagResult(
            answers: {'tomat': 'tomat@v1'},
            coverage: 1.0,
            allergenStatus: {'gluten': TriState.free},
            dietaryStatus: {},
          );
          stubPipelineForMentions(
            TagResult(
              tags: const {'p1'},
              allergenStatus: const {},
              dietaryStatus: const {},
              coverage: 1.0,
              generatorVersion: kTagGeneratorVersion,
              generatedAt: DateTime(2026),
              household: household,
            ),
          );

          final result = await service.generateTags(recipeWithStepMention());

          expect(result!.household, isNull);
        },
      );

      test(
        'skips mention re-read when result has no free-from claims',
        () async {
          stubPipelineForMentions(
            TagResult(
              tags: const {'p1'},
              allergenStatus: const {'gluten': TriState.contains},
              dietaryStatus: const {'vegansk': TriState.unknown},
              coverage: 1.0,
              generatorVersion: kTagGeneratorVersion,
              generatedAt: DateTime(2026),
            ),
          );

          final result = await service.generateTags(recipeWithStepMention());

          expect(result!.allergenStatus['gluten'], TriState.contains);
          verify(
            () => mockLookupService.lookupFromRaw(
              any(),
              userId: any(named: 'userId'),
            ),
          ).called(1);
        },
      );

      test(
        'readTags swappedOut covers matching allergen-superset mention and '
        'fails closed on extra allergen, unknown mention, or failed tag read',
        () async {
          IngredientLookupResult knownResult(String swedish) =>
              IngredientLookupResult(
                matched: [
                  IngredientData(
                    id: swedish,
                    swedish: swedish,
                    english: swedish,
                    group: 'dairy',
                    properties: const {},
                  ),
                ],
                unmatched: const [],
                coverage: 1.0,
              );

          TagResult tagsOf(
            Map<String, TriState> allergens, {
            bool partial = false,
          }) => TagResult(
            tags: const {'p1'},
            allergenStatus: {
              for (final a in AllergenConfig.all) a.key: TriState.free,
              ...allergens,
            },
            dietaryStatus: const {},
            coverage: 1.0,
            isPartial: partial,
            generatorVersion: kTagGeneratorVersion,
            generatedAt: DateTime(2026),
          );

          var failMentionTagRead = false;
          var mentionUnknown = false;

          when(
            () => mockLookupService.lookupFromRaw(
              any(),
              userId: any(named: 'userId'),
            ),
          ).thenAnswer((invocation) async {
            final rows = invocation.positionalArguments.first as List<String>;
            final joined = rows.join(' ').toLowerCase();
            if (joined.contains('havremjölk')) return knownResult('havremjölk');
            if (joined.contains('mjölk')) {
              return mentionUnknown
                  ? const IngredientLookupResult(
                      matched: [],
                      unmatched: ['mjölk'],
                      coverage: 0.0,
                    )
                  : knownResult('mjölk');
            }
            if (joined.contains('grädde')) {
              return mentionUnknown
                  ? const IngredientLookupResult(
                      matched: [],
                      unmatched: ['grädde'],
                      coverage: 0.0,
                    )
                  : knownResult('grädde');
            }
            return knownResult('tomat');
          });

          final p1 = _createTestPhase1Result(_createTestLookupResult());
          final p2 = Phase2Result(tags: const {}, phase1: p1);
          final p3 = Phase3Result(tags: const {}, phase1: p1, phase2: p2);
          final p4 = Phase4Result(
            tags: const {},
            phase1: p1,
            phase2: p2,
            phase3: p3,
          );
          when(
            () => mockTagGenerator.runPhase1(any(), any(), any()),
          ).thenReturn(p1);
          when(() => mockTagGenerator.runPhase2(any(), any())).thenReturn(p2);
          when(
            () => mockTagGenerator.runPhase3(any(), any(), any()),
          ).thenReturn(p3);
          when(
            () => mockTagGenerator.runPhase4(any(), any(), any(), any()),
          ).thenReturn(p4);
          when(
            () => mockTagGenerator.runPhase5(any(), any(), any()),
          ).thenReturn(Phase5Result(tags: const {}, phase4: p4));
          when(
            () => mockTagGenerator.assembleResult(
              ingredients: any(named: 'ingredients'),
              recipe: any(named: 'recipe'),
              phase1Result: any(named: 'phase1Result'),
              phase2Result: any(named: 'phase2Result'),
              phase3Result: any(named: 'phase3Result'),
              phase4Result: any(named: 'phase4Result'),
              phase5Result: any(named: 'phase5Result'),
              phase5PartialResult: any(named: 'phase5PartialResult'),
              isPartial: any(named: 'isPartial'),
              configVersion: any(named: 'configVersion'),
              phase1: any(named: 'phase1'),
            ),
          ).thenAnswer((invocation) {
            final r = invocation.namedArguments[#recipe] as Recipe;
            final joined = r.core.ingredients.join(' ').toLowerCase();
            if (joined.contains('havremjölk')) {
              return tagsOf(const {
                'mjölk': TriState.free,
                'gluten': TriState.free,
              });
            }
            if (joined.contains('mjölk') || joined.contains('grädde')) {
              return tagsOf(
                const {'mjölk': TriState.contains, 'gluten': TriState.free},
                partial: failMentionTagRead,
              );
            }
            return tagsOf(const {
              'mjölk': TriState.free,
              'gluten': TriState.free,
            });
          });

          // 1. Matching swappedOut carrying dairy covers "grädde" in step.
          final covered = await service.readTags(
            recipeWithStepMention(),
            swappedOut: const ['2 dl grädde'],
          );
          expect(covered!.allergenStatus['gluten'], TriState.free);

          // 2. Plant milk swappedOut ("havremjölk", no dairy) does NOT cover
          // bare "mjölk" (contains dairy) in step.
          final plantMilk = await service.readTags(
            RecipeBuilder()
                .withTitle('Soppa')
                .withIngredients(['tomat'])
                .withInstructions(['Rör ner mjölk.'])
                .build(),
            swappedOut: const ['2 dl havremjölk'],
          );
          expect(plantMilk!.allergenStatus['gluten'], TriState.unknown);

          // 3. Unknown mention fails closed even when swappedOut matches.
          mentionUnknown = true;
          final unknown = await service.readTags(
            recipeWithStepMention(),
            swappedOut: const ['2 dl grädde'],
          );
          expect(unknown!.allergenStatus['gluten'], TriState.unknown);
          mentionUnknown = false;

          // 4. Failed/partial tag read on mention fails closed.
          failMentionTagRead = true;
          final failedRead = await service.readTags(
            recipeWithStepMention(),
            swappedOut: const ['2 dl grädde'],
          );
          expect(failedRead!.allergenStatus['gluten'], TriState.unknown);
          failMentionTagRead = false;

          // 5. Non-matching swappedOut does not cover an unrelated mention.
          final unrelated = await service.readTags(
            recipeWithStepMention(),
            swappedOut: const ['2 dl havremjölk'],
          );
          expect(unrelated!.allergenStatus['gluten'], TriState.unknown);
        },
      );
    });

    group('HIGH-1: generatePhase1Preview', () {
      test('looks ingredients up for the injected permission user', () async {
        final lookupResult = _createTestLookupResult();
        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => lookupResult);
        when(
          () => mockTagGenerator.generatePhase1Only(
            ingredients: any(named: 'ingredients'),
            recipe: any(named: 'recipe'),
          ),
        ).thenReturn(
          TagResult(
            tags: const {'p1'},
            allergenStatus: const {},
            dietaryStatus: const {},
            coverage: 1.0,
            unknownIngredients: const [],
            generatorVersion: kTagGeneratorVersion,
            generatedAt: DateTime.now(),
          ),
        );
        final recipe = RecipeBuilder().withTitle('Preview').withIngredients([
          'tomat',
        ]).build();

        final result = await service.generatePhase1Preview(recipe);

        expect(result, isNotNull);
        verify(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: 'injected-permission-uid',
          ),
        ).called(1);
      });
    });

    // BUT-2549: the saved names keep one name per line ("margarin" for
    // "smör eller margarin"), so tagging reads the lines as written.
    group('reads the lines as written, not the saved names', () {
      late Recipe recipe;

      setUp(() {
        recipe = RecipeBuilder().withTitle('Kaka').withIngredients([
          '50 g smör eller margarin',
        ]).build();
        recipe.core.ingredientsNormalized = ['margarin'];
        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => _createTestLookupResult());
      });

      List<String> lookedUp() =>
          verify(
                () => mockLookupService.lookupFromRaw(
                  captureAny(),
                  userId: any(named: 'userId'),
                ),
              ).captured.single
              as List<String>;

      test('in the import preview', () async {
        when(
          () => mockTagGenerator.generatePhase1Only(
            ingredients: any(named: 'ingredients'),
            recipe: any(named: 'recipe'),
          ),
        ).thenReturn(TagResult.empty());

        await service.generatePhase1Preview(recipe);

        expect(lookedUp(), ['50 g smör eller margarin']);
      });

      test('when the tags are made', () async {
        // Only the lookup's input is under test: it fails, and the result
        // of the failed run does not matter here.
        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenThrow(Exception('stop after the lookup'));

        await service.generateTags(recipe).catchError((_) => null);

        expect(lookedUp(), ['50 g smör eller margarin']);
      });

      test('in the unknown-ingredient list', () async {
        await service.getUnknownIngredients(recipe);

        expect(lookedUp(), ['50 g smör eller margarin']);
      });
    });

    group('H20: needsRetagging', () {
      test('returns true for recipe with no tagResult', () {
        final recipe = RecipeBuilder().withTitle('No Tags').withIngredients([
          'tomat',
        ]).build();

        expect(service.needsRetagging(recipe), isTrue);
      });

      test('returns true for recipe with old generator version', () {
        final recipe = _createRecipeWithTagResult(
          TagResult(
            tags: {'test'},
            allergenStatus: {},
            dietaryStatus: {},
            coverage: 1.0,
            unknownIngredients: [],
            generatorVersion: 'v0.0.1', // Old version
            generatedAt: DateTime.now(),
          ),
        );

        expect(service.needsRetagging(recipe), isTrue);
      });

      test('returns false for recipe with current generator version', () {
        final recipe = _createRecipeWithTagResult(
          TagResult(
            tags: {'test'},
            allergenStatus: {},
            dietaryStatus: {},
            coverage: 1.0,
            unknownIngredients: [],
            generatorVersion: kTagGeneratorVersion,
            generatedAt: DateTime.now(),
          ),
        );

        expect(service.needsRetagging(recipe), isFalse);
      });
    });

    // Note: saveUserIngredient requires authentication context which is not
    // available in unit tests. The method is tested in integration tests.

    group('H20: getUnknownIngredients', () {
      test('returns unmatched ingredients from lookup', () async {
        final recipe = RecipeBuilder()
            .withTitle('Partial Match')
            .withIngredients(['tomat', 'unknown1', 'unknown2'])
            .build();
        final lookupResult = IngredientLookupResult.fromLists(
          matched: [_createTestIngredientData()],
          unmatched: ['unknown1', 'unknown2'],
        );

        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => lookupResult);

        final result = await service.getUnknownIngredients(recipe);

        expect(result, hasLength(2));
        expect(result, contains('unknown1'));
        expect(result, contains('unknown2'));
      });

      test('returns empty list when all ingredients matched', () async {
        final recipe = RecipeBuilder().withTitle('Full Match').withIngredients([
          'tomat',
          'lök',
        ]).build();
        final lookupResult = _createTestLookupResult();

        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => lookupResult);

        final result = await service.getUnknownIngredients(recipe);

        expect(result, isEmpty);
      });
    });

    group('retagUserRecipes', () {
      late TaggingService realTagger;

      setUp(() {
        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) async => _createTestLookupResult());
        realTagger = TaggingService(
          lookupService: mockLookupService,
          permissionService: FakePermissionService(),
        );
      });

      List<Recipe> recipes(int count) => [
        for (var i = 0; i < count; i++)
          RecipeBuilder().withId('r$i').withIngredients([
            'tomat',
            'lök',
          ]).build(),
      ];

      test('saves every recipe with its tags, and a full batch reports '
          'progress once', () async {
        final saved = <Recipe>[];
        final progress = <(int, int)>[];

        final count = await realTagger.retagUserRecipes(
          userId: 'u1',
          getRecipes: () async => recipes(10),
          saveRecipe: (r) async => saved.add(r),
          onProgress: (current, total) => progress.add((current, total)),
        );

        expect(count, 10);
        expect(
          {for (final r in saved) r.id},
          {
            for (var i = 0; i < 10; i++) 'r$i',
          },
        );
        for (final r in saved) {
          expect(r.tagResult!.allergenStatus['mjölk'], TriState.free);
          expect(r.tagResult!.needsRetagging, isFalse);
        }
        expect(progress, [(10, 10)]);
      });

      test('a recipe that fails is left out of the count, and all failing is '
          'an error', () async {
        final count = await realTagger.retagUserRecipes(
          userId: 'u1',
          getRecipes: () async => recipes(2),
          saveRecipe: (r) async {
            if (r.id == 'r0') throw StateError('write refused');
            return true;
          },
        );
        expect(count, 1);

        await expectLater(
          realTagger.retagUserRecipes(
            userId: 'u1',
            getRecipes: () async => recipes(2),
            saveRecipe: (_) async => throw StateError('write refused'),
          ),
          throwsException,
        );
      });
    });

    // BUT-2701: updateRecipe answers false past the write limit.
    test('a save that answers false is not counted as retagged', () async {
      when(
        () => mockLookupService.lookupFromRaw(
          any(),
          userId: any(named: 'userId'),
        ),
      ).thenAnswer((_) async => _createTestLookupResult());
      final tagger = TaggingService(
        lookupService: mockLookupService,
        permissionService: FakePermissionService(),
      );
      final progress = <(int, int)>[];

      final count = await tagger.retagUserRecipes(
        userId: 'u1',
        getRecipes: () async => [
          for (final id in ['r0', 'r1', 'r2'])
            RecipeBuilder().withId(id).withIngredients(['tomat']).build(),
        ],
        saveRecipe: (r) async => r.id != 'r1',
        onProgress: (current, total) => progress.add((current, total)),
      );

      expect(count, 2);
      expect(progress, [(2, 3)]);
    });

    group('tagging metrics', () {
      late MockTaggingEventsTracker tracker;
      late TaggingService measured;

      setUp(() {
        tracker = MockTaggingEventsTracker();
        when(
          () => tracker.logTaggingPerformance(
            totalMs: any(named: 'totalMs'),
            lookupMs: any(named: 'lookupMs'),
            generateMs: any(named: 'generateMs'),
            ingredientCount: any(named: 'ingredientCount'),
            tagCount: any(named: 'tagCount'),
            coveragePercent: any(named: 'coveragePercent'),
            status: any(named: 'status'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => tracker.logRecipeTagged(
            recipeId: any(named: 'recipeId'),
            tagCount: any(named: 'tagCount'),
            coverage: any(named: 'coverage'),
            hasAllergens: any(named: 'hasAllergens'),
            hasDietary: any(named: 'hasDietary'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => tracker.logUnknownIngredients(
            unknownIngredients: any(named: 'unknownIngredients'),
            totalIngredients: any(named: 'totalIngredients'),
          ),
        ).thenAnswer((_) async {});
        measured = TaggingService(
          lookupService: mockLookupService,
          permissionService: FakePermissionService(),
          eventsTracker: tracker,
        );
      });

      Future<(int lookupMs, String status)> metricsWhen(
        Future<IngredientLookupResult> Function() lookup,
      ) async {
        when(
          () => mockLookupService.lookupFromRaw(
            any(),
            userId: any(named: 'userId'),
          ),
        ).thenAnswer((_) => lookup());
        await measured.generateTags(
          RecipeBuilder().withIngredients(['tomat', 'lök']).build(),
        );
        final captured = verify(
          () => tracker.logTaggingPerformance(
            totalMs: any(named: 'totalMs'),
            lookupMs: captureAny(named: 'lookupMs'),
            generateMs: any(named: 'generateMs'),
            ingredientCount: any(named: 'ingredientCount'),
            tagCount: any(named: 'tagCount'),
            coveragePercent: any(named: 'coveragePercent'),
            status: captureAny(named: 'status'),
          ),
        ).captured;
        return (captured.whereType<int>().single, captured.last as String);
      }

      test('a finished run is complete and carries the lookup time', () async {
        final (lookupMs, status) = await metricsWhen(
          () => Future.delayed(
            const Duration(milliseconds: 300),
            _createTestLookupResult,
          ),
        );

        expect(status, 'complete');
        expect(lookupMs, greaterThanOrEqualTo(290));
      });

      test('a lookup that times out, fails or finds nothing has its own '
          'status', () async {
        final (_, timedOut) = await metricsWhen(
          () async => throw TimeoutException('slow'),
        );
        expect(timedOut, 'lookup_timeout');

        final (_, failed) = await metricsWhen(
          () async => throw StateError('offline'),
        );
        expect(failed, 'lookup_error');

        final (_, unknown) = await metricsWhen(
          () async => IngredientLookupResult.fromLists(
            matched: [],
            unmatched: ['tomat', 'lök'],
          ),
        );
        expect(unknown, 'all_unknown');
      });
    });

    group('initialization', () {
      test('initializes lookup service on init', () async {
        await service.initialize();

        verify(() => mockLookupService.initialize()).called(1);
      });

      test('disposes lookup service on dispose', () async {
        await service.dispose();

        verify(() => mockLookupService.dispose()).called(1);
      });
    });
  });
}

// Helper functions to create test data
Recipe _createRecipeWithTagResult(TagResult tagResult, {String? id}) {
  return Recipe(
    core: RecipeCore(
      id: id,
      title: 'Test Recipe',
      description: 'A test recipe',
      ingredients: ['tomat', 'lök'],
      instructions: ['Step 1'],
      mealType: 'Middag',
      portions: 4,
      timeMinutes: 30,
      tagResult: tagResult,
    ),
    type: RecipeType.personal,
  );
}

IngredientLookupResult _createTestLookupResult() {
  return IngredientLookupResult.fromLists(
    matched: [
      _createTestIngredientData(id: 'tomato', swedish: 'tomat'),
      _createTestIngredientData(id: 'onion', swedish: 'lök'),
    ],
    unmatched: [],
  );
}

IngredientData _createTestIngredientData({
  String id = 'test-id',
  String swedish = 'test',
}) {
  return IngredientData(
    id: id,
    swedish: swedish,
    english: swedish,
    group: 'test',
    properties: const {},
  );
}

Phase1Result _createTestPhase1Result(IngredientLookupResult lookup) {
  return Phase1Result(
    tags: const {'p1-test'},
    allergenStatus: const {},
    dietaryStatus: const {},
    lookup: lookup,
  );
}
