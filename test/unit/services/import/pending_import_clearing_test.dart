import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/services/account/account_deletion_service.dart';
import 'package:butlery/services/auth/local_user_data_registry.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/import/pending_import_store.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/factories/mock_factory.dart';
import '../../../test_support/base_unit_test.dart';

class _MockAuthService extends Mock implements AuthService {}

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

class _Deleted extends Fake
    implements HttpsCallableResult<Map<dynamic, dynamic>> {
  @override
  Map<dynamic, dynamic> get data => {'success': true};
}

void main() {
  const aliceKey = '${PendingImportStore.keyPrefix}alice';
  const bobKey = '${PendingImportStore.keyPrefix}bob';

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    registerFallbackValue(HttpsCallableOptions());
  });
  tearDownAll(TestServiceLocator.reset);

  setUp(
    () => SharedPreferences.setMockInitialValues({
      aliceKey: '{"url":"https://a.se/1","restarts":0}',
      bobKey: '{"url":"https://b.se/2","restarts":0}',
    }),
  );

  Future<Set<String>> kept() async => (await SharedPreferences.getInstance())
      .getKeys()
      .where((k) => k.startsWith(PendingImportStore.keyPrefix))
      .toSet();

  group('sign-out', () {
    test('one the user made clears the import of every account', () async {
      await LocalUserDataRegistry.clearDrafts(
        userId: 'alice',
        reason: DeviceCleanupReason.explicitSignOut,
      );
      expect(await kept(), isEmpty);
    });

    test('an automatic one keeps it for its owner', () async {
      await LocalUserDataRegistry.clearDrafts(
        userId: 'alice',
        reason: DeviceCleanupReason.automaticSignOut,
      );
      expect(await kept(), contains(aliceKey));
    });
  });

  group('account deletion', () {
    late _MockAuthService auth;
    late _MockCallable callable;
    late AccountDeletionService service;

    setUp(() {
      auth = _MockAuthService();
      callable = _MockCallable();
      final functions = _MockFunctions();
      when(
        () => functions.httpsCallable(any(), options: any(named: 'options')),
      ).thenReturn(callable);
      when(() => auth.currentUserId).thenReturn('alice');
      service = AccountDeletionService(
        authService: auth,
        functions: functions,
        offlineService: () => null,
        resetNotificationsForLogout: () async {},
      );
    });

    test('clears it even when the sign-out fails', () async {
      when(
        () => callable.call<Map<dynamic, dynamic>>(any()),
      ).thenAnswer((_) async => _Deleted());
      when(() => auth.signOut()).thenThrow(StateError('boom'));

      await service.deleteUserAccount(reason: 'user_request');

      verify(() => auth.signOut()).called(1);
      expect(await kept(), isEmpty);
    });

    test('keeps it when the server never deleted the account', () async {
      when(
        () => callable.call<Map<dynamic, dynamic>>(any()),
      ).thenThrow(StateError('offline'));

      await service.deleteUserAccount(reason: 'user_request');

      verify(() => callable.call<Map<dynamic, dynamic>>(any())).called(1);
      expect(await kept(), {aliceKey, bobKey});
    });
  });

  group('AuthService.deleteAccount', () {
    late _MockAuthRepository repository;
    late AuthService auth;

    setUp(() async {
      repository = _MockAuthRepository();
      final user = MockFactory.createMockUser(uid: 'alice');
      when(() => repository.currentUser).thenReturn(user);
      when(
        () => repository.authStateChanges(),
      ).thenAnswer((_) => Stream.value(user));
      auth = AuthService(
        authRepository: repository,
        analyticsService: MockFactory.createAnalyticsService(),
      );
      addTearDown(auth.dispose);
      await pumpEventQueue();
    });

    test('clears it with the account', () async {
      when(() => repository.deleteCurrentUser()).thenAnswer((_) async {});

      expect(await auth.deleteAccount(), isTrue);
      expect(await kept(), isEmpty);
    });

    test('keeps it when the deletion is refused', () async {
      when(
        () => repository.deleteCurrentUser(),
      ).thenAnswer((_) async => throw StateError('boom'));

      expect(await auth.deleteAccount(), isFalse);
      verify(() => repository.deleteCurrentUser()).called(1);
      expect(await kept(), {aliceKey, bobKey});
    });
  });
}
