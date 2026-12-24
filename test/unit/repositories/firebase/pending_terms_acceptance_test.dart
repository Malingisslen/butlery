// A terms acceptance given offline has no server time until it is sent, and an
// ordinary read then shows null. FakeFirebaseFirestore ignores GetOptions, so
// this pins the option with mocks.

// ignore_for_file: subtype_of_sealed_class

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

class _MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

class _MockDoc extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

class _MockSnap extends Mock
    implements DocumentSnapshot<Map<String, dynamic>> {}

void main() {
  setUpAll(() => registerFallbackValue(const GetOptions()));

  test('an acceptance waiting to be sent is read as given', () async {
    const uid = 'user-alice';
    final firestore = _MockFirestore();
    final collection = _MockCollection();
    final doc = _MockDoc();
    final snap = _MockSnap();
    when(() => firestore.collection(any())).thenReturn(collection);
    when(() => collection.doc(any())).thenReturn(doc);
    when(() => doc.get(any())).thenAnswer((_) async => snap);
    when(() => doc.get()).thenAnswer((_) async => snap);
    when(() => snap.data()).thenReturn({
      'termsAcceptedAt': Timestamp.fromDate(DateTime.utc(2026, 12, 24)),
      'termsVersion': '1.6',
    });
    final repository = FirebaseConsentRepository(
      firestore: firestore,
      authRepository: FakeAuthRepository()
        ..setAuthState(
          user: FakeUser(uid: uid),
          userId: uid,
          isAuthenticated: true,
        ),
    );

    expect(await repository.fetchAcceptedTermsVersion(uid), '1.6');

    final options =
        verify(() => doc.get(captureAny())).captured.single as GetOptions?;
    expect(
      options?.serverTimestampBehavior,
      ServerTimestampBehavior.estimate,
    );
  });
}
