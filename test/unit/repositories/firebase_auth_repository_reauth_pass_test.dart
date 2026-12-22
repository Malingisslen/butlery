import 'dart:io';

import 'package:butlery/repositories/firebase/firebase_auth_repository.dart';
import 'package:butlery/services/auth/sign_in_pass_request.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirebaseAuth extends Mock implements FirebaseAuth {}

class _MockUser extends Mock implements User {}

class _MockCredential extends Mock implements UserCredential {}

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

void main() {
  setUpAll(() {
    registerFallbackValue(
      EmailAuthProvider.credential(email: '', password: ''),
    );
    registerFallbackValue(HttpsCallableOptions());
  });

  group('reauthenticateWithPassword and the guest list (BUT-2590)', () {
    late List<String> calls;

    FirebaseAuthRepository repository({required bool emailVerified}) {
      final auth = _MockFirebaseAuth();
      final user = _MockUser();
      when(() => auth.currentUser).thenReturn(user);
      when(() => user.uid).thenReturn('uid-1');
      when(() => user.email).thenReturn('anna@example.com');
      when(() => user.emailVerified).thenReturn(emailVerified);
      when(() => user.reauthenticateWithCredential(any())).thenAnswer((
        _,
      ) async {
        calls.add('reauthenticate');
        return _MockCredential();
      });
      return FirebaseAuthRepository(
        firebaseAuth: auth,
        requestSignInPass: () async => calls.add('pass'),
      );
    }

    setUp(() => calls = []);

    test('an unverified account asks for the pass first', () async {
      await repository(
        emailVerified: false,
      ).reauthenticateWithPassword('password');

      expect(calls, ['pass', 'reauthenticate']);
    });

    test('a verified account asks for none', () async {
      await repository(
        emailVerified: true,
      ).reauthenticateWithPassword('password');

      expect(calls, ['reauthenticate']);
    });
  });

  test('the app registers its auth repository with the pass request', () {
    // The parameter is optional, so leaving it out would fail nowhere else.
    final source = File(
      'lib/core/di/modules/core_module.dart',
    ).readAsStringSync();
    expect(
      source,
      matches(
        RegExp(
          r'registerSingleton<AuthRepository>\(\s*FirebaseAuthRepository\('
          r'\s*requestSignInPass:',
        ),
      ),
    );
  });

  test('a pass that is not issued does not stop the password check', () async {
    final functions = _MockFunctions();
    final callable = _MockCallable();
    when(
      () => functions.httpsCallable(
        'issueSignInPass',
        options: any(named: 'options'),
      ),
    ).thenReturn(callable);
    when(() => callable.call<dynamic>()).thenAnswer(
      (_) async => throw FirebaseFunctionsException(
        code: 'unavailable',
        message: 'offline',
      ),
    );

    await expectLater(requestSignInPass(functions), completes);
    verify(() => callable.call<dynamic>()).called(1);
  });
}
