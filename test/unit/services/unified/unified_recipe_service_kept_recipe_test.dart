/// BUT-2660: a week or a cook event names the recipe the user was invited to.
/// When the invitation ends they keep a recipe of their own under a new id,
/// and [UnifiedRecipeService.libraryRecipeById] finds it by the old one.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/factories/recipe_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';

class _SharedRecipes extends Mock implements FirebaseSharedRecipeRepository {}

class _Analytics extends Mock implements AnalyticsService {}

void main() {
  late mocks.MockRecipeRepository repo;
  late _Analytics analytics;
  late UnifiedRecipeService service;
  late mocks.MockFirebaseAuthRepository auth;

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
    analyticsService: analytics,
    permissionService: TestServiceLocator.get<PermissionService>(),
    userService: TestServiceLocator.get<UserService>(),
    activityFeedService: mocks.FakeActivityFeedService(),
  );

  setUp(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();

    auth = mocks.MockFirebaseAuthRepository();
    final user = MockFactory.createMockUser(uid: 'test_user_123');
    auth.setAuthState(user: user as User?, userId: 'test_user_123');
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

    analytics = _Analytics();

    service = build();
  });

  tearDown(() async {
    try {
      service.dispose();
    } catch (_) {}
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  Recipe own(String id) =>
      RecipeFactory.build(id: id, createdBy: 'test_user_123');

  Recipe kept(String id, {DateTime? createdAt}) => Recipe.fromMap(id, {
    ...RecipeFactory.build(
      id: id,
      createdBy: 'test_user_123',
      createdAt: createdAt,
    ).toFirestore(),
    'invitedFromId': 'malins-recipe',
    'copiedFromUserId': 'malin',
  });

  test('the original\'s id finds the kept recipe, and only here', () {
    service.optimisticRestore(kept('kept'));

    expect(service.libraryRecipeById('malins-recipe')?.id, 'kept');
    expect(service.libraryRecipeById('kept')?.id, 'kept');
    expect(service.getRecipeById('malins-recipe'), isNull);
  });

  test('a recipe under the id itself goes first', () {
    service
      ..optimisticRestore(kept('kept'))
      ..optimisticRestore(own('malins-recipe'));

    expect(service.libraryRecipeById('malins-recipe')?.id, 'malins-recipe');
  });

  test('of two kept from the same recipe the newest is found', () {
    final older = kept('older', createdAt: DateTime(2026, 11));
    final newer = kept('newer', createdAt: DateTime(2026, 12));
    for (final order in [
      [older, newer],
      [newer, older],
    ]) {
      order.forEach(service.optimisticRestore);
      expect(service.libraryRecipeById('malins-recipe')?.id, 'newer');
      service
        ..optimisticRemove('older')
        ..optimisticRemove('newer');
    }
  });

  test('it follows a delete and its undo', () {
    final recipe = kept('kept');
    service.optimisticRestore(recipe);

    final index = service.optimisticRemoveWithIndex('kept');
    expect(service.libraryRecipeById('malins-recipe'), isNull);

    service.optimisticRestoreAt(recipe, index);
    final back = service.libraryRecipeById('malins-recipe');
    expect(back?.core.origin?.copiedFromUserId, 'malin');
  });

  test('without a kept recipe it answers as getRecipeById does', () {
    service.optimisticRestore(own('r1'));

    for (final id in ['r1', 'malins-recipe', '']) {
      expect(service.libraryRecipeById(id), same(service.getRecipeById(id)));
    }
  });

  test('nothing is found after a sign-out', () {
    service.optimisticRestore(kept('kept'));
    service.resetForLogout();

    expect(service.libraryRecipeById('malins-recipe'), isNull);
  });

  test('"Ta med nästa vecka" shows at once, and is as before when the write is '
      'refused (BUT-2541)', () async {
    final at = DateTime(2026, 12, 26);
    service.optimisticRestore(own('soup'));
    DateTime? shownDuring;
    when(() => repo.setNextWeekAt('soup', at)).thenAnswer((_) async {
      shownDuring = service.getRecipeById('soup')?.nextWeekAt;
    });
    expect(await service.setNextWeekAt('soup', at), isTrue);
    expect(shownDuring, at);
    expect(service.getRecipeById('soup')?.nextWeekAt, at);

    when(() => repo.setNextWeekAt('soup', null)).thenThrow(Exception('denied'));
    expect(await service.setNextWeekAt('soup', null), isFalse);
    expect(service.getRecipeById('soup')?.nextWeekAt, at);
    expect(await service.setNextWeekAt('not mine', at), isFalse);
  });
}
