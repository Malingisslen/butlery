// One form for sign-in and sign-up (Malin 2026-12-07, val 52 and 53): the
// switch is a line of text under the form, the e-mail form of "Skapa konto"
// stays folded while Google or Apple is on offer, and the password rule gets
// a tick the moment what is typed satisfies it.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/auth/provider_sign_in_types.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/feature_flags/feature_flag_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/auth_viewmodel.dart';
import 'package:butlery/views/auth_view.dart';
import 'package:butlery/widgets/auth/password_rule_tick.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _Auth extends MockAuthService {
  bool providers = false;

  @override
  bool isProviderOffered(SignInProvider provider) => providers;
}

class _MockFeatureFlags extends Mock implements FeatureFlagService {}

void main() {
  late _Auth service;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
  });

  setUp(() async {
    await TestServiceLocator.initialize();
    service = _Auth();
    service.setAuthState(isAuthenticated: false, isLoading: false);
    TestServiceLocator.registerMock<AuthService>(service);
    TestServiceLocator.registerMock<AuthViewModel>(
      AuthViewModel(authService: service),
    );
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await TestServiceLocator.reset();
    BaseUnitTest.resetMocks();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        home: const AuthView(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> toggle(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('auth.toggleMode')));
    await tester.pumpAndSettle();
  }

  final nameField = find.byKey(const Key('name_field'));
  final useEmail = find.byKey(const ValueKey('auth.useEmail'));
  final password = find.byKey(const Key('password_field'));

  testWidgets('sign-in ends in a line that switches to "Skapa konto"', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Ny här?'), findsOneWidget);
    // Hidden by default while closed-testing signup allowlist is active.
    expect(find.text('Prova utan konto'), findsNothing);
    expect(nameField, findsNothing);

    await toggle(tester);

    expect(find.text('Har du redan ett konto?'), findsOneWidget);
    expect(nameField, findsOneWidget);
  });

  testWidgets(
    'sign-in shows "Prova utan konto" when enable_guest_entry is on',
    (
      tester,
    ) async {
      final flags = _MockFeatureFlags();
      when(
        () => flags.isEnabled(FeatureFlags.enableGuestEntry),
      ).thenReturn(true);
      TestServiceLocator.registerMock<FeatureFlagService>(flags);

      await pump(tester);

      expect(find.text('Ny här?'), findsOneWidget);
      expect(find.text('Prova utan konto'), findsOneWidget);
    },
  );

  testWidgets('with Google or Apple on offer the e-mail form is folded', (
    tester,
  ) async {
    service.providers = true;
    await pump(tester);
    await toggle(tester);

    expect(useEmail, findsOneWidget);
    expect(nameField, findsNothing);
    expect(find.byKey(const Key('email_field')), findsNothing);

    await tester.tap(useEmail);
    await tester.pumpAndSettle();

    expect(nameField, findsOneWidget);
    expect(useEmail, findsNothing);

    // Back to sign-in and again to "Skapa konto": folded once more.
    await toggle(tester);
    await toggle(tester);
    expect(useEmail, findsOneWidget);
    expect(nameField, findsNothing);
  });

  testWidgets('without a provider the e-mail form stands open', (tester) async {
    await pump(tester);
    await toggle(tester);

    expect(useEmail, findsNothing);
    expect(nameField, findsOneWidget);
  });

  testWidgets('the rule is ticked when what is typed satisfies it', (
    tester,
  ) async {
    await pump(tester);
    await toggle(tester);
    final tick = find.byKey(PasswordRuleTick.tickKey);

    expect(tick, findsNothing);
    expect(find.textContaining('Tolv eller fler tecken'), findsOneWidget);

    await tester.enterText(password, 'kort');
    await tester.pump();
    expect(tick, findsNothing);

    await tester.enterText(password, 'tolvtecknar1');
    await tester.pump();
    expect(tick, findsOneWidget);

    await tester.enterText(password, 'tre ord här');
    await tester.pump();
    expect(tick, findsOneWidget);

    await tester.enterText(password, 'en två');
    await tester.pump();
    expect(tick, findsNothing);
  });
}
