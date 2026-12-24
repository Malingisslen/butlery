/// Who gets the question about raised terms at start, with the real service and
/// repositories (BUT-2680, BUT-2681).
library;

import 'dart:async';

import 'package:butlery/core/exceptions/permission_exceptions.dart';
import 'package:butlery/core/utils/timestamp_provider.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';
import 'package:butlery/repositories/interfaces/user_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/account/terms_acceptance.dart';
import 'package:butlery/services/user_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _UnansweredUsers extends Mock implements UserRepository {}

void main() {
  const userId = 'new-guest';
  late FirebaseUserRepository users;
  late ConsentService consents;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
  });

  setUp(() {
    final firestore = FakeFirebaseFirestore();
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: userId),
        userId: userId,
        isAuthenticated: true,
      );
    users = FirebaseUserRepository(
      firestore: firestore,
      authRepository: auth,
      timestampProvider: const TestTimestampProvider(),
    );
    consents = ConsentService(
      authRepository: auth,
      consentRepository: FirebaseConsentRepository(
        firestore: firestore,
        authRepository: auth,
      ),
    );
  });

  tearDownAll(TestServiceLocator.reset);

  test('an account that just accepted the terms is not asked', () async {
    await users.recordTermsAcceptance(userId, UserService.currentTermsVersion);

    expect(await consents.needsTermsAcceptance(), isFalse);
  });

  test('an account with no acceptance on record is asked', () async {
    expect(await consents.needsTermsAcceptance(), isTrue);
  });

  test('an account that accepted older terms is asked', () async {
    await users.recordTermsAcceptance(userId, '0.9');

    expect(await consents.needsTermsAcceptance(), isTrue);
  });

  test('someone with saved consents is asked about raised terms once, and the '
      'yes changes no consent', () async {
    await users.recordTermsAcceptance(userId, '0.9');
    expect(await consents.saveConsent(ConsentPurposes.defaults()), isTrue);
    expect(await consents.needsConsentRenewal(), isFalse);
    expect(await consents.needsTermsAcceptance(), isTrue);

    await acceptCurrentTerms(users, userId);

    expect(await consents.needsTermsAcceptance(), isFalse);
    final record = await consents.readConsent(refresh: true);
    expect(record!.purposes, ConsentPurposes.defaults());
  });

  test('a yes with no connection does not wait for the server', () {
    final offline = _UnansweredUsers();
    when(
      () => offline.recordTermsAcceptance(any(), any()),
    ).thenAnswer((_) => Completer<void>().future);

    fakeAsync((async) {
      var answered = false;
      acceptCurrentTerms(offline, userId).then((_) => answered = true);
      async.elapse(const Duration(seconds: 3));
      expect(answered, isTrue);
    });
  });

  test('nobody can accept for another account', () async {
    await expectLater(
      acceptCurrentTerms(users, 'someone-else'),
      throwsA(isA<PermissionDeniedException>()),
    );
  });
}
