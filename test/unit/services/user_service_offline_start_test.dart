// BUT-2817: a cold start without a connection must end with the cached profile
// or an error the user can retry. A Firestore write never completes offline.

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:fake_async/fake_async.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/household_links_from_locator.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/models/user_allergen_preferences.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firestore_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/family/own_allergen_share_mirror.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../infrastructure/di/test_service_locator.dart';
import '../../test_support/base_unit_test.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockUserRepository extends Mock implements UserRepository {}

class _MockFirestoreRepository extends Mock implements FirestoreRepository {}

final _cached = UserProfile(
  uid: 'uid-anna',
  displayName: 'Anna',
  email: '',
  isOnline: false,
  joinedAt: DateTime(2026),
  lastActiveAt: DateTime(2026),
  hasCompletedOnboarding: true,
  settingsMerged: true,
  allergenPreferences: const UserAllergenPreferences(
    trackedAllergens: {'jordnötter'},
    trackedDietary: {},
  ),
);

void main() {
  late _MockAuthRepository auth;
  late _MockUserRepository repo;

  setUpAll(() async {
    registerFallbackValue(_cached);
    production.ServiceLocator.initialize(DIContainer());
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    auth = _MockAuthRepository();
    repo = _MockUserRepository();
    when(() => auth.currentUser).thenReturn(
      MockUser(uid: 'uid-anna', email: 'anna@example.com'),
    );
    when(() => auth.authStateChanges()).thenAnswer((_) => const Stream.empty());
    when(() => auth.registrationDisplayNameFor(any())).thenReturn(null);
    when(
      () => repo.settingsDocumentExists(any()),
    ).thenAnswer((_) async => false);
    when(
      () => repo.saveProfile(any(), fields: any(named: 'fields')),
    ).thenAnswer((_) async {});
    when(
      () => repo.fillOwnNameWordPrefixes(any()),
    ).thenAnswer((_) async {});
  });

  tearDown(TestServiceLocator.reset);

  tearDownAll(BaseUnitTest.teardownUnit);

  Future<void> never(Invocation _) => Completer<void>().future;

  UserService buildService() => UserService(
    repository: repo,
    authRepository: auth,
    firestoreRepository: _MockFirestoreRepository(),
    permissionService: () => TestServiceLocator.get<PermissionService>(),
    profileSearchability: () => null,
    allergenShareMirror: OwnAllergenShareMirror(householdLinksFromLocator()),
  );

  test('the cached profile is loaded, allergies included, while the base '
      'document write waits for a connection', () {
    when(() => repo.ensureBaseUserDocument(any())).thenAnswer(never);
    when(() => repo.fetchProfile(any())).thenAnswer((_) async => _cached);

    fakeAsync((async) {
      final service = buildService();
      var loaded = false;
      unawaited(service.initialize().then((_) => loaded = true));
      async.elapse(const Duration(seconds: 5));

      expect(loaded, isTrue);
      expect(service.hasError, isFalse);
      expect(service.currentUserProfile?.displayName, 'Anna');
      expect(
        service.currentUserProfile?.allergenPreferences?.trackedAllergens,
        {'jordnötter'},
      );
    });
  });

  test('BUT-2840: a stored profile does not wait for the base document at '
      'all', () {
    when(() => repo.ensureBaseUserDocument(any())).thenAnswer(never);
    when(() => repo.fetchProfile(any())).thenAnswer((_) async => _cached);

    fakeAsync((async) {
      final service = buildService();
      var loaded = false;
      unawaited(service.initialize().then((_) => loaded = true));
      async.elapse(const Duration(milliseconds: 500));

      verify(() => repo.ensureBaseUserDocument('uid-anna')).called(1);
      expect(loaded, isTrue);
      expect(
        service.currentUserProfile?.allergenPreferences?.trackedAllergens,
        {'jordnötter'},
      );
      async.elapse(const Duration(seconds: 5));
    });
  });

  test('BUT-2840: a new account\'s profile is still made after its base '
      'document', () {
    when(() => repo.fetchProfile(any())).thenAnswer((_) async => null);
    when(
      () => repo.recordTermsAcceptance(any(), any()),
    ).thenAnswer((_) async {});

    fakeAsync((async) {
      final baseDocument = Completer<void>();
      when(
        () => repo.ensureBaseUserDocument(any()),
      ).thenAnswer((_) => baseDocument.future);
      final service = buildService();
      unawaited(service.initialize());
      async.elapse(const Duration(milliseconds: 500));
      verifyNever(() => repo.saveProfile(any(), fields: any(named: 'fields')));

      baseDocument.complete();
      async.elapse(const Duration(milliseconds: 500));
      verify(
        () => repo.saveProfile(any(), fields: any(named: 'fields')),
      ).called(1);
      expect(service.currentUserProfile, isNotNull);
    });
  });

  test('a profile that is not on the device gives an error to retry, and no '
      'new profile over the stored one', () {
    when(() => repo.ensureBaseUserDocument(any())).thenAnswer(never);
    when(() => repo.fetchProfile(any())).thenThrow(
      FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'),
    );

    fakeAsync((async) {
      final service = buildService();
      unawaited(service.initialize());
      async.elapse(const Duration(seconds: 5));

      expect(service.currentUserProfile, isNull);
      expect(service.hasError, isTrue);
      verifyNever(() => repo.saveProfile(any(), fields: any(named: 'fields')));

      // Back online, "Försök igen" gets in.
      when(() => repo.ensureBaseUserDocument(any())).thenAnswer((_) async {});
      when(() => repo.fetchProfile(any())).thenAnswer((_) async => _cached);
      unawaited(service.retryLoadProfile());
      async.elapse(const Duration(seconds: 1));

      expect(service.hasError, isFalse);
      expect(service.currentUserProfile?.displayName, 'Anna');
    });
  });

  test('a new account whose connection drops before the terms are recorded '
      'still finishes its load', () {
    when(() => repo.ensureBaseUserDocument(any())).thenAnswer((_) async {});
    when(() => repo.fetchProfile(any())).thenAnswer((_) async => null);
    when(() => repo.recordTermsAcceptance(any(), any())).thenAnswer(never);

    fakeAsync((async) {
      final service = buildService();
      var loaded = false;
      unawaited(service.initialize().then((_) => loaded = true));
      async.elapse(const Duration(seconds: 5));

      verify(() => repo.recordTermsAcceptance('uid-anna', any())).called(1);
      expect(loaded, isTrue);
      expect(service.currentUserProfile, isNotNull);
    });
  });

  test('accepting the terms does not wait forever for the server', () {
    when(() => repo.ensureBaseUserDocument(any())).thenAnswer((_) async {});
    when(() => repo.fetchProfile(any())).thenAnswer((_) async => _cached);
    when(() => repo.recordTermsAcceptance(any(), any())).thenAnswer(never);

    fakeAsync((async) {
      final service = buildService();
      bool? accepted;
      unawaited(
        service
            .acceptProviderTerms(displayName: 'Anna')
            .then((value) => accepted = value),
      );
      async.elapse(const Duration(seconds: 5));

      expect(accepted, isTrue);
    });
  });
}
