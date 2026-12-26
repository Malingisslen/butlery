/// BUT-2660 on the real recipe service: whose recipe an id answers with, when
/// the invited ones are watched, and that deleting one is refused.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/cache/cache_dao_interface.dart';
import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/models/recipe/sent_recipe_invitations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/tagging/recipe_personal_tag.dart';
import 'package:butlery/models/tagging/tri_state.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/core/storage/drift/tables/sync_queue.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/invited_recipes.dart';

class _SharedRecipes extends Mock implements FirebaseSharedRecipeRepository {}

class _Analytics extends Mock implements AnalyticsService {}

class _Offline extends Mock implements OfflineService {}

class _Database extends Mock implements AppDatabase {}

class _Cache extends Mock implements CacheDao {}

const _me = 'test_user_123';

void main() {
  late mocks.MockRecipeRepository repo;
  late mocks.MockFirebaseAuthRepository auth;
  late FakeInvitedRecipes copies;
  late _Offline offline;
  late UnifiedRecipeService service;
  late bool on;

  UnifiedRecipeService build() => UnifiedRecipeService(
    authRepository: auth,
    recipeRepository: repo,
    trashRepository: mocks.FakeTrashRepository(),
    firestoreRepository: mocks.FakeFirestoreRepository(),
    sharedRecipeRepository: _SharedRecipes(),
    findFriendGroup: (_) => null,
    shareRecipe:
        ({
          required recipeId,
          required friendIds,
          required groupIds,
        }) async => true,
    ratingsRepository: mocks.MockRatingsRepository(),
    analyticsService: _Analytics(),
    permissionService: TestServiceLocator.get<PermissionService>(),
    userService: TestServiceLocator.get<UserService>(),
    activityFeedService: mocks.FakeActivityFeedService(),
    getOfflineService: () => offline,
    getInvitedRecipes: () => copies,
    invitationsGate: invitationsGate(() => on),
  );

  setUpAll(() {
    registerFallbackValue(RecipeFactory.build());
    registerFallbackValue(SyncOperation.update);
  });

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();

    auth = mocks.MockFirebaseAuthRepository();
    final user = MockFactory.createMockUser(uid: _me);
    auth.setAuthState(user: user as User?, userId: _me);
    when(auth.authStateChanges).thenAnswer((_) => Stream.value(user as User?));

    repo = mocks.MockRecipeRepository();
    when(
      () => repo.subscribeToUserRecipes(
        any(),
        any(),
        onError: any(named: 'onError'),
      ),
    ).thenAnswer((_) => const Stream<void>.empty().listen((_) {}));
    TestServiceLocator.registerMock<RecipeRepository>(repo);
    TestServiceLocator.registerMock<AuthRepository>(auth);
    app_provider.ServiceLocator.reset();
    app_provider.ServiceLocator.initialize(mocks.MockDIContainer());

    final database = _Database();
    when(() => database.cacheDao).thenReturn(_Cache());
    offline = _Offline();
    when(() => offline.database).thenReturn(database);
    when(() => offline.isQueueReady).thenReturn(true);
    when(() => offline.recipesSent).thenAnswer((_) => const Stream.empty());
    when(() => offline.recipesDropped).thenAnswer((_) => const Stream.empty());

    copies = FakeInvitedRecipes();
    on = true;
    service = build();
  });

  tearDown(() async {
    try {
      service.dispose();
    } catch (_) {}
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  Recipe own(String id) => RecipeFactory.build(id: id, createdBy: _me);

  Recipe kept(String id, {required String from}) => Recipe.fromMap(id, {
    ...own(id).toFirestore(),
    'invitedFromId': from,
    'copiedFromUserId': 'anna',
  });

  Recipe invited(String id) =>
      invitedRecipe(id, allergens: const {'gluten': TriState.free});

  group('with the gate off', () {
    setUp(() => on = false);

    test('a start and a refresh listen to nothing, and the library is the '
        'user\'s own recipes', () async {
      await service.initialize();
      await service.refresh();
      service.optimisticRestore(own('a'));

      expect(copies.asked, 0);
      expect(service.libraryRecipes, service.recipes);
      expect(service.libraryRecipes, isNotEmpty);
      expect(
        service.libraryRecipeById('a'),
        same(service.getRecipeById('a')),
      );
    });
  });

  test('the recipes kept tagged are the user\'s own, shared or not', () async {
    await service.initialize();
    Recipe shared(String id, {required String owner}) => Recipe.fromMap(id, {
      ...Recipe.collaborative(
        title: id,
        description: '',
        ingredients: const ['a'],
        instructions: const ['b'],
        mealType: 'Middag',
        ownerId: owner,
        ownerDisplayName: owner,
        memberPermissions: const {},
      ).toFirestore(),
    });
    service
      ..optimisticRestore(own('personal'))
      ..optimisticRestore(shared('mine shared', owner: _me))
      ..optimisticRestore(shared('theirs', owner: 'anna'))
      ..optimisticRestore(
        Recipe(
          core: own('dish').core,
          type: RecipeType.personal,
          rev: Recipe.menuDishRev,
        ),
      );

    expect(service.recipes, hasLength(4));
    expect(
      service.ownRecipes.map((r) => r.id),
      unorderedEquals(['personal', 'mine shared']),
    );
  });

  group('a recipe that is on its way', () {
    test('is null at once while the gate is off', () async {
      on = false;
      expect(await service.awaitInvitedRecipe('r1'), isNull);
    });

    test('is answered when the copy arrives, as after a yes', () async {
      await service.initialize();
      copies.deliver(const []);
      final waiting = service.awaitInvitedRecipe('r1');

      copies.deliver([invited('r1')]);

      expect((await waiting)?.invitation?.ownerId, 'anna');
    });

    test(
      'a tapped notice gets the first snapshot and then stops waiting',
      () async {
        await service.initialize();
        final waiting = service.awaitInvitedRecipe('r1', firstReadOnly: true);
        copies.deliver([invited('r1')]);
        expect((await waiting)?.id, 'r1');

        expect(
          await service.awaitInvitedRecipe('other', firstReadOnly: true),
          isNull,
        );
      },
    );

    test('leaving names the owner and the recipe to the server', () async {
      await service.initialize();
      copies.deliver([invited('r1')]);

      expect(
        await service.leaveInvitedRecipe(service.libraryRecipeById('r1')!),
        isTrue,
      );
      expect(copies.writes, ['leave anna_r1']);
    });
  });

  group('with the gate on', () {
    test('the start watches the copies, and a refresh does not add a '
        'listener', () async {
      await service.initialize();
      expect(copies.listening, 1);

      await service.refresh();
      expect(copies.listening, 1);
      expect(copies.asked, 1);
    });

    test('an invited recipe is in the library only, and the screens are '
        'told', () async {
      await service.initialize();
      service.optimisticRestore(own('a'));
      var told = 0;
      final sub = service.stateStream.listen((_) => told++);
      addTearDown(sub.cancel);

      copies.deliver([invited('r1')]);
      await pumpEventQueue();

      expect(told, greaterThan(0));
      expect(service.libraryRecipes.map((r) => r.id), ['a', 'r1']);
      expect(service.recipes.map((r) => r.id), ['a']);
      expect(service.personalRecipes.map((r) => r.id), ['a']);
      expect(service.getRecipeById('r1'), isNull);
    });

    test('an id answers with the own recipe, then the invited, then the '
        'kept', () async {
      await service.initialize();
      service.optimisticRestore(kept('kept', from: 'r1'));
      expect(service.libraryRecipeById('r1')?.id, 'kept');

      copies.deliver([invited('r1')]);
      expect(service.libraryRecipeById('r1')?.invitation?.ownerId, 'anna');

      service.optimisticRestore(own('r1'));
      expect(service.libraryRecipeById('r1')?.createdBy, _me);

      service.optimisticRemove('r1');
      copies.deliver(const []);
      expect(service.libraryRecipeById('r1')?.id, 'kept');
    });

    test('who has got a recipe is told for the user\'s own only, and is let '
        'go of at sign-out', () async {
      await service.initialize();
      service.optimisticRestore(own('a'));
      copies.deliver([invited('r1')]);
      expect((await service.watchSentInvitations('r1').first).isEmpty, isTrue);
      expect(copies.askedSent, 0);

      final seen = <SentRecipeInvitations>[];
      final sub = service.watchSentInvitations('a').listen(seen.add);
      addTearDown(sub.cancel);
      copies.deliverSent({
        'a': const SentRecipeInvitations(
          accepted: [AcceptedRecipeInvitee(userId: 'cia')],
        ),
      });
      await pumpEventQueue();
      expect(seen.single.accepted.single.userId, 'cia');

      service.resetForLogout();
      expect(copies.listeningSent, 0);
    });

    test('deleting one is refused before anything is asked of the '
        'server', () async {
      await service.initialize();
      copies.deliver([invited('r1')]);

      expect(await service.deleteRecipe('r1'), isFalse);
      expect(service.error, isNotNull);
      expect(service.libraryRecipeById('r1'), isNotNull);
      verifyNever(() => offline.queueRecipeDelete(any(), any()));
      verifyNever(() => repo.delete(any()));
    });

    group('what the user keeps for themselves goes to their copy', () {
      Recipe tagged(Recipe recipe) => recipe.copyWith(
        personalTagIds: ['t1'],
        personalTags: [RecipePersonalTag.manual(tagId: 't1', name: 'Fest')],
      );

      void nothingOfTheirOwnWritten() {
        verifyNever(() => repo.update(any()));
        verifyNever(() => repo.create(any()));
        verifyNever(
          () => offline.queueRecipeWrite(
            any(),
            any(),
            operation: any(named: 'operation'),
            queueTagging: any(named: 'queueTagging'),
          ),
        );
      }

      setUp(() async {
        await service.initialize();
        copies.deliver([invited('r1')]);
      });

      test('the heart and the tags', () async {
        expect(await service.toggleFavorite('r1', true), isTrue);
        expect(await service.savePersonalTags(tagged(invited('r1'))), isTrue);
        expect(copies.writes, [
          'anna_r1 favourite true',
          'anna_r1 tags [Fest]',
        ]);
        nothingOfTheirOwnWritten();
      });

      test('a refused write is said to have failed', () async {
        copies.refusal = StateError('gone');
        expect(await service.toggleFavorite('r1', true), isFalse);
        expect(await service.savePersonalTags(tagged(invited('r1'))), isFalse);
        nothingOfTheirOwnWritten();
      });

      test('a save under its id is refused, also when the caller lost the '
          'invitation', () async {
        final rebuilt = Recipe(
          core: invited('r1').core.copyWith(createdBy: _me),
          type: RecipeType.personal,
        );
        for (final recipe in [invited('r1'), rebuilt]) {
          expect(await service.updateRecipe(recipe), isFalse);
          expect(service.error, isNotNull);
        }
        expect(service.getRecipeById('r1'), isNull);
        expect(copies.writes, isEmpty);
        nothingOfTheirOwnWritten();
      });

      test('a retag save under its id is refused when the caller lost the '
          'invitation', () async {
        // The write would go through, so only the refusal can stop it.
        when(
          () => offline.queueRecipeWrite(
            any(),
            any(),
            operation: any(named: 'operation'),
            queueTagging: any(named: 'queueTagging'),
          ),
        ).thenAnswer((_) async => 'op');
        final rebuilt = Recipe(
          core: invited('r1').core.copyWith(createdBy: _me),
          type: RecipeType.personal,
        );
        expect(rebuilt.isReadOnlyCopy, isFalse);

        await expectLater(service.saveRetagged(rebuilt), throwsStateError);

        nothingOfTheirOwnWritten();
      });
    });

    test('a sign-out stops listening and forgets them', () async {
      await service.initialize();
      copies.deliver([invited('r1')]);
      service.resetForLogout();

      expect(copies.listening, 0);
      expect(service.libraryRecipeById('r1'), isNull);
      expect(service.libraryRecipes, isEmpty);
    });
  });
}
