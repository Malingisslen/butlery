import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/household_tag_result.dart';
import 'package:butlery/models/tagging/tag_result.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/services/tagging/tag_generator.dart'
    show kTagGeneratorVersion;
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/tagging/retagging_scheduler.dart';

import '../../../infrastructure/builders/recipe_builder.dart';

class MockTaggingService extends Mock implements TaggingService {}

void main() {
  late MockTaggingService mockTaggingService;
  late List<Recipe> recipes;
  late Map<String, Recipe> savedRecipes;
  late RetaggingScheduler scheduler;

  /// Helper: creates a recipe with the given id and tagResult.
  Recipe buildRecipe({required String id, TagResult? tagResult}) {
    final builder = RecipeBuilder()
        .withId(id)
        .withTitle('Recipe $id')
        .withIngredients(['tomat', 'lök']);
    if (tagResult != null) {
      builder.withTagResult(tagResult);
    }
    return builder.build();
  }

  /// Helper: creates a successful TagResult that should NOT trigger retagging.
  TagResult successTagResult() {
    return TagResult(
      tags: {'middag', 'kyckling'},
      allergenStatus: {},
      dietaryStatus: {},
      coverage: 0.85,
      generatedAt: DateTime.now(),
      generatorVersion: kTagGeneratorVersion,
    );
  }

  /// Helper: creates a TagResult marked as failed.
  TagResult failedTagResult() {
    return TagResult.failed(reason: 'Test failure');
  }

  /// Helper: creates a TagResult for lookup timeout.
  TagResult lookupTimeoutTagResult() {
    return TagResult(
      tags: {'timeout-warning'},
      allergenStatus: {},
      dietaryStatus: {},
      coverage: 0.0,
      unknownIngredients: ['tomat', 'lök'],
      generatedAt: DateTime.now(),
      generatorVersion: 'lookup_timeout',
      isPartial: true,
      errorReason: 'Ingredient lookup timed out',
    );
  }

  setUp(() {
    mockTaggingService = MockTaggingService();
    when(
      () => mockTaggingService.ingredientsReadAt(),
    ).thenAnswer((_) async => null);
    recipes = [];
    savedRecipes = {};

    scheduler = RetaggingScheduler(
      taggingService: mockTaggingService,
      getRecipes: () async => recipes,
      saveRecipe: (recipe) async => savedRecipes[recipe.id] = recipe,
    );
  });

  setUpAll(() {
    registerFallbackValue(RecipeBuilder().build());
    registerFallbackValue(DateTime(2026));
  });

  tearDown(() {
    scheduler.dispose();
  });

  group('RetaggingScheduler', () {
    group('normal retagging flow', () {
      test('should retag recipes with failed tagResult', () async {
        final recipe = buildRecipe(
          id: 'failed-1',
          tagResult: failedTagResult(),
        );
        recipes = [recipe];

        final successResult = successTagResult();
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => successResult);

        final count = await scheduler.triggerManualRetagging();

        expect(count, 1);
        expect(savedRecipes.containsKey('failed-1'), isTrue);
        verify(() => mockTaggingService.generateTags(any())).called(1);
      });

      test('should retag recipes with null tagResult', () async {
        final recipe = buildRecipe(id: 'null-tags', tagResult: null);
        recipes = [recipe];

        final successResult = successTagResult();
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => successResult);

        final count = await scheduler.triggerManualRetagging();

        expect(count, 1);
        expect(savedRecipes.containsKey('null-tags'), isTrue);
      });

      test('should retag recipes with lookup timeout tagResult', () async {
        final recipe = buildRecipe(
          id: 'timeout-1',
          tagResult: lookupTimeoutTagResult(),
        );
        recipes = [recipe];

        final successResult = successTagResult();
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => successResult);

        final count = await scheduler.triggerManualRetagging();

        expect(count, 1);
        expect(savedRecipes.containsKey('timeout-1'), isTrue);
      });

      test('should skip recipes with up-to-date tags', () async {
        final recipe = buildRecipe(
          id: 'good-1',
          tagResult: successTagResult(),
        );
        recipes = [recipe];

        final count = await scheduler.triggerManualRetagging();

        expect(count, 0);
        expect(savedRecipes.isEmpty, isTrue);
        verifyNever(() => mockTaggingService.generateTags(any()));
      });

      // BUT-2483: an older tagger's "nothing known" is not this one's.
      test('should retag a recipe an older tagger knew nothing in', () async {
        final recipe = buildRecipe(
          id: 'unknown-old',
          tagResult: TagResult.allUnknown(
            ['mysterious ingredient'],
          ).copyWith(generatorVersion: 'all_unknown'),
        );
        recipes = [recipe];
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => successTagResult());

        final count = await scheduler.triggerManualRetagging();

        expect(count, 1);
        expect(savedRecipes.containsKey('unknown-old'), isTrue);
      });

      test('should skip recipes with allUnknown tagResult', () async {
        final recipe = buildRecipe(
          id: 'unknown-1',
          tagResult: TagResult.allUnknown(['mysterious ingredient']),
        );
        recipes = [recipe];

        final count = await scheduler.triggerManualRetagging();

        expect(count, 0);
        verifyNever(() => mockTaggingService.generateTags(any()));
      });

      test('should return 0 when no recipes exist', () async {
        recipes = [];

        final count = await scheduler.triggerManualRetagging();

        expect(count, 0);
      });
    });

    // BUT-2483
    group('household answers', () {
      RetaggingScheduler withCheck(
        Future<Future<bool> Function(Recipe)?> Function() check,
      ) {
        final made = RetaggingScheduler(
          taggingService: mockTaggingService,
          getRecipes: () async => recipes,
          saveRecipe: (recipe) async => savedRecipes[recipe.id] = recipe,
          answerCheck: check,
        );
        addTearDown(made.dispose);
        return made;
      }

      setUp(() {
        recipes = [
          buildRecipe(id: 'known', tagResult: successTagResult()),
          buildRecipe(
            id: 'unknown',
            tagResult: TagResult.allUnknown(['zhoug']),
          ),
        ];
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => successTagResult());
      });

      test(
        'a recipe with other answers is retagged, also one with nothing known',
        () async {
          final all = withCheck(
            () async =>
                (_) async => true,
          );
          expect(await all.triggerManualRetagging(), 2);
          expect(savedRecipes.keys, unorderedEquals(['known', 'unknown']));
        },
      );

      test('only the recipes that differ', () async {
        final one = withCheck(
          () async =>
              (r) async => r.id == 'unknown',
        );
        expect(await one.triggerManualRetagging(), 1);
        expect(savedRecipes.keys, ['unknown']);
      });

      test('nothing while the answers are not read', () async {
        expect(await withCheck(() async => null).triggerManualRetagging(), 0);
      });

      test('a comparison that fails does not stop the other recipes', () async {
        recipes = [...recipes, buildRecipe(id: 'untagged')];
        final all = withCheck(
          () async =>
              (r) async => throw StateError('offline'),
        );
        expect(await all.triggerManualRetagging(), 1);
        expect(savedRecipes.keys, ['untagged']);
      });

      test('a recipe that keeps failing is still left alone', () async {
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => null);
        final all = withCheck(
          () async =>
              (_) async => true,
        );
        for (var i = 0; i < 4; i++) {
          await all.triggerManualRetagging();
        }
        verify(() => mockTaggingService.generateTags(any())).called(6);
      });
    });

    group('failure tracking', () {
      test('should skip recipe after 3 consecutive failures', () async {
        final recipe = buildRecipe(
          id: 'stubborn-1',
          tagResult: failedTagResult(),
        );
        recipes = [recipe];

        // generateTags returns a still-failed result every time
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => failedTagResult());

        // Attempt 1 — failure recorded (count becomes 1)
        await scheduler.triggerManualRetagging();
        // Attempt 2 — failure recorded (count becomes 2)
        await scheduler.triggerManualRetagging();
        // Attempt 3 — failure recorded (count becomes 3)
        await scheduler.triggerManualRetagging();

        // At this point the recipe has 3 failures, hitting the skip threshold.
        // Attempt 4 — _needsRetagging should return false, so generateTags
        // is NOT called again.
        reset(mockTaggingService);
        when(
          () => mockTaggingService.ingredientsReadAt(),
        ).thenAnswer((_) async => null);
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => failedTagResult());

        final count = await scheduler.triggerManualRetagging();

        expect(count, 0);
        verifyNever(() => mockTaggingService.generateTags(any()));
      });

      test('should count null result from generateTags as failure', () async {
        final recipe = buildRecipe(
          id: 'null-result-1',
          tagResult: failedTagResult(),
        );
        recipes = [recipe];

        // generateTags returns null (service error)
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => null);

        // 3 failures via null returns
        await scheduler.triggerManualRetagging();
        await scheduler.triggerManualRetagging();
        await scheduler.triggerManualRetagging();

        // 4th attempt: should be skipped
        reset(mockTaggingService);
        when(
          () => mockTaggingService.ingredientsReadAt(),
        ).thenAnswer((_) async => null);
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => null);

        final count = await scheduler.triggerManualRetagging();

        expect(count, 0);
        verifyNever(() => mockTaggingService.generateTags(any()));
      });

      test('should count thrown exception as failure', () async {
        final recipe = buildRecipe(
          id: 'exception-1',
          tagResult: failedTagResult(),
        );
        recipes = [recipe];

        when(
          () => mockTaggingService.generateTags(any()),
        ).thenThrow(Exception('Network error'));

        await scheduler.triggerManualRetagging();
        await scheduler.triggerManualRetagging();
        await scheduler.triggerManualRetagging();

        // 4th attempt: should be skipped
        reset(mockTaggingService);
        when(
          () => mockTaggingService.ingredientsReadAt(),
        ).thenAnswer((_) async => null);
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenThrow(Exception('Network error'));

        final count = await scheduler.triggerManualRetagging();

        expect(count, 0);
        verifyNever(() => mockTaggingService.generateTags(any()));
      });

      test(
        'should clear failure count when recipe succeeds after prior failures',
        () async {
          final recipe = buildRecipe(
            id: 'recoverable-1',
            tagResult: failedTagResult(),
          );
          recipes = [recipe];

          // First 2 calls fail
          var callCount = 0;
          when(() => mockTaggingService.generateTags(any())).thenAnswer((
            _,
          ) async {
            callCount++;
            if (callCount <= 2) {
              return failedTagResult();
            }
            return successTagResult();
          });

          // Attempt 1 — failure (count = 1)
          await scheduler.triggerManualRetagging();
          // Attempt 2 — failure (count = 2)
          await scheduler.triggerManualRetagging();
          // Attempt 3 — success (count cleared)
          final count = await scheduler.triggerManualRetagging();

          expect(count, 1);
          expect(savedRecipes.containsKey('recoverable-1'), isTrue);

          // Verify the saved recipe has the new successful tags
          final saved = savedRecipes['recoverable-1']!;
          expect(saved.core.tagResult, isNotNull);
          expect(saved.core.tagResult!.hasFailed, isFalse);
          expect(saved.core.tagResult!.generatorVersion, kTagGeneratorVersion);
        },
      );

      test(
        'should allow recipe to be retried after success clears failure count',
        () async {
          final recipe = buildRecipe(
            id: 'retry-after-success',
            tagResult: failedTagResult(),
          );
          recipes = [recipe];

          // Fail twice, then succeed
          var callCount = 0;
          when(() => mockTaggingService.generateTags(any())).thenAnswer((
            _,
          ) async {
            callCount++;
            if (callCount <= 2) return failedTagResult();
            return successTagResult();
          });

          await scheduler.triggerManualRetagging(); // fail 1
          await scheduler.triggerManualRetagging(); // fail 2
          await scheduler.triggerManualRetagging(); // success — clears count

          // Now if the recipe somehow needs retagging again (e.g., version bump),
          // it should NOT be blocked. Simulate this by making the saved recipe
          // have a failed tagResult again.
          recipes = [
            buildRecipe(
              id: 'retry-after-success',
              tagResult: failedTagResult(),
            ),
          ];
          savedRecipes.clear();

          reset(mockTaggingService);
          when(
            () => mockTaggingService.ingredientsReadAt(),
          ).thenAnswer((_) async => null);
          when(
            () => mockTaggingService.generateTags(any()),
          ).thenAnswer((_) async => successTagResult());

          final count = await scheduler.triggerManualRetagging();

          // Should process it again since failure count was cleared on success
          expect(count, 1);
          verify(() => mockTaggingService.generateTags(any())).called(1);
        },
      );
    });

    // BUT-2701
    group('saves', () {
      setUp(() {
        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer((_) async => successTagResult());
      });

      RetaggingScheduler saving(Future<Object?> Function(Recipe) save) {
        final made = RetaggingScheduler(
          taggingService: mockTaggingService,
          getRecipes: () async => recipes,
          saveRecipe: save,
        );
        addTearDown(made.dispose);
        return made;
      }

      test('a refused or failed save is not counted, and the recipe is tried '
          'again however often it happened', () async {
        recipes = [
          buildRecipe(id: 'a'),
          buildRecipe(id: 'b'),
        ].map((r) => r.copyWith(tagResult: failedTagResult())).toList();
        var works = false;
        final made = saving((recipe) async {
          if (works) return true;
          if (recipe.id == 'a') return false;
          throw StateError('offline');
        });

        for (var i = 0; i < 4; i++) {
          expect(await made.triggerManualRetagging(), 0);
        }
        works = true;
        expect(await made.triggerManualRetagging(), 2);
      });

      test('a run that fills its last batch exactly reads once per batch and '
          'ends without a pause after it', () {
        fakeAsync((async) {
          recipes = [
            for (var i = 0; i < 20; i++)
              buildRecipe(id: 'r$i', tagResult: failedTagResult()),
          ];
          var reads = 0;
          final made = RetaggingScheduler(
            taggingService: mockTaggingService,
            getRecipes: () async {
              reads++;
              return recipes;
            },
            saveRecipe: (_) async => true,
          );
          addTearDown(made.dispose);

          int? count;
          made.triggerManualRetagging().then((c) => count = c);
          // One pause, between the two batches.
          async.elapse(const Duration(seconds: 5));

          expect(count, 20);
          // The first list, then one read for each of the two batches.
          expect(reads, 3);
        });
      });

      test('a recipe edited while the run is under way is not written back '
          'as it was', () {
        fakeAsync((async) {
          recipes = [
            for (var i = 0; i < 12; i++)
              buildRecipe(id: 'r$i', tagResult: failedTagResult()),
          ];
          final saved = <Recipe>[];
          saving((r) async => saved.add(r)).triggerManualRetagging();
          async.elapse(const Duration(seconds: 1));
          expect(saved, hasLength(10));

          // Edited, still to be tagged; and edited with new tags already.
          recipes = [
            ...recipes.take(10),
            recipes[10].copyWith(title: 'Nytt namn'),
            recipes[11].copyWith(tagResult: successTagResult()),
          ];
          async.elapse(const Duration(seconds: 10));

          expect(saved, hasLength(11));
          expect(saved.last.title, 'Nytt namn');
        });
      });
    });

    group('when the ingredients change', () {
      final before = DateTime.utc(2026, 12, 1);
      final after = DateTime.utc(2026, 12, 20);
      const newer = '99.0.0';
      late DateTime? readAt;
      late int tried;
      late void Function() changed;

      TagResult milk(TriState status, {String? version, DateTime? at}) =>
          TagResult(
            tags: {'pasta'},
            allergenStatus: {'mjölk': status},
            dietaryStatus: const {},
            coverage: 1,
            generatedAt: DateTime.utc(2026, 12, 2),
            generatorVersion: version ?? kTagGeneratorVersion,
            ingredientsAt: at ?? before,
          );

      void finds(TagResult result) {
        Future<TagResult?> answer(_) async {
          tried++;
          return result.copyWith(ingredientsAt: readAt);
        }

        when(
          () => mockTaggingService.generateTags(any()),
        ).thenAnswer(answer);
        when(() => mockTaggingService.readTags(any())).thenAnswer(answer);
      }

      Future<int> run() async {
        final count = await scheduler.triggerManualRetagging();
        recipes = [for (final r in recipes) savedRecipes[r.id] ?? r];
        return count;
      }

      setUp(() {
        SharedPreferences.setMockInitialValues({});
        tried = 0;
        readAt = after;
        when(
          () => mockTaggingService.ingredientsReadAt(),
        ).thenAnswer((_) async => readAt);
        when(() => mockTaggingService.refreshIngredientsTo(any())).thenAnswer(
          (_) async => false,
        );
        when(() => mockTaggingService.addIngredientsListener(any())).thenAnswer(
          (call) => changed = call.positionalArguments.first as void Function(),
        );
        scheduler = RetaggingScheduler(
          taggingService: mockTaggingService,
          getRecipes: () async => recipes,
          saveRecipe: (recipe) async => savedRecipes[recipe.id] = recipe,
          userId: () => 'malin',
        );
      });

      test('a recipe whose answer changed is saved once, and one whose answer '
          'stands is not saved at all (BUT-2710)', () async {
        recipes = [
          buildRecipe(id: 'r1', tagResult: milk(TriState.free)),
          buildRecipe(id: 'r2', tagResult: milk(TriState.contains)),
        ];
        finds(milk(TriState.contains));

        expect(await run(), 1);
        expect(savedRecipes.keys, ['r1']);
        expect(
          savedRecipes['r1']!.core.tagResult!.allergenStatus['mjölk'],
          TriState.contains,
        );
        expect(tried, 2);

        savedRecipes.clear();
        expect(await run(), 0);
        expect(savedRecipes, isEmpty);
        expect(tried, 2, reason: 'nothing new, so nothing is tried');
      });

      test('what was tried is remembered over a restart', () async {
        recipes = [buildRecipe(id: 'r1', tagResult: milk(TriState.free))];
        finds(milk(TriState.free));
        await run();
        scheduler = RetaggingScheduler(
          taggingService: mockTaggingService,
          getRecipes: () async => recipes,
          saveRecipe: (recipe) async => savedRecipes[recipe.id] = recipe,
          userId: () => 'malin',
        );
        await run();
        expect(tried, 1);

        readAt = DateTime.utc(2026, 12, 21);
        await run();
        expect(tried, 2, reason: 'the registry has changed since');
      });

      test('a recipe that came in after the change is tried too', () async {
        finds(milk(TriState.contains));
        await run();
        recipes = [buildRecipe(id: 'late', tagResult: milk(TriState.free))];
        expect(await run(), 1);
      });

      test('one a newer app tagged is neither tagged nor saved, start after '
          'start (BUT-2709)', () async {
        recipes = [
          for (var i = 0; i < 5; i++)
            buildRecipe(
              id: 'r$i',
              tagResult: milk(TriState.free, version: newer, at: after),
            ),
        ];
        finds(milk(TriState.contains));
        for (var i = 0; i < 3; i++) {
          expect(await run(), 0);
        }
        expect(savedRecipes, isEmpty);
        expect(tried, 0);
      });

      test('household answers do not make an older app tag over a newer one '
          '(BUT-2709)', () async {
        recipes = [
          buildRecipe(
            id: 'r1',
            tagResult: milk(TriState.free, version: newer, at: after),
          ),
        ];
        finds(milk(TriState.contains));
        scheduler = RetaggingScheduler(
          taggingService: mockTaggingService,
          getRecipes: () async => recipes,
          saveRecipe: (recipe) async => savedRecipes[recipe.id] = recipe,
          answerCheck: () async =>
              (_) async => true,
          userId: () => 'malin',
        );
        expect(await run(), 0);
        expect(tried, 0);
      });

      test('a newer free goes when an older app finds none of the food any '
          'more', () async {
        recipes = [
          buildRecipe(
            id: 'r1',
            tagResult: milk(TriState.free, version: newer),
          ),
        ];
        finds(TagResult.allUnknown(const ['pasta']));
        expect(await run(), 1);
        final saved = savedRecipes['r1']!.core.tagResult!;
        expect(saved.generatorVersion, 'stale-properties@$newer');
        expect(saved.needsRetagging, isTrue);
      });

      test('a recipe that rests on household answers waits until they are '
          'read', () async {
        final stored = milk(TriState.contains).copyWith(
          household: const HouseholdTagResult(
            answers: {'zhoug': 'koriander#0123456789abcdef'},
            coverage: 1,
            allergenStatus: {},
            dietaryStatus: {},
          ),
        );
        recipes = [buildRecipe(id: 'r1', tagResult: stored)];
        finds(milk(TriState.unknown));
        expect(await run(), 0);
        expect(tried, 0);
      });

      test('an older app takes back a newer free that new ingredients '
          'contradict, once, and leaves the rest as it was', () async {
        recipes = [
          buildRecipe(
            id: 'r1',
            tagResult: milk(TriState.free, version: newer),
          ),
        ];
        finds(milk(TriState.contains));

        expect(await run(), 1);
        final marked = savedRecipes['r1']!.core.tagResult!;
        expect(marked.generatorVersion, 'stale-properties@$newer');
        expect(marked.needsRetagging, isTrue);
        expect(marked.isFromNewerTagger, isTrue);
        expect(marked.staleAt, after);
        expect(marked.tags, {'pasta'});

        savedRecipes.clear();
        expect(await run(), 0);
        expect(savedRecipes, isEmpty);
      });

      test('an older app that would find more free leaves a newer contains '
          'and says nothing of a key it does not have', () async {
        recipes = [
          buildRecipe(
            id: 'r1',
            tagResult: milk(TriState.contains, version: newer),
          ),
          buildRecipe(
            id: 'r2',
            tagResult: milk(TriState.free, version: newer).copyWith(
              allergenStatus: {'nytt': TriState.free},
            ),
          ),
        ];
        finds(milk(TriState.free));
        expect(await run(), 0);
      });

      test('a phone with older ingredients reads the registry again before it '
          'tags, and leaves the recipe when it cannot', () async {
        readAt = before;
        final stale = milk(TriState.contains).marked(staleAt: after);
        recipes = [buildRecipe(id: 'r1', tagResult: stale)];
        finds(milk(TriState.free));
        expect(await run(), 0);
        expect(tried, 0);

        when(
          () => mockTaggingService.refreshIngredientsTo(after),
        ).thenAnswer((_) async {
          readAt = after;
          return true;
        });
        expect(await run(), 1);
        expect(savedRecipes['r1']!.core.tagResult!.needsRetagging, isFalse);
      });

      test('a recipe without ingredients is not saved again', () async {
        final recipe = buildRecipe(id: 'r1', tagResult: TagResult.empty());
        recipes = [recipe.copyWith(ingredients: [])];
        finds(TagResult.empty());
        expect(await run(), 0);
        expect(savedRecipes, isEmpty);
      });

      test('recipes given up after three failures are tried again', () async {
        recipes = [buildRecipe(id: 'r1', tagResult: failedTagResult())];
        finds(failedTagResult());
        for (var i = 0; i < 4; i++) {
          await run();
        }
        expect(tried, 3);
        fakeAsync((async) {
          scheduler.scheduleRetaggingCheck();
          finds(milk(TriState.contains));
          changed();
          async.elapse(const Duration(seconds: 6));
        });
        expect(savedRecipes.keys, ['r1']);
      });

      test(
        'a lookup that failed in any way is not saved over an answer',
        () async {
          recipes = [
            buildRecipe(
              id: 'r1',
              tagResult: milk(TriState.contains, version: '1.0.0'),
            ),
          ];
          finds(
            milk(TriState.unknown).copyWith(generatorVersion: 'lookup_error'),
          );
          expect(await run(), 0);
          expect(savedRecipes, isEmpty);
        },
      );
    });

    group('concurrent retagging guard', () {
      test('should skip when retagging is already in progress', () async {
        final recipe = buildRecipe(
          id: 'concurrent-1',
          tagResult: failedTagResult(),
        );
        recipes = [recipe];

        // Make generateTags slow so we can trigger a second call
        when(() => mockTaggingService.generateTags(any())).thenAnswer(
          (_) => Future.delayed(
            const Duration(milliseconds: 100),
            () => successTagResult(),
          ),
        );

        // Start two retagging operations simultaneously
        final future1 = scheduler.triggerManualRetagging();
        final future2 = scheduler.triggerManualRetagging();

        final results = await Future.wait([future1, future2]);

        // One should succeed (1), the other should be skipped (0)
        expect(results, containsAll([0, 1]));
      });
    });
  });

  // BUT-2718: signed out while a run is going on.
  test('a disposed scheduler takes no further batch', () {
    SharedPreferences.setMockInitialValues({});
    recipes = [
      for (var i = 0; i < 25; i++)
        buildRecipe(id: 'r$i', tagResult: failedTagResult()),
    ];
    when(() => mockTaggingService.generateTags(any())).thenAnswer((_) async {
      scheduler.dispose();
      return successTagResult();
    });

    fakeAsync((async) {
      scheduler.scheduleRetaggingCheck();
      async.elapse(const Duration(minutes: 5));
    });

    // The batch already started is finished.
    verify(() => mockTaggingService.generateTags(any())).called(10);
  });
}
