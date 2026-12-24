import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/services/unified/helpers/recipe_utility_operations.dart';
import 'package:butlery/services/unified/modules/recipe_cache_module.dart';
import 'package:butlery/services/unified/modules/service_adapters/recipe_service_adapter.dart';
import 'package:butlery/services/unified/types/recipe_types.dart';

import '../../../../infrastructure/factories/recipe_factory.dart';
import '../../../../test_support/base_unit_test.dart';
import '../../../../test_support/invited_recipes.dart';

class _MockCacheModule extends Mock implements RecipeCacheModule {}

class _MockAuthRepository extends Mock implements FirebaseAuthRepository {}

class _MockAdapter extends Mock implements RecipeServiceAdapter {}

void main() {
  late _MockCacheModule cache;
  late _MockAuthRepository auth;
  late List<Recipe> recipes;
  late List<bool> loading;
  late List<String> errors;
  late RecipeUtilityOperations ops;

  setUp(() async {
    await BaseUnitTest.setupUnit();
    cache = _MockCacheModule();
    auth = _MockAuthRepository();
    recipes = [
      RecipeFactory.build(id: 'old-1'),
      RecipeFactory.build(id: 'old-2'),
    ];
    loading = [];
    errors = [];
    when(() => auth.currentUser).thenReturn(null);
    when(() => cache.stopFirebaseSync()).thenAnswer((_) async {});
    ops = RecipeUtilityOperations(
      cacheModule: cache,
      authRepository: auth,
      recipes: recipes,
      getServiceAdapter: () => _MockAdapter(),
      getRecipeById: (id) => null,
      setError: errors.add,
      setLoading: loading.add,
      notifyListeners: () {},
      hasUnsentWrite: (_) async => false,
    );
  });

  List<String> ids() => recipes.map((r) => r.id).toList();

  group('refresh', () {
    test('keeps the list on screen until the load has finished', () async {
      final gate = Completer<List<Recipe>>();
      when(() => cache.initializeCache()).thenAnswer((_) => gate.future);

      final pending = ops.refresh();
      await Future<void>.delayed(Duration.zero);

      expect(ids(), ['old-1', 'old-2']);

      gate.complete([RecipeFactory.build(id: 'new-1')]);
      await pending;
    });

    test('replaces the list with the loaded recipes', () async {
      when(() => cache.initializeCache()).thenAnswer(
        (_) async => [
          RecipeFactory.build(id: 'new-1'),
          RecipeFactory.build(id: 'new-2'),
          RecipeFactory.build(id: 'new-3'),
        ],
      );

      await ops.refresh();

      expect(ids(), ['new-1', 'new-2', 'new-3']);
      expect(errors, isEmpty);
      expect(loading, [true, false]);
    });

    test('a throwing load reports the error and ends loading', () async {
      when(() => cache.initializeCache()).thenThrow(StateError('boom'));

      await ops.refresh();

      expect(errors, [AppLocale.current.errorCouldNotUpdateRecipes]);
      expect(loading, [true, false]);
      expect(ids(), ['old-1', 'old-2']);
    });
  });

  // BUT-2607: the recipe changes in place, so the list and the device copy
  // must show what the server wrote.
  group('sharing in place', () {
    late _MockAdapter adapter;
    late bool unsent;
    const social = RecipeSocialData(ownerId: 'u1');

    Recipe as(RecipeType type, {String title = 'Gryta'}) => Recipe(
      core: RecipeFactory.build(id: 'r1', title: title).core,
      type: type,
      socialData: type == RecipeType.collaborative ? social : null,
    );

    RecipeUtilityOperations withStored(Recipe stored) {
      recipes
        ..clear()
        ..add(stored);
      return RecipeUtilityOperations(
        cacheModule: cache,
        authRepository: auth,
        recipes: recipes,
        getServiceAdapter: () => adapter,
        getRecipeById: (id) => stored,
        setError: errors.add,
        setLoading: loading.add,
        notifyListeners: () {},
        hasUnsentWrite: (_) async => unsent,
      );
    }

    setUp(() {
      adapter = _MockAdapter();
      unsent = false;
      registerFallbackValue(as(RecipeType.personal));
      when(() => cache.saveRecipeToCache(any())).thenAnswer((_) async {});
    });

    test('startSharing shows and caches the recipe the server wrote', () async {
      final written = as(RecipeType.collaborative, title: 'Från servern');
      when(
        () => adapter.startSharing('r1', social),
      ).thenAnswer((_) async => written);

      expect(
        await withStored(as(RecipeType.personal)).startSharing('r1', social),
        isTrue,
      );
      expect(recipes.single, same(written));
      verify(() => cache.saveRecipeToCache(written)).called(1);
    });

    test('a recipe the user is only invited to is not saved', () async {
      expect(
        await withStored(
          as(RecipeType.personal),
        ).saveRecipeForSocialModule(invitedRecipe('r1')),
        isFalse,
      );
      verifyNoMoreInteractions(adapter);
    });

    test('startSharing refuses a recipe with an unsent edit', () async {
      unsent = true;
      expect(
        await withStored(as(RecipeType.personal)).startSharing('r1', social),
        isFalse,
      );
      verifyNever(() => adapter.startSharing('r1', social));
      expect(recipes.single.isPersonal, isTrue);
    });

    test('a failed startSharing leaves the recipe as it was', () async {
      when(
        () => adapter.startSharing('r1', social),
      ).thenAnswer((_) async => null);
      expect(
        await withStored(as(RecipeType.personal)).startSharing('r1', social),
        isFalse,
      );
      expect(recipes.single.isPersonal, isTrue);
    });

    test('a shared recipe saved as personal goes through stopSharing, not a '
        'plain update', () async {
      final written = as(RecipeType.personal, title: 'Från servern');
      when(() => adapter.stopSharing('r1')).thenAnswer((_) async => written);

      expect(
        await withStored(
          as(RecipeType.collaborative),
        ).saveRecipeForSocialModule(as(RecipeType.personal)),
        isTrue,
      );
      expect(recipes.single, same(written));
      verify(() => adapter.stopSharing('r1')).called(1);
      verifyNoMoreInteractions(adapter);
    });

    test('a new member list is sent as a change, and the list takes the '
        'server\'s members but keeps its own content', () async {
      const to = RecipeSocialData(ownerId: 'u1', categoryIds: ['g1']);
      const onServer = RecipeSocialData(ownerId: 'u1', categoryIds: ['g2']);
      when(
        () => adapter.changeMembers('r1', from: social, to: to),
      ).thenAnswer(
        (_) async => Recipe(
          core: as(RecipeType.collaborative, title: 'Från servern').core,
          type: RecipeType.collaborative,
          socialData: onServer,
          rev: 9,
        ),
      );
      final mine = as(RecipeType.collaborative, title: 'Osänd ändring');

      expect(
        await withStored(mine).saveRecipeForSocialModule(
          Recipe(core: mine.core, type: mine.type, socialData: to),
        ),
        isTrue,
      );
      expect(recipes.single.title, 'Osänd ändring');
      expect(recipes.single.socialData, same(onServer));
      expect(recipes.single.rev, mine.rev);
      verify(() => cache.saveRecipeToCache(recipes.single)).called(1);
    });

    test('a new member list leaves a device copy with an unsent edit '
        'alone', () async {
      unsent = true;
      final mine = as(RecipeType.collaborative);
      when(
        () => adapter.changeMembers('r1', from: social, to: social),
      ).thenAnswer((_) async => mine);

      expect(await withStored(mine).saveRecipeForSocialModule(mine), isTrue);
      verifyNever(() => cache.saveRecipeToCache(any()));
    });

    test('sharing for the first time says so, and a refusal leaves the '
        'recipe as it was', () async {
      when(
        () => adapter.changeMembers('r1', from: null, to: social),
      ).thenAnswer((_) async => null);

      expect(
        await withStored(
          as(RecipeType.personal),
        ).saveRecipeForSocialModule(as(RecipeType.collaborative)),
        isFalse,
      );
      expect(recipes.single.isPersonal, isTrue);
      verify(
        () => adapter.changeMembers('r1', from: null, to: social),
      ).called(1);
    });

    test('an edit still unsent after the change keeps the device copy, while '
        'the list shows the server\'s', () async {
      final written = as(RecipeType.personal, title: 'Från servern');
      when(() => adapter.stopSharing('r1')).thenAnswer((_) async => written);
      unsent = true;

      expect(
        await withStored(
          as(RecipeType.collaborative),
        ).saveRecipeForSocialModule(as(RecipeType.personal)),
        isTrue,
      );
      expect(recipes.single, same(written));
      verifyNever(() => cache.saveRecipeToCache(any()));
    });

    test('a failing device copy does not turn a done change into a failed '
        'one', () async {
      final written = as(RecipeType.collaborative);
      when(
        () => adapter.startSharing('r1', social),
      ).thenAnswer((_) async => written);
      when(
        () => cache.saveRecipeToCache(any()),
      ).thenAnswer((_) async => throw StateError('disk'));

      expect(
        await withStored(as(RecipeType.personal)).startSharing('r1', social),
        isTrue,
      );
      expect(recipes.single, same(written));
    });
  });

  group('updateRecipeContentOutcome', () {
    RecipeUtilityOperations withRecipe(Recipe? recipe) =>
        RecipeUtilityOperations(
          cacheModule: cache,
          authRepository: auth,
          recipes: recipes,
          getServiceAdapter: () => _MockAdapter(),
          getRecipeById: (id) => id == recipe?.id ? recipe : null,
          setError: errors.add,
          setLoading: loading.add,
          notifyListeners: () {},
          hasUnsentWrite: (_) async => false,
        );

    test('a recipe that is not found is refused before any write', () async {
      final sent = <Recipe>[];

      final outcome = await withRecipe(null).updateRecipeContentOutcome(
        recipeId: 'missing',
        currentUserId: 'u1',
        currentUserDisplayName: 'U',
        updateRecipe: (r) async {
          sent.add(r);
          return RecipeUpdateOutcome.saved;
        },
        imageUrls: const ['https://x/y.jpg'],
      );

      expect(outcome, RecipeUpdateOutcome.refusedBeforeWrite);
      expect(sent, isEmpty);
      expect(errors, [AppLocale.current.errorRecipeNotFound]);
    });

    for (final given in RecipeUpdateOutcome.values) {
      test('passes the update\'s $given through with the new fields', () async {
        final stored = RecipeFactory.build(id: 'r1', title: 'Gammal');
        final sent = <Recipe>[];

        final outcome = await withRecipe(stored).updateRecipeContentOutcome(
          recipeId: 'r1',
          currentUserId: 'u1',
          currentUserDisplayName: 'U',
          updateRecipe: (r) async {
            sent.add(r);
            return given;
          },
          imageUrls: const ['https://x/new.jpg'],
        );

        expect(outcome, given);
        expect(sent.single.imageUrls, ['https://x/new.jpg']);
      });
    }
  });
}
