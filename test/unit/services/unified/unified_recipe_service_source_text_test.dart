/// Källtext: [UnifiedRecipeService] hands the stored page text through to
/// the repository both ways, and logs `recipe_original_text_read` only when
/// a text came back, without letting the measurement fail the read. A delete
/// first takes the text off the device's queued copy of the recipe.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/providers/application_provider.dart'
    as app_provider;
import 'package:butlery/repositories/firebase/firebase_shared_recipe_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/recipe_repository.dart';
import 'package:butlery/services/analytics_service.dart';
import 'package:butlery/services/offline/offline_user_storage.dart';
import 'package:butlery/services/offline_service.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/unified/unified_recipe_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../infrastructure/mocks/production_mocks.dart' as mocks;
import '../../../test_support/base_unit_test.dart';

class _SharedRecipes extends Mock implements FirebaseSharedRecipeRepository {}

class _Analytics extends Mock implements AnalyticsService {}

class _Offline extends Mock implements OfflineService {}

class _Storage extends Mock implements OfflineUserStorage {}

void main() {
  late mocks.MockRecipeRepository repo;
  late _Analytics analytics;
  late UnifiedRecipeService service;
  late mocks.MockFirebaseAuthRepository auth;

  UnifiedRecipeService build({OfflineService? offline}) => UnifiedRecipeService(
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
    getOfflineService: offline == null ? null : () => offline,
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
    when(analytics.logRecipeOriginalTextRead).thenAnswer((_) async {});

    service = build();
  });

  tearDown(() async {
    try {
      service.dispose();
    } catch (_) {}
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  group('readSourceText', () {
    test('gives the repository\'s text and logs the read once', () async {
      when(() => repo.readSourceText('r1')).thenAnswer((_) async => 'Sidan');

      expect(await service.readSourceText('r1'), 'Sidan');
      await pumpEventQueue();

      verify(() => repo.readSourceText('r1')).called(1);
      verify(analytics.logRecipeOriginalTextRead).called(1);
    });

    test('logs nothing when there is no text', () async {
      when(() => repo.readSourceText('r1')).thenAnswer((_) async => null);
      expect(await service.readSourceText('r1'), isNull);

      when(() => repo.readSourceText('r2')).thenAnswer((_) async => '');
      expect(await service.readSourceText('r2'), '');
      await pumpEventQueue();

      verifyNever(analytics.logRecipeOriginalTextRead);
    });

    test('a failing log does not fail the read', () async {
      when(() => repo.readSourceText('r1')).thenAnswer((_) async => 'Sidan');
      when(
        analytics.logRecipeOriginalTextRead,
      ).thenAnswer((_) async => throw StateError('analytics down'));

      expect(await service.readSourceText('r1'), 'Sidan');
      await pumpEventQueue();
      verify(analytics.logRecipeOriginalTextRead).called(1);
    });

    test(
      'a log that throws before its future does not fail the read',
      () async {
        when(() => repo.readSourceText('r1')).thenAnswer((_) async => 'Sidan');
        when(
          analytics.logRecipeOriginalTextRead,
        ).thenThrow(StateError('not initialised'));

        expect(await service.readSourceText('r1'), 'Sidan');
      },
    );
  });

  group('deleteSourceText', () {
    test('hands the delete and its outcome through', () async {
      when(() => repo.deleteSourceText('r1')).thenAnswer((_) async => true);
      when(() => repo.deleteSourceText('r2')).thenAnswer((_) async => false);

      expect(await service.deleteSourceText('r1'), isTrue);
      expect(await service.deleteSourceText('r2'), isFalse);
      verify(() => repo.deleteSourceText('r1')).called(1);
      verify(() => repo.deleteSourceText('r2')).called(1);
    });

    group('with the device queue', () {
      late _Offline offline;
      late _Storage storage;

      setUp(() {
        storage = _Storage();
        when(
          () => storage.clearQueuedSourceText(any(), any()),
        ).thenAnswer((_) async {});
        offline = _Offline();
        when(() => offline.isInitialized).thenReturn(true);
        when(() => offline.userStorage).thenReturn(storage);
        service.dispose();
        service = build(offline: offline);
      });

      test('takes the text off the queued copy before the delete, '
          'also when the delete fails', () async {
        when(() => repo.deleteSourceText('r1')).thenAnswer((_) async => false);

        expect(await service.deleteSourceText('r1'), isFalse);

        verifyInOrder([
          () => storage.clearQueuedSourceText('r1', 'test_user_123'),
          () => repo.deleteSourceText('r1'),
        ]);
      });

      test('a failing clear leaves the delete and its outcome', () async {
        when(
          () => storage.clearQueuedSourceText(any(), any()),
        ).thenAnswer((_) async => throw StateError('disk'));
        when(() => repo.deleteSourceText('r1')).thenAnswer((_) async => true);

        expect(await service.deleteSourceText('r1'), isTrue);
        verify(() => repo.deleteSourceText('r1')).called(1);
      });

      test(
        'a queue whose sync manager is not ready still loses the text',
        () async {
          when(() => offline.isQueueReady).thenReturn(false);
          when(() => repo.deleteSourceText('r1')).thenAnswer((_) async => true);

          expect(await service.deleteSourceText('r1'), isTrue);
          verify(
            () => storage.clearQueuedSourceText('r1', 'test_user_123'),
          ).called(1);
        },
      );

      test('a device database that is not open is not touched', () async {
        when(() => offline.isInitialized).thenReturn(false);
        when(() => repo.deleteSourceText('r1')).thenAnswer((_) async => true);

        expect(await service.deleteSourceText('r1'), isTrue);
        verifyNever(() => storage.clearQueuedSourceText(any(), any()));
      });
    });
  });
}
