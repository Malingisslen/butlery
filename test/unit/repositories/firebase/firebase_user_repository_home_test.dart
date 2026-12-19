/// BUT-2561 del 5c: "Mitt hem" on the profile. `fetchProfile` reads
/// `homeHouseholdId` from the settings sub-doc; no serializer writes it back
/// (only the `setHomeHousehold` callable does); and
/// `FirebaseUserRepository.setHomeHousehold` calls that callable for the
/// signed-in account only.
library;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/models/user_profile.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

const _me = 'user-me';

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

class _FakeResult extends Fake implements HttpsCallableResult<Object?> {
  _FakeResult(this.data);
  @override
  final Object? data;
}

UserProfile _profile({String uid = _me, String? home}) => UserProfile(
  uid: uid,
  displayName: 'Malin',
  email: 'malin@example.com',
  joinedAt: DateTime.utc(2026, 1, 1),
  lastActiveAt: DateTime.utc(2026, 1, 1),
  homeHouseholdId: home,
);

void main() {
  late FakeFirebaseFirestore fs;
  late FakeAuthRepository auth;
  late _MockFunctions functions;
  late _MockCallable callable;
  late FirebaseUserRepository repo;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() {
    fs = FakeFirebaseFirestore();
    auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _me),
        userId: _me,
        isAuthenticated: true,
      );
    functions = _MockFunctions();
    callable = _MockCallable();
    when(() => functions.httpsCallable(any())).thenReturn(callable);
    repo = FirebaseUserRepository(
      firestore: fs,
      authRepository: auth,
      functions: functions,
    );
  });

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  Future<UserProfile?> fetchWithSettings(Map<String, dynamic> settings) async {
    await fs
        .collection('public_profiles')
        .doc(_me)
        .set(_profile().toFirestore());
    await fs
        .collection('users')
        .doc(_me)
        .collection('settings')
        .doc('preferences')
        .set(settings);
    return repo.fetchProfile(_me);
  }

  group('fetchProfile', () {
    test('reads the home from the settings sub-doc', () async {
      final profile = await fetchWithSettings({'homeHouseholdId': 'hh-1'});
      expect(profile?.homeHouseholdId, 'hh-1');
    });

    test('no field: no home', () async {
      final profile = await fetchWithSettings({'notificationsEnabled': true});
      expect(profile?.homeHouseholdId, isNull);
    });

    // The owner's client can write the field directly, so a value that is
    // not a usable id is no choice, as the server reads it.
    for (final bad in <Object>['', 'households/hh-1', 42, true]) {
      test('an unusable value ($bad) reads as no home', () async {
        final profile = await fetchWithSettings({'homeHouseholdId': bad});
        expect(profile?.homeHouseholdId, isNull);
        // The rest of the merge still ran.
        expect(profile?.settingsMerged, isTrue);
      });
    }

    test('an id longer than 1500 characters reads as no home', () async {
      final profile = await fetchWithSettings({
        'homeHouseholdId': 'h' * 1501,
      });
      expect(profile?.homeHouseholdId, isNull);
    });

    test('the public profile document is never a source', () async {
      await fs.collection('public_profiles').doc(_me).set({
        ..._profile().toFirestore(),
        'homeHouseholdId': 'hh-public',
      });
      final profile = await repo.fetchProfile(_me);
      expect(profile?.homeHouseholdId, isNull);
    });
  });

  group('no serializer writes the home', () {
    final profile = _profile(home: 'hh-1');

    test('toFirestore', () {
      expect(profile.toFirestore().containsKey('homeHouseholdId'), isFalse);
    });

    test('toFirestoreEditable', () {
      expect(
        profile.toFirestoreEditable().containsKey('homeHouseholdId'),
        isFalse,
      );
    });

    test('toPrivateSettings', () {
      expect(
        profile.toPrivateSettings().containsKey('homeHouseholdId'),
        isFalse,
      );
    });

    test('toJson', () {
      expect(profile.toJson().containsKey('homeHouseholdId'), isFalse);
    });
  });

  group('copyWith', () {
    test('keeps the home when not named', () {
      expect(
        _profile(home: 'hh-1').copyWith(displayName: 'M').homeHouseholdId,
        'hh-1',
      );
    });

    test('clears it with an explicit null', () {
      expect(
        _profile(home: 'hh-1').copyWith(homeHouseholdId: null).homeHouseholdId,
        isNull,
      );
    });
  });

  group('setHomeHousehold', () {
    void answer(Object? data) => when(
      () => callable.call<Object?>(any()),
    ).thenAnswer((_) async => _FakeResult(data));

    test(
      'calls the callable with the chosen id and returns its answer',
      () async {
        answer({'changed': true, 'weeksCopied': 3});

        final result = await repo.setHomeHousehold(_me, 'hh-2');

        expect(result, (changed: true, weeksCopied: 3));
        verify(() => functions.httpsCallable('setHomeHousehold')).called(1);
        verify(
          () => callable.call<Object?>({'householdId': 'hh-2'}),
        ).called(1);
      },
    );

    test('null clears the choice', () async {
      answer({'changed': true, 'weeksCopied': 0});

      await repo.setHomeHousehold(_me, null);

      verify(() => callable.call<Object?>({'householdId': null})).called(1);
    });

    test('an answer without the fields reads as nothing changed', () async {
      answer(null);

      expect(
        await repo.setHomeHousehold(_me, 'hh-2'),
        (changed: false, weeksCopied: 0),
      );
    });

    test('another account is refused before any call', () async {
      await expectLater(
        repo.setHomeHousehold('user-other', 'hh-2'),
        throwsA(isA<PermissionDeniedException>()),
      );
      verifyNever(() => functions.httpsCallable(any()));
    });

    test('a refusal from the server reaches the caller', () async {
      when(() => callable.call<Object?>(any())).thenThrow(
        FirebaseFunctionsException(
          code: 'failed-precondition',
          message: 'Not a household you belong to.',
        ),
      );

      await expectLater(
        repo.setHomeHousehold(_me, 'hh-gone'),
        throwsA(
          isA<FirebaseFunctionsException>().having(
            (e) => e.code,
            'code',
            'failed-precondition',
          ),
        ),
      );
    });
  });
}
