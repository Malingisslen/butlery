/// A new account that just accepted the terms is not told they were updated,
/// and an account with no acceptance on record is still asked (BUT-2680).
///
/// Runs the real service and repositories, so it also runs on the code from
/// before the fix.
library;

import 'package:butlery/core/utils/timestamp_provider.dart';
import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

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

    expect(await consents.needsConsentRenewal(), isFalse);
  });

  test('an account with no acceptance on record is asked', () async {
    expect(await consents.needsConsentRenewal(), isTrue);
  });

  test('an account that accepted older terms is asked', () async {
    await users.recordTermsAcceptance(userId, '0.9');

    expect(await consents.needsConsentRenewal(), isTrue);
  });
}
