import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/mixins/state_notifier_mixin.dart';
import 'package:butlery/models/auth/mfa_types.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth/auth_provider_flows.dart';
import 'package:butlery/services/auth/provider_sign_in_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Provider extends Mock implements ProviderSignInService {}

class _Flow extends ChangeNotifier with StateNotifierMixin, AuthProviderFlows {
  _Flow(this.providerSignIn);

  @override
  final ProviderSignInService? providerSignIn;

  @override
  bool get isAuthenticated => false;

  @override
  void clearPendingMfa() {}

  @override
  void holdMfaChallenge(MfaResolverInfo challenge) =>
      fail('Unexpected challenge');

  @override
  Future<void> completeSignIn({
    required String method,
    bool isNewUser = false,
  }) async {
    fail('The unsuccessful attempt must not complete sign-in');
  }
}

void main() {
  const apple = SignInProvider.apple;
  const google = SignInProvider.google;
  late _Provider service;
  late _Flow flow;

  setUp(() {
    service = _Provider();
    flow = _Flow(service);
    addTearDown(flow.dispose);
  });

  for (final language in ['sv', 'en']) {
    test(
      'sign-in and reauthentication hide raw provider errors in $language',
      () async {
        final original = Locale(AppLocale.current.localeName);
        addTearDown(() => AppLocale.updateLocale(original));
        AppLocale.updateLocale(Locale(language));
        final failed = ProviderAttempt.failed(
          FirebaseAuthException(
            code: 'web-internal-error',
            message: 'private@example.invalid',
          ),
        );
        when(() => service.signIn(google)).thenAnswer((_) async => failed);
        when(
          () => service.reauthenticate(apple),
        ).thenAnswer((_) async => failed);

        expect(
          await flow.signInWithProvider(google),
          ProviderSignInOutcome.failed,
        );
        expect(flow.error, AppLocale.current.authProviderFailed('Google'));
        expect(flow.error, isNot(contains('web-internal-error')));
        expect(flow.isLoading, isFalse);
        expect(
          await flow.reauthenticateWithProvider(apple),
          ProviderSignInOutcome.failed,
        );
        expect(flow.error, AppLocale.current.authProviderFailed('Apple'));
        expect(flow.error, isNot(contains('private@example.invalid')));
        verify(() => service.signIn(google)).called(1);
        verify(() => service.reauthenticate(apple)).called(1);
      },
    );
  }

  test(
    'refused linking, cancellation and successful unlinking stay distinct',
    () async {
      when(() => service.linkProvider(apple)).thenAnswer(
        (_) async => ProviderAttempt.failed(
          FirebaseAuthException(code: 'credential-already-in-use'),
        ),
      );
      expect(await flow.linkProvider(apple), isFalse);
      expect(flow.error, AppLocale.current.signInMethodsAlreadyUsed('Apple'));
      when(
        () => service.linkProvider(apple),
      ).thenAnswer((_) async => const ProviderAttempt.cancelled());
      expect(await flow.linkProvider(apple), isFalse);
      expect(flow.error, isNull);
      when(() => service.unlinkProvider(apple)).thenAnswer((_) async {});
      expect(await flow.unlinkProvider(apple), isTrue);
      expect(flow.error, isNull);
      verify(() => service.unlinkProvider(apple)).called(1);
    },
  );

  test(
    'a failed password addition reports failure without private details',
    () async {
      when(
        () => service.addPassword(any()),
      ).thenThrow(StateError('private detail'));
      expect(await flow.addPasswordSignIn('test value'), isFalse);
      expect(flow.error, AppLocale.current.signInMethodsPasswordFailed);
      expect(flow.error, isNot(contains('private detail')));
    },
  );

  test(
    'missing provider support does not report a successful change',
    () async {
      final unavailable = _Flow(null);
      addTearDown(unavailable.dispose);
      expect(
        await unavailable.signInWithProvider(apple),
        ProviderSignInOutcome.failed,
      );
      expect(
        await unavailable.reauthenticateWithProvider(apple),
        ProviderSignInOutcome.failed,
      );
      expect(await unavailable.linkProvider(apple), isFalse);
      expect(await unavailable.unlinkProvider(apple), isFalse);
      expect(await unavailable.addPasswordSignIn('test value'), isFalse);
    },
  );
}
