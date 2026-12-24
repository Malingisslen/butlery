/// Which [RecipeUpdateOutcome] a personal recipe update reports: a caller
/// deletes an uploaded photo only on `refusedBeforeWrite`, so a refusal that
/// came after the cache write began must never be reported as one.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:butlery/core/exceptions/repository_exception.dart';
import 'package:butlery/core/rate_limiting/rate_limiter.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/ingredients/ingredient_id_resolver.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/unified/modules/personal_recipe_module.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';

import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../test_support/invited_recipes.dart';

class _MockOfflineQueue extends Mock implements OfflineService {}

class _MockResolver extends Mock implements IngredientIdResolver {}

class _WebAdapter extends MockRecipeServiceAdapter {
  Future<bool> Function(Recipe recipe) answer = (_) async => true;

  @override
  Future<bool> updateRecipeOnRevision(Recipe recipe) => answer(recipe);
}

void main() {
  late FakeJsonCacheHelper cache;
  late _WebAdapter web;
  late _MockOfflineQueue queue;
  late Recipe recipe;
  String? userId;
  String? lastError;
  var queueReady = false;
  IngredientIdResolver? resolver;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(SyncOperation.update);
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    RateLimiter().reset();
    cache = FakeJsonCacheHelper();
    web = _WebAdapter();
    queue = _MockOfflineQueue();
    when(() => queue.isQueueReady).thenAnswer((_) => queueReady);
    when(
      () => queue.queueRecipeWrite(
        any(),
        any(),
        operation: any(named: 'operation'),
        queueTagging: any(named: 'queueTagging'),
      ),
    ).thenAnswer((_) async => 'op');
    userId = 'user-1';
    lastError = null;
    queueReady = false;
    resolver = null;
    recipe = RecipeFactory.build(
      id: 'r1',
      title: 'Pannkakor',
      createdBy: 'user-1',
    );
  });

  tearDown(() async {
    RateLimiter().reset();
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  PersonalRecipeModule module() => PersonalRecipeModule(
    recipeRepository: MockRecipeRepository(),
    getCacheHelper: () => cache,
    getCurrentUserId: () => userId,
    getCurrentUserDisplayName: () => 'Test',
    setError: (e) => lastError = e,
    notifyListeners: () {},
    getServiceAdapter: () => web,
    getFeatureFlags: () => null,
    getRealtimeSync: () => null,
    getAuditRepository: () => null,
    getOfflineQueue: () => queue,
    ingredientIdResolver: resolver,
    onRevisionConflict: (_, _) async {},
  );

  Future<bool> cached() async => await cache.loadJson('r1') != null;

  Recipe shared(String ownerId) => Recipe.collaborative(
    title: 'Delad',
    description: '',
    ingredients: const ['a'],
    instructions: const ['b'],
    mealType: 'Middag',
    ownerId: ownerId,
    ownerDisplayName: 'Test',
    memberPermissions: const {},
  );

  Recipe dish() =>
      Recipe(core: recipe.core, type: recipe.type, rev: Recipe.menuDishRev);

  /// Marked the user's own, so only the invitation tells it from one.
  Recipe invited() => invitedRecipe('r1').copyWith(createdBy: 'user-1');

  group('saved', () {
    test('hands back what it wrote, never what it was given', () async {
      final given = recipe.copyWith(ingredients: ['2 dl vetemjöl']);
      Recipe? saved;

      await module().updatePersonalRecipeOutcome(
        given,
        onSaved: (r) => saved = r,
      );

      final written = await cache.loadJson('r1');
      expect(saved!.ingredients, ['2 dl vetemjöl']);
      expect(saved, isNot(same(given)));
      expect(
        saved!.core.tagResult?.toJson(),
        (written!['core'] as Map?)?['tagResult'] ?? written['tagResult'],
      );
    });

    test('hands back nothing when the save was refused', () async {
      Recipe? saved;

      final outcome = await module().updatePersonalRecipeOutcome(
        dish(),
        onSaved: (r) => saved = r,
      );

      expect(outcome, RecipeUpdateOutcome.refusedBeforeWrite);

      expect(saved, isNull);
    });

    test('the own shared recipe', () async {
      expect(
        await module().updatePersonalRecipeOutcome(shared('user-1')),
        RecipeUpdateOutcome.saved,
      );
    });

    test('a queued update', () async {
      queueReady = true;

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.saved,
      );
    });

    test('a web update the server accepted', () async {
      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.saved,
      );
    });

    test('a web update that lost a revision race', () async {
      web.answer = (_) => Future<bool>.error(
        RecipeRevisionConflictException(recipe.copyWith(title: 'X')),
      );

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.saved,
      );
    });
  });

  group('refusedBeforeWrite', () {
    test('when nobody is signed in', () async {
      userId = null;

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.refusedBeforeWrite,
      );
      expect(await cached(), isFalse);
    });

    test('for someone else\'s shared recipe', () async {
      expect(
        await module().updatePersonalRecipeOutcome(shared('user-2')),
        RecipeUpdateOutcome.refusedBeforeWrite,
      );
      expect(lastError, isNotNull);
    });

    test('for a menu dish of the own recipe', () async {
      expect(
        await module().updatePersonalRecipeOutcome(dish()),
        RecipeUpdateOutcome.refusedBeforeWrite,
      );
      expect(await cached(), isFalse);
    });

    test('for a recipe the user is only invited to', () async {
      expect(
        await module().updatePersonalRecipeOutcome(invited()),
        RecipeUpdateOutcome.refusedBeforeWrite,
      );
      expect(await cached(), isFalse);
    });

    test('when the rate limit refuses', () async {
      final limiter = RateLimiter();
      while (limiter.checkLimit(RateLimitOperation.updateRecipe).allowed) {}

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.refusedBeforeWrite,
      );
      expect(await cached(), isFalse);
    });

    test('when linking ingredient ids throws', () async {
      final failing = _MockResolver();
      when(() => failing.resolve(any())).thenThrow(StateError('registry'));
      resolver = failing;
      recipe.core.structuredIngredients = const [
        RecipeIngredient(amount: 1, name: 'mjölk', raw: '1 mjölk'),
      ];

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.refusedBeforeWrite,
      );
      expect(await cached(), isFalse);
    });
  });

  group('mayHaveWritten', () {
    test('when the queue throws after the cache was written', () async {
      queueReady = true;
      when(
        () => queue.queueRecipeWrite(
          any(),
          any(),
          operation: any(named: 'operation'),
          queueTagging: any(named: 'queueTagging'),
        ),
      ).thenThrow(StateError('disk full'));

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.mayHaveWritten,
      );
      expect(await cached(), isTrue);
    });

    test('when a rate-limit refusal comes from inside the write', () async {
      queueReady = true;
      when(
        () => queue.queueRecipeWrite(
          any(),
          any(),
          operation: any(named: 'operation'),
          queueTagging: any(named: 'queueTagging'),
        ),
      ).thenThrow(
        RateLimitException(
          message: 'queue',
          operation: RateLimitOperation.updateRecipe,
        ),
      );

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.mayHaveWritten,
      );
    });

    test('when the web sync answers false', () async {
      web.answer = (_) async => false;

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.mayHaveWritten,
      );
    });

    test('when the web sync throws', () async {
      web.answer = (_) => Future<bool>.error(StateError('offline'));

      expect(
        await module().updatePersonalRecipeOutcome(recipe),
        RecipeUpdateOutcome.mayHaveWritten,
      );
    });

    test('when the web sync times out, though the write was not '
        'cancelled', () {
      fakeAsync((async) {
        final never = Completer<bool>();
        web.answer = (_) => never.future;
        RecipeUpdateOutcome? outcome;

        module().updatePersonalRecipeOutcome(recipe).then((o) => outcome = o);
        async.elapse(const Duration(seconds: 29));
        expect(outcome, isNull);
        async.elapse(const Duration(seconds: 2));

        expect(outcome, RecipeUpdateOutcome.mayHaveWritten);
      });
    });
  });

  test('a raw save of a menu dish throws and caches nothing', () async {
    await expectLater(module().saveRecipeRaw(dish()), throwsStateError);
    expect(await cached(), isFalse);
  });

  test('a raw save of an invited recipe throws and caches nothing', () async {
    await expectLater(module().saveRecipeRaw(invited()), throwsStateError);
    expect(await cached(), isFalse);
  });

  test('the bool API is true only for saved', () async {
    expect(await module().updatePersonalRecipe(recipe), isTrue);

    web.answer = (_) async => false;
    expect(await module().updatePersonalRecipe(recipe), isFalse);

    userId = null;
    expect(await module().updatePersonalRecipe(recipe), isFalse);
  });
}
