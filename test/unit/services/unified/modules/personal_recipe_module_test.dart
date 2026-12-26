/// Unit tests for PersonalRecipeModule
///
/// Tests validation, auth guards, cache loading, repository access,
/// and sync status. FakeJsonCacheHelper and MockRecipeServiceAdapter
/// have concrete @override methods, so we use their built-in behavior
/// instead of when() stubs. MockRecipeRepository has no concrete
/// overrides and IS stubbable with when().
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/core/rate_limiting/rate_limiter.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/realtime_sync_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/services/feature_flags/recipe_invitations_gate.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';
import 'package:butlery/services/tagging/tagging_service.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/recipe/heirloom_metadata.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe/recipe_origin.dart';
import 'package:butlery/models/recipe/source_artefact.dart';
import 'package:butlery/models/tagging/tag_overrides.dart';
import 'package:butlery/models/tagging/tri_state.dart';

import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/helpers/correction_reader.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../infrastructure/di/test_service_locator.dart';

void main() {
  group('PersonalRecipeModule', () {
    late PersonalRecipeModule module;
    late MockRecipeRepository mockRepository;
    late FakeJsonCacheHelper mockCacheHelper;
    late MockRecipeServiceAdapter mockServiceAdapter;
    late Recipe testRecipe;

    String? currentUserId;
    String? currentUserDisplayName;
    String? lastError;
    int notifyListenersCalled = 0;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      registerFallbackValue(RecipeFactory.build());
      registerFallbackValue(SyncOperation.update);
    });

    setUp(() async {
      await TestServiceLocator.initialize();
      // Its bucket of ten creates is shared by the whole process.
      RateLimiter().reset();

      mockRepository = MockRecipeRepository();
      mockCacheHelper = FakeJsonCacheHelper();
      mockServiceAdapter = MockRecipeServiceAdapter();

      currentUserId = 'test-user-123';
      currentUserDisplayName = 'Test User';
      lastError = null;
      notifyListenersCalled = 0;

      module = PersonalRecipeModule(
        recipeRepository: mockRepository,
        getCacheHelper: () => mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        getCurrentUserDisplayName: () => currentUserDisplayName,
        setError: (error) => lastError = error,
        notifyListeners: () => notifyListenersCalled++,
        getServiceAdapter: () => mockServiceAdapter,
        getFeatureFlags: () => null,
        getRealtimeSync: () => null,
        getAuditRepository: () => null,
      );

      testRecipe = RecipeFactory.build(
        id: 'test-recipe-1',
        title: 'Köttbullar',
        description: 'Svenska köttbullar',
        createdBy: 'test-user-123',
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Validation', () {
      test('should validate valid recipe data', () {
        final isValid = module.validateRecipeData(
          title: 'Köttbullar',
          ingredients: ['500g köttfärs'],
          instructions: ['Blanda allt'],
        );
        expect(isValid, isTrue);
        expect(lastError, isNull);
      });

      test('should reject empty title', () {
        final isValid = module.validateRecipeData(
          title: '  ',
          ingredients: ['ingredient'],
          instructions: ['step'],
        );
        expect(isValid, isFalse);
        expect(lastError, isNotNull);
      });

      test('should reject empty ingredients', () {
        final isValid = module.validateRecipeData(
          title: 'Test',
          ingredients: [],
          instructions: ['step'],
        );
        expect(isValid, isFalse);
        expect(lastError, isNotNull);
      });

      test('should reject empty instructions', () {
        final isValid = module.validateRecipeData(
          title: 'Test',
          ingredients: ['ingredient'],
          instructions: [],
        );
        expect(isValid, isFalse);
        expect(lastError, isNotNull);
      });
    });

    group('Ownership', () {
      test('should detect own recipe', () {
        expect(module.isOwnRecipe(testRecipe), isTrue);
      });

      test('should detect other users recipe', () {
        final otherRecipe = RecipeFactory.build(createdBy: 'other-user');
        expect(module.isOwnRecipe(otherRecipe), isFalse);
      });

      test('should return false when not authenticated', () {
        currentUserId = null;
        expect(module.isOwnRecipe(testRecipe), isFalse);
      });
    });

    group('Auth Guards', () {
      test('should fail creation when not authenticated', () async {
        currentUserId = null;
        final result = await module.createPersonalRecipe(
          title: 'Test',
          ingredients: ['test'],
          instructions: ['test'],
        );
        expect(result, isNull);
        expect(lastError, isNotNull);
      });

      test('should fail creation with empty title', () async {
        final result = await module.createPersonalRecipe(
          title: '',
          ingredients: ['test'],
          instructions: ['test'],
        );
        expect(result, isNull);
        expect(lastError, isNotNull);
      });

      test('a created recipe carries parsed ingredients', () async {
        // The menu's shopping list sums amounts from these; without them
        // '1 gul lök' from three recipes became one row of 1.
        final id = await module.createPersonalRecipe(
          title: 'Kycklingcurry',
          ingredients: ['1 gul lök', '2 msk currypulver', 'Salt'],
          instructions: ['Koka'],
        );
        expect(id, isNotNull);

        final saved = module.popLastCreatedRecipe()!;
        final structured = saved.core.structuredIngredients!;
        expect(structured[0].amount, 1);
        expect(structured[0].name, 'gul lök');
        expect(structured[1].amount, 2);
        expect(structured[1].unit, 'msk');
        expect(structured[2].amount, isNull);
      });

      group('ingredient registry links', () {
        late _MockIngredientIdResolver resolver;

        PersonalRecipeModule moduleWith(IngredientIdResolver? resolver) =>
            PersonalRecipeModule(
              recipeRepository: mockRepository,
              getCacheHelper: () => mockCacheHelper,
              getCurrentUserId: () => currentUserId,
              getCurrentUserDisplayName: () => currentUserDisplayName,
              setError: (error) => lastError = error,
              notifyListeners: () => notifyListenersCalled++,
              getServiceAdapter: () => mockServiceAdapter,
              getFeatureFlags: () => null,
              getRealtimeSync: () => null,
              getAuditRepository: () => null,
              ingredientIdResolver: resolver,
            );

        setUpAll(() => registerFallbackValue(<RecipeIngredient>[]));

        setUp(() => resolver = _MockIngredientIdResolver());

        test(
          'a created recipe is stored with the ids the resolver found',
          () async {
            when(() => resolver.resolve(any())).thenAnswer(
              (invocation) async => [
                for (final row
                    in invocation.positionalArguments.first
                        as List<RecipeIngredient>)
                  row.withIngredientId(row.name == 'gul lök' ? 'onion' : null),
              ],
            );

            final linking = moduleWith(resolver);
            final id = await linking.createPersonalRecipe(
              title: 'Kycklingcurry',
              ingredients: ['1 gul lök', 'Salt'],
              instructions: ['Koka'],
            );
            expect(id, isNotNull);

            final rows = linking
                .popLastCreatedRecipe()!
                .core
                .structuredIngredients!;
            expect(rows.map((r) => r.ingredientId), ['onion', null]);
            expect(rows.map((r) => r.raw), ['1 gul lök', 'Salt']);
          },
        );

        test(
          'an updated recipe is re-linked, so a stale id is cleared',
          () async {
            when(() => resolver.resolve(any())).thenAnswer(
              (invocation) async => [
                for (final row
                    in invocation.positionalArguments.first
                        as List<RecipeIngredient>)
                  row.withIngredientId(null),
              ],
            );
            final stale = RecipeFactory.build(
              id: 'curry-1',
              createdBy: 'test-user-123',
              ingredients: ['1 gul lök'],
            );
            stale.core.structuredIngredients = const [
              RecipeIngredient(
                amount: 1,
                name: 'gul lök',
                raw: '1 gul lök',
                ingredientId: 'removed-from-registry',
              ),
            ];

            await moduleWith(resolver).updatePersonalRecipe(stale);

            final cached = Recipe.fromJson(
              (await mockCacheHelper.loadJson('curry-1'))!,
            );
            expect(
              cached.core.structuredIngredients!.single.ingredientId,
              isNull,
            );
          },
        );

        test(
          'an imported recipe is re-linked, so an id from elsewhere is '
          'cleared',
          () async {
            when(() => resolver.resolve(any())).thenAnswer(
              (invocation) async => [
                for (final row
                    in invocation.positionalArguments.first
                        as List<RecipeIngredient>)
                  row.withIngredientId(null),
              ],
            );
            final exported = RecipeFactory.build(
              id: 'curry-2',
              createdBy: 'someone-else',
              ingredients: ['1 gul lök'],
            );
            exported.core.structuredIngredients = const [
              RecipeIngredient(
                amount: 1,
                name: 'gul lök',
                raw: '1 gul lök',
                ingredientId: 'not-in-this-registry',
              ),
            ];

            final ids = await moduleWith(
              resolver,
            ).importRecipesFromData([exported.toJson()]);
            expect(ids, hasLength(1));

            final cached = Recipe.fromJson(
              (await mockCacheHelper.loadJson('curry-2'))!,
            );
            expect(
              cached.core.structuredIngredients!.single.ingredientId,
              isNull,
            );
          },
        );
      });

      test('isOwnerCopy reaches the stored recipe, plain title kept', () async {
        await module.createPersonalRecipe(
          title: 'Kycklingcurry',
          ingredients: ['Salt'],
          instructions: ['Koka'],
          isOwnerCopy: true,
        );
        final copy = module.popLastCreatedRecipe()!;
        expect(copy.title, 'Kycklingcurry');
        expect(copy.isOwnerCopy, isTrue);

        await module.createPersonalRecipe(
          title: 'Kycklingcurry',
          ingredients: ['Salt'],
          instructions: ['Koka'],
        );
        expect(module.popLastCreatedRecipe()!.isOwnerCopy, isFalse);
      });

      group('BUT-2280: a new recipe is stored whole', () {
        HeirloomMetadata heirloomBy(String uid) => HeirloomMetadata(
          sourceImageUrl: 'https://storage/heirloom/abc.jpg',
          writerName: 'Farmor Elsa',
          addedAt: DateTime(2026, 10, 7),
          addedByUserId: uid,
        );

        Recipe draft({
          required HeirloomMetadata heirloom,
          String createdBy = 'test-user-123',
        }) => Recipe(
          core: RecipeCore(
            id: 'form-id-1',
            title: '  Farmors bullar ',
            description: '',
            ingredients: const ['2 dl mjölk'],
            structuredIngredients: const [
              RecipeIngredient(
                amount: 2,
                unit: 'dl',
                name: 'mjölk',
                section: 'Degen',
                raw: '2 dl mjölk',
              ),
            ],
            instructions: const ['Baka.'],
            mealType: 'Middag',
            createdBy: createdBy,
            cookCount: 7,
            relatedRecipeIds: const ['bas-1'],
            sourceArtefact: SourceArtefact(
              type: SourceArtefactType.url,
              payload: 'https://example.com/bullar',
              fetchedAt: DateTime(2026, 10, 6),
            ),
            tagOverrides: const TagOverrides(addedTags: {'fika'}),
            sourceText: 'Farmors bullar\n2 dl mjölk',
            removedPhotoUrls: const ['https://example.com/a.jpg'],
          ),
          type: RecipeType.personal,
        )..core.heirloom = heirloom;

        test('keeps the id, sections, source, tag corrections and the '
            "user's own heirloom", () async {
          final heirloom = heirloomBy('test-user-123');

          final id = await module.createPersonalRecipeFrom(
            draft(heirloom: heirloom),
          );

          expect(id, 'form-id-1');
          final saved = module.popLastCreatedRecipe()!;
          expect(saved.id, 'form-id-1');
          expect(saved.title, 'Farmors bullar');
          expect(saved.core.heirloom, same(heirloom));
          expect(saved.core.structuredIngredients!.single.section, 'Degen');
          expect(
            saved.core.sourceArtefact!.payload,
            'https://example.com/bullar',
          );
          expect(saved.core.tagOverrides!.addedTags, {'fika'});
          expect(saved.core.relatedRecipeIds, ['bas-1']);
          expect(saved.core.createdBy, 'test-user-123');
          expect(saved.core.sourceText, 'Farmors bullar\n2 dl mjölk');
          expect(saved.core.removedPhotoUrls, ['https://example.com/a.jpg']);
        });

        test(
          'a draft with no owner yet keeps its tag corrections and source',
          () async {
            await module.createPersonalRecipeFrom(
              draft(heirloom: heirloomBy('test-user-123'), createdBy: ''),
            );

            final saved = module.popLastCreatedRecipe()!;
            expect(saved.core.tagOverrides!.addedTags, {'fika'});
            expect(saved.core.sourceArtefact, isNotNull);
            expect(saved.core.relatedRecipeIds, ['bas-1']);
          },
        );

        test("drops another person's heirloom and cook history", () async {
          await module.createPersonalRecipeFrom(
            draft(heirloom: heirloomBy('someone-else')),
          );

          final saved = module.popLastCreatedRecipe()!;
          expect(saved.core.heirloom, isNull);
          expect(saved.core.cookCount, isNull);
        });

        test("another person's recipe leaves their tags, source capture and "
            'related recipes behind', () async {
          await module.createPersonalRecipeFrom(
            draft(
              heirloom: heirloomBy('someone-else'),
              createdBy: 'someone-else',
            ),
          );

          final saved = module.popLastCreatedRecipe()!;
          expect(saved.core.tagOverrides, isNull);
          expect(saved.core.sourceArtefact, isNull);
          expect(saved.core.relatedRecipeIds, isNull);
          expect(saved.core.sourceText, isNull);
          expect(saved.core.removedPhotoUrls, isNull);
          expect(saved.core.structuredIngredients!.single.section, 'Degen');
        });
      });

      test('should fail update when not authenticated', () async {
        currentUserId = null;
        final result = await module.updatePersonalRecipe(testRecipe);
        expect(result, isFalse);
        expect(lastError, isNotNull);
      });

      test('should fail update for someone else\'s shared recipe', () async {
        final collaborative = Recipe.collaborative(
          title: 'Shared',
          description: 'desc',
          ingredients: ['a'],
          instructions: ['b'],
          mealType: 'Lunch',
          ownerId: 'someone-else',
          ownerDisplayName: 'Test User',
          memberPermissions: {},
        );
        final result = await module.updatePersonalRecipe(collaborative);
        expect(result, isFalse);
        expect(lastError, isNotNull);
      });

      test('should fail delete when not authenticated', () async {
        currentUserId = null;
        final result = await module.deletePersonalRecipe('recipe-1');
        expect(result, isFalse);
        expect(lastError, isNotNull);
      });
    });

    group('Cache Loading', () {
      test('should load cached personal recipes owned by user', () async {
        // Pre-populate cache with the mock's concrete behavior
        mockCacheHelper.setCacheState(
          cache: {'test-recipe-1': testRecipe.toJson()},
        );

        final recipes = await module.loadCachedPersonalRecipes();
        expect(recipes, hasLength(1));
        expect(recipes.first.id, equals('test-recipe-1'));
      });

      test('should skip recipes not owned by current user', () async {
        final otherRecipe = RecipeFactory.build(
          id: 'other-recipe',
          createdBy: 'other-user-456',
        );
        mockCacheHelper.setCacheState(
          cache: {'other-recipe': otherRecipe.toJson()},
        );

        final recipes = await module.loadCachedPersonalRecipes();
        expect(recipes, isEmpty);
      });

      test('leaves a cached recipe it cannot read on the device', () async {
        mockCacheHelper.setCacheState(
          cache: {
            'unreadable': {'core': 'not a map'},
          },
        );

        expect(await module.loadCachedPersonalRecipes(), isEmpty);
        expect(await mockCacheHelper.getAllKeys(), ['unreadable']);
      });

      test('should return empty list when cache is empty', () async {
        final recipes = await module.loadCachedPersonalRecipes();
        expect(recipes, isEmpty);
      });
    });

    group('Repository Operations', () {
      test('should get personal recipes stream', () {
        when(
          () => mockRepository.watchRecipes(any()),
        ).thenAnswer((_) => Stream.value([]));

        final stream = module.getPersonalRecipesStream();
        expect(stream, isNotNull);
        verify(() => mockRepository.watchRecipes('test-user-123')).called(1);
      });

      test('should return null stream when not authenticated', () {
        currentUserId = null;
        final stream = module.getPersonalRecipesStream();
        expect(stream, isNull);
      });

      test('should get personal recipes list', () async {
        when(
          () => mockRepository.fetchUserRecipes(any()),
        ).thenAnswer((_) async => [testRecipe]);

        final recipes = await module.getPersonalRecipesList();
        expect(recipes, isNotNull);
        expect(recipes!.length, equals(1));
      });

      test('should return null list when not authenticated', () async {
        currentUserId = null;
        final recipes = await module.getPersonalRecipesList();
        expect(recipes, isNull);
      });

      test('should handle repository fetch errors', () async {
        when(
          () => mockRepository.fetchUserRecipes(any()),
        ).thenThrow(Exception('Fetch error'));

        final recipes = await module.getPersonalRecipesList();
        expect(recipes, isNull);
      });
    });

    group('Sync Status', () {
      test('should default to synced for unknown recipe', () {
        expect(
          module.getSyncStatus('unknown'),
          equals(RecipeSyncStatus.synced),
        );
      });

      test('should return null lastSyncedAt for never-synced recipe', () {
        expect(module.getLastSyncedAt('unknown'), isNull);
      });

      test('should report not fresh for never-synced recipe', () {
        expect(module.isSyncFresh('unknown'), isFalse);
      });
    });

    group('Raw save (batch re-tag)', () {
      // "Uppdatera alla recept" saves through saveRecipeRaw. It used to sync
      // under an operation name neither sync path writes for, so the new tags
      // never reached Firebase.
      test('writes the recipe to Firebase', () async {
        final adapter = _RecordingAdapter();
        module = PersonalRecipeModule(
          recipeRepository: mockRepository,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          getCurrentUserDisplayName: () => currentUserDisplayName,
          setError: (error) => lastError = error,
          notifyListeners: () => notifyListenersCalled++,
          getServiceAdapter: () => adapter,
          getFeatureFlags: () => null,
          getRealtimeSync: () => null,
          getAuditRepository: () => null,
        );

        await module.saveRecipeRaw(testRecipe);
        await pumpEventQueue();

        expect(adapter.updatedIds, ['test-recipe-1']);
        expect(
          module.getSyncStatus('test-recipe-1'),
          RecipeSyncStatus.synced,
        );
      });
    });

    group('whom a saved copy came from (BUT-2660)', () {
      Future<Recipe> save(Recipe draft, {required bool gateOn}) async {
        final flags = _MockFeatureFlagService();
        when(() => flags.isEnabled(any())).thenReturn(gateOn);
        final adapter = _RecordingAdapter();
        module = PersonalRecipeModule(
          recipeRepository: mockRepository,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          getCurrentUserDisplayName: () => currentUserDisplayName,
          setError: (error) => lastError = error,
          notifyListeners: () => notifyListenersCalled++,
          getServiceAdapter: () => adapter,
          getFeatureFlags: () => null,
          getRealtimeSync: () => null,
          getAuditRepository: () => null,
          invitationsGate: RecipeInvitationsGate(
            featureFlags: () => flags,
            complete: true,
          ),
        );
        expect(await module.createPersonalRecipeFrom(draft), isNotNull);
        return module.popLastCreatedRecipe()!;
      }

      Recipe copyOfAnnas() =>
          testRecipe.copyWith()..core.origin = RecipeOrigin.copyFrom('anna');

      test('is saved while the gate is on, and kept on the device', () async {
        final saved = await save(copyOfAnnas(), gateOn: true);

        expect(saved.core.origin?.toMap(), {'copiedFromUserId': 'anna'});
        final cached = (await module.loadCachedPersonalRecipes()).single;
        expect(cached.core.origin?.toMap(), {'copiedFromUserId': 'anna'});
      });

      test('is not saved while the gate is off', () async {
        final saved = await save(copyOfAnnas(), gateOn: false);

        expect(saved.title, 'Köttbullar', reason: 'premise: it was saved');
        expect(saved.core.origin, isNull);
      });

      test('an edit keeps what the recipe has, gate or no gate', () async {
        await module.updatePersonalRecipe(copyOfAnnas());

        final cached = (await module.loadCachedPersonalRecipes()).single;
        expect(cached.core.origin?.toMap(), {'copiedFromUserId': 'anna'});
      });
    });

    group('Offline queue (BUT-2162)', () {
      late _MockOfflineQueue queue;
      late _RecordingAdapter adapter;

      setUp(() {
        queue = _MockOfflineQueue();
        adapter = _RecordingAdapter();
        when(() => queue.isQueueReady).thenReturn(true);
        when(
          () => queue.queueRecipeWrite(
            any(),
            any(),
            operation: any(named: 'operation'),
            queueTagging: any(named: 'queueTagging'),
          ),
        ).thenAnswer((_) async => 'op');
        when(
          () => queue.queueRecipeDelete(any(), any()),
        ).thenAnswer((_) async => true);
        module = PersonalRecipeModule(
          recipeRepository: mockRepository,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          getCurrentUserDisplayName: () => currentUserDisplayName,
          setError: (error) => lastError = error,
          notifyListeners: () => notifyListenersCalled++,
          getServiceAdapter: () => adapter,
          getFeatureFlags: () => null,
          getRealtimeSync: () => null,
          getAuditRepository: () => null,
          getOfflineQueue: () => queue,
        );
      });

      test('a new recipe is queued as a create, not sent', () async {
        final id = await module.createPersonalRecipe(title: 'Köttbullar');

        expect(id, isNotNull);
        final captured = verify(
          () => queue.queueRecipeWrite(
            captureAny(),
            'test-user-123',
            operation: SyncOperation.create,
            queueTagging: false,
          ),
        ).captured;
        expect((captured.single as Recipe).id, id);
        expect(adapter.updatedIds, isEmpty);
      });

      test('an edit is queued as an update', () async {
        final ok = await module.updatePersonalRecipe(testRecipe);

        expect(ok, isTrue);
        verify(
          () => queue.queueRecipeWrite(
            any(that: isA<Recipe>().having((r) => r.id, 'id', testRecipe.id)),
            'test-user-123',
            operation: SyncOperation.update,
            queueTagging: false,
          ),
        ).called(1);
      });

      test('a recipe whose tagging failed queues its tagging too', () async {
        final tagging = _MockTaggingService();
        when(() => tagging.generateTags(any())).thenThrow(Exception('down'));
        module = PersonalRecipeModule(
          recipeRepository: mockRepository,
          getCacheHelper: () => mockCacheHelper,
          getCurrentUserId: () => currentUserId,
          getCurrentUserDisplayName: () => currentUserDisplayName,
          setError: (error) => lastError = error,
          notifyListeners: () => notifyListenersCalled++,
          getServiceAdapter: () => adapter,
          getFeatureFlags: () => null,
          getRealtimeSync: () => null,
          getAuditRepository: () => null,
          getOfflineQueue: () => queue,
          taggingService: tagging,
        );

        await module.updatePersonalRecipe(testRecipe);

        verify(
          () => queue.queueRecipeWrite(
            any(),
            any(),
            operation: SyncOperation.update,
            queueTagging: true,
          ),
        ).called(1);
      });

      test('a delete is queued and leaves the local cache', () async {
        await mockCacheHelper.saveJson(testRecipe.id, testRecipe.toJson());

        final ok = await module.deletePersonalRecipe(testRecipe.id);

        expect(ok, isTrue);
        verify(
          () => queue.queueRecipeDelete(testRecipe.id, 'test-user-123'),
        ).called(1);
        expect(await mockCacheHelper.loadJson(testRecipe.id), isNull);
      });

      test('deleting a recipe whose deletion is already queued still '
          'succeeds', () async {
        when(
          () => queue.queueRecipeDelete(any(), any()),
        ).thenAnswer((_) async => false);

        final ok = await module.deletePersonalRecipe(testRecipe.id);

        expect(ok, isTrue);
      });

      test('without a ready queue the write goes to the server and is '
          'awaited', () async {
        when(() => queue.isQueueReady).thenReturn(false);

        await module.saveRecipeRaw(testRecipe);

        expect(adapter.updatedIds, [testRecipe.id]);
        verifyNever(
          () => queue.queueRecipeWrite(
            any(),
            any(),
            operation: any(named: 'operation'),
            queueTagging: any(named: 'queueTagging'),
          ),
        );
      });
    });

    group('Web save that loses a revision race (BUT-2401)', () {
      late _RecordingAdapter adapter;
      late List<(Recipe, Recipe)> announced;
      var announceFails = false;

      PersonalRecipeModule build() => PersonalRecipeModule(
        recipeRepository: mockRepository,
        getCacheHelper: () => mockCacheHelper,
        getCurrentUserId: () => currentUserId,
        getCurrentUserDisplayName: () => currentUserDisplayName,
        setError: (error) => lastError = error,
        notifyListeners: () => notifyListenersCalled++,
        getServiceAdapter: () => adapter,
        getFeatureFlags: () => null,
        getRealtimeSync: () => null,
        getAuditRepository: () => null,
        onRevisionConflict: (local, remote) async {
          announced.add((local, remote));
          if (announceFails) throw StateError('no banner');
        },
      );

      setUp(() {
        adapter = _RecordingAdapter();
        announced = [];
        announceFails = false;
      });

      test(
        'counts as saved, keeps the server version and announces both',
        () async {
          final remote = testRecipe.copyWith(title: 'Annan version');
          adapter.conflictWith = remote;
          final web = build();

          await web.saveRecipeRaw(testRecipe);

          expect(web.getSyncStatus(testRecipe.id), RecipeSyncStatus.synced);
          expect(announced, hasLength(1));
          expect(announced.single.$1.id, testRecipe.id);
          expect(announced.single.$2.title, 'Annan version');
          expect(
            jsonEncode(await mockCacheHelper.loadJson(testRecipe.id)),
            contains('Annan version'),
          );
          expect(web.takeConflictWinner(testRecipe.id)?.title, 'Annan version');
          expect(web.takeConflictWinner(testRecipe.id), isNull);
        },
      );

      test('a failing conflict notice still counts as saved', () async {
        adapter.conflictWith = testRecipe.copyWith(title: 'Annan version');
        announceFails = true;
        final web = build();

        await web.saveRecipeRaw(testRecipe);

        expect(web.getSyncStatus(testRecipe.id), RecipeSyncStatus.synced);
        expect(web.takeConflictWinner(testRecipe.id), isNotNull);
      });

      test(
        'with no injected callback the notice goes to the realtime sync '
        'service, as on the phone',
        () async {
          final realtime = _MockRealtimeSyncService();
          final remote = testRecipe.copyWith(title: 'Annan version');
          when(
            () => realtime.announceQueuedRecipeConflict(any(), any()),
          ).thenAnswer((_) async {});
          adapter.conflictWith = remote;
          final web = PersonalRecipeModule(
            recipeRepository: mockRepository,
            getCacheHelper: () => mockCacheHelper,
            getCurrentUserId: () => currentUserId,
            getCurrentUserDisplayName: () => currentUserDisplayName,
            setError: (error) => lastError = error,
            notifyListeners: () => notifyListenersCalled++,
            getServiceAdapter: () => adapter,
            getFeatureFlags: () => null,
            getRealtimeSync: () => realtime,
            getAuditRepository: () => null,
          );

          await web.saveRecipeRaw(testRecipe);

          verify(
            () => realtime.announceQueuedRecipeConflict(testRecipe, remote),
          ).called(1);
          expect(announced, isEmpty);
        },
      );

      test(
        'a save reads the pooled-ratings switch from the injected flags',
        () async {
          final flags = _MockFeatureFlagService();
          when(
            () => flags.isEnabled(FeatureFlags.enablePooledRatings),
          ).thenReturn(false);
          final web = PersonalRecipeModule(
            recipeRepository: mockRepository,
            getCacheHelper: () => mockCacheHelper,
            getCurrentUserId: () => currentUserId,
            getCurrentUserDisplayName: () => currentUserDisplayName,
            setError: (error) => lastError = error,
            notifyListeners: () => notifyListenersCalled++,
            getServiceAdapter: () => adapter,
            getFeatureFlags: () => flags,
            getRealtimeSync: () => null,
            getAuditRepository: () => null,
          );

          await web.saveRecipeRaw(testRecipe);

          verify(
            () => flags.isEnabled(FeatureFlags.enablePooledRatings),
          ).called(1);
        },
      );

      test(
        'a save without a conflict leaves no winner and no notice',
        () async {
          final web = build();

          await web.saveRecipeRaw(testRecipe);

          expect(announced, isEmpty);
          expect(web.takeConflictWinner(testRecipe.id), isNull);
        },
      );
    });

    group('Import', () {
      test('should fail import when not authenticated', () async {
        currentUserId = null;
        final ids = await module.importRecipesFromData([testRecipe.toJson()]);
        expect(ids, isEmpty);
        expect(lastError, isNotNull);
      });

      test('should return empty list for empty input', () async {
        final ids = await module.importRecipesFromData([]);
        expect(ids, isEmpty);
      });

      test('should import valid recipe data', () async {
        // MockRecipeServiceAdapter.createRecipe returns 'mock-recipe-<id>'
        final ids = await module.importRecipesFromData([testRecipe.toJson()]);
        expect(ids, hasLength(1));
        expect(notifyListenersCalled, equals(1));
      });

      test("another person's free from stays theirs (BUT-2607)", () async {
        Recipe corrected(String id, String owner) => RecipeFactory.build(id: id)
            .copyWith(
              tagOverrides: const TagOverrides(
                allergenOverrides: {'gluten': TriState.free},
              ),
            )
            .correctedBy(owner);

        await module.importRecipesFromData([
          corrected('theirs', 'someone-else').toJson(),
          corrected('own', currentUserId!).toJson(),
        ]);

        Future<Map<String, DateTime>> madeAt(String id) async =>
            Recipe.fromJson(
              (await mockCacheHelper.loadJson(id))!,
            ).tagOverrides!.allergenEditedAt;
        expect(await madeAt('theirs'), isEmpty);
        expect((await madeAt('own')).keys, ['gluten']);
      });
    });

    group('Export', () {
      test('should export cached personal recipes', () async {
        mockCacheHelper.setCacheState(
          cache: {'test-recipe-1': testRecipe.toJson()},
        );

        final exportData = await module.exportPersonalRecipes();
        expect(exportData, hasLength(1));
      });

      test('should return empty list when no recipes cached', () async {
        final exportData = await module.exportPersonalRecipes();
        expect(exportData, isEmpty);
      });
    });

    group('Result Helpers', () {
      test('should create success result', () {
        final result = module.createSuccessResult('OK');
        expect(result.isSuccess, isTrue);
      });

      test('should create failure result', () {
        final result = module.createFailureResult('Error');
        expect(result.isSuccess, isFalse);
      });
    });
  });
}

class _MockOfflineQueue extends Mock implements OfflineService {}

class _MockFeatureFlagService extends Mock implements FeatureFlagService {}

class _MockRealtimeSyncService extends Mock implements RealtimeSyncService {}

class _MockTaggingService extends Mock implements TaggingService {}

class _MockIngredientIdResolver extends Mock implements IngredientIdResolver {}

class _RecordingAdapter extends MockRecipeServiceAdapter {
  final List<String> updatedIds = [];

  /// Set to make the next save lose its revision race.
  Recipe? conflictWith;

  @override
  Future<bool> updateRecipeOnRevision(Recipe recipe) async {
    updatedIds.add(recipe.id);
    final remote = conflictWith;
    if (remote != null) throw RecipeRevisionConflictException(remote);
    return true;
  }
}
