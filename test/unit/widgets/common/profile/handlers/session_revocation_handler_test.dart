// BUT-2481: who gets the "Logga ut från alla enheter" row, and the two
// questions it asks before the server is asked anything.

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/widgets/common/profile/handlers/session_revocation_handler.dart';

import '../../../../../infrastructure/helpers/widget_test_app.dart';
import '../../../../../infrastructure/mocks/production_mocks.dart'
    show MockAuthService;

class _MockUser extends Mock implements User {}

class _Auth extends MockAuthService {
  _Auth({required this.linked, bool anonymous = false}) {
    final user = _MockUser();
    when(() => user.isAnonymous).thenReturn(anonymous);
    setAuthState(currentUser: user, isAuthenticated: true);
  }

  final Set<SignInProvider> linked;

  @override
  bool isProviderLinked(SignInProvider provider) => linked.contains(provider);
}

void main() {
  test('no auth service: no row', () {
    expect(SessionRevocationHandler.providerFor(null), isNull);
  });

  test('a guest never gets the row, even with a provider linked', () {
    final auth = _Auth(linked: {SignInProvider.google}, anonymous: true);
    expect(SessionRevocationHandler.providerFor(auth), isNull);
  });

  test('a password-only account gets no row', () {
    expect(SessionRevocationHandler.providerFor(_Auth(linked: {})), isNull);
  });

  test('Google only gives Google', () {
    final auth = _Auth(linked: {SignInProvider.google});
    expect(SessionRevocationHandler.providerFor(auth), SignInProvider.google);
  });

  test('both linked: Apple wins', () {
    final auth = _Auth(
      linked: {SignInProvider.google, SignInProvider.apple},
    );
    expect(SessionRevocationHandler.providerFor(auth), SignInProvider.apple);
  });

  group('the two questions before anything is asked of the server', () {
    final sv = AppLocalizationsSv();

    setUp(() async {
      await GetIt.instance.reset();
      ServiceLocator.reset();
      final container = DIContainer();
      container.container.registerSingleton<AuthService>(
        _Auth(linked: {SignInProvider.google}),
      );
      ServiceLocator.initialize(container);
    });

    tearDown(() async {
      ServiceLocator.reset();
      await GetIt.instance.reset();
    });

    Future<void> start(WidgetTester tester) async {
      await tester.pumpWidget(
        createLocalizedTestApp(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => SessionRevocationHandler.handle(context),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('Avbryt on the first question asks nothing more', (
      tester,
    ) async {
      await start(tester);
      expect(find.text(sv.signOutEverywhereDialogTitle), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, sv.signOutEverywhereConfirm),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(TextButton, sv.commonCancel));
      await tester.pumpAndSettle();

      expect(find.text(sv.signOutEverywhereDialogTitle), findsNothing);
      expect(find.text(sv.signOutEverywhereReauthTitle), findsNothing);
    });

    testWidgets('confirming leads to the sign-in question, which can be '
        'cancelled', (tester) async {
      await start(tester);
      await tester.tap(
        find.widgetWithText(FilledButton, sv.signOutEverywhereConfirm),
      );
      await tester.pumpAndSettle();

      expect(find.text(sv.signOutEverywhereReauthTitle), findsOneWidget);
      expect(
        find.widgetWithText(
          FilledButton,
          sv.signOutEverywhereReauthAction('Google'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.widgetWithText(TextButton, sv.commonCancel));
      await tester.pumpAndSettle();
      expect(find.text(sv.signOutEverywhereReauthTitle), findsNothing);
    });
  });
}
