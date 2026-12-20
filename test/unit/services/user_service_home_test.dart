/// BUT-2561 del 5c: `UserService.setHomeHousehold`. A switch the server
/// accepted updates the profile and notifies, which drops the household
/// scopes through the same sync the app registers; a refused or failed one
/// leaves the profile and says why. The first profile load with a home drops
/// the scopes too.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/home_household_scope_sync.dart';
import 'package:butlery/repositories/household_week_scope.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';

const _me = 'uid-anna';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockUserRepository extends Mock implements UserRepository {}

class _MockFirestoreRepository extends Mock implements FirestoreRepository {}

class _MockPermissionService extends Mock implements PermissionService {}

UserProfile _profile({String? home}) => UserProfile(
  uid: _me,
  displayName: 'Anna',
  email: 'anna@example.com',
  joinedAt: DateTime(2026),
  lastActiveAt: DateTime(2026),
  homeHouseholdId: home,
  settingsMerged: true,
);

void main() {
  late _MockAuthRepository auth;
  late _MockUserRepository repo;
  late UserService service;
  late int resolves;
  late HouseholdWeekScope scope;

  setUpAll(() async {
    production.ServiceLocator.initialize(DIContainer());
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    auth = _MockAuthRepository();
    repo = _MockUserRepository();
    final permissions = _MockPermissionService();
    when(() => permissions.currentUserId).thenReturn(_me);
    final user = MockUser(uid: _me, email: 'anna@example.com');
    when(() => auth.currentUser).thenReturn(user);
    when(() => auth.authStateChanges()).thenAnswer((_) => const Stream.empty());
    when(() => repo.ensureBaseUserDocument(any())).thenAnswer((_) async {});
    service = UserService(
      repository: repo,
      authRepository: auth,
      firestoreRepository: _MockFirestoreRepository(),
      permissionService: () => permissions,
      profileSearchability: () => null,
      allergenShareMirror: OwnAllergenShareMirror(householdLinksFromLocator()),
    );
    addTearDown(service.dispose);
    resolves = 0;
    scope = HouseholdWeekScope(
      enabled: () => true,
      resolve: (_) async => 'hh-${++resolves}',
    );
  });

  tearDown(() async {
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  /// The sync as the app registers it (`registerHomeHouseholdScopeSync`),
  /// over the service's own notifications.
  HomeHouseholdScopeSync syncOver(UserService users) {
    final sync = HomeHouseholdScopeSync(
      profileChanges: users,
      read: () {
        final p = users.currentUserProfile;
        return (uid: p?.uid, homeHouseholdId: p?.homeHouseholdId);
      },
      invalidate: scope.invalidate,
    );
    addTearDown(sync.dispose);
    return sync;
  }

  Future<void> loadWithHome(String? home) async {
    when(
      () => repo.fetchProfile(_me),
    ).thenAnswer((_) async => _profile(home: home));
    await service.initialize();
  }

  group('first profile load', () {
    test('with a home drops what the scope held from before', () async {
      syncOver(service);
      expect(await scope.householdIdFor(_me), 'hh-1');

      await loadWithHome('hh-home');

      expect(await scope.householdIdFor(_me), 'hh-2');
    });

    test('without a home keeps it', () async {
      syncOver(service);
      expect(await scope.householdIdFor(_me), 'hh-1');

      await loadWithHome(null);

      expect(await scope.householdIdFor(_me), 'hh-1');
    });
  });

  group('setHomeHousehold', () {
    test('an accepted switch updates the profile, notifies and drops the '
        'scope', () async {
      await loadWithHome('hh-a');
      syncOver(service);
      expect(await scope.householdIdFor(_me), 'hh-1');
      when(
        () => repo.setHomeHousehold(_me, 'hh-b'),
      ).thenAnswer((_) async => (changed: true, weeksCopied: 2));
      var notified = 0;
      service.addListener(() => notified++);

      final result = await service.setHomeHousehold('hh-b');

      expect(result, (changed: true, weeksCopied: 2));
      expect(service.currentUserProfile?.homeHouseholdId, 'hh-b');
      expect(notified, greaterThan(0));
      expect(await scope.householdIdFor(_me), 'hh-2');
      verify(() => repo.setHomeHousehold(_me, 'hh-b')).called(1);
    });

    test('null clears the home', () async {
      await loadWithHome('hh-a');
      when(
        () => repo.setHomeHousehold(_me, null),
      ).thenAnswer((_) async => (changed: true, weeksCopied: 0));

      await service.setHomeHousehold(null);

      expect(service.currentUserProfile?.homeHouseholdId, isNull);
    });

    final failures = <String, (Object, Matcher)>{
      'a refusal (failed-precondition)': (
        FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'Not a household you belong to.',
        ),
        isA<HomeHouseholdRefusedException>(),
      ),
      'no connection (unavailable)': (
        FirebaseFunctionsException(code: 'unavailable', message: 'offline'),
        isA<HomeHouseholdOfflineException>(),
      ),
      'a timeout (deadline-exceeded)': (
        FirebaseFunctionsException(code: 'deadline-exceeded', message: 't'),
        isA<HomeHouseholdOfflineException>(),
      ),
      'a server error (internal)': (
        FirebaseFunctionsException(code: 'internal', message: 'x'),
        isA<HomeHouseholdChangeFailedException>(),
      ),
      'anything else': (
        StateError('boom'),
        isA<HomeHouseholdChangeFailedException>(),
      ),
    };
    for (final MapEntry(key: what, value: (error, matcher))
        in failures.entries) {
      test('$what leaves the profile and the scope as they were', () async {
        await loadWithHome('hh-a');
        syncOver(service);
        expect(await scope.householdIdFor(_me), 'hh-1');
        when(() => repo.setHomeHousehold(_me, 'hh-b')).thenThrow(error);

        await expectLater(service.setHomeHousehold('hh-b'), throwsA(matcher));

        expect(service.currentUserProfile?.homeHouseholdId, 'hh-a');
        expect(await scope.householdIdFor(_me), 'hh-1');
      });
    }
  });
}
