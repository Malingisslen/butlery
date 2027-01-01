// BUT-2782: typing 4 digits of an under-15 birth year (e.g. mistyping 2019 for
// 1979) must NOT immediately lock the screen or lead to account deletion on
// the 4th keystroke. Age is checked when the user taps Nästa, with a clear
// confirmation step allowing typo correction before entering the permanent
// blocked screen — while never letting an under-15 user past step 0.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/bootstrap/handlers/app_shell_readiness.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_age_gate_blocked_view.dart';
import 'package:butlery/views/onboarding/onboarding_age_gate_page.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/views/onboarding/onboarding_welcome_page.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockAge extends Mock implements AgeVerificationService {}

class _MockAuth extends Mock implements AuthService {}

final _sv = AppLocalizationsSv();
const _field = Key('onboarding_age_gate_birth_year_field');
const _next = ValueKey('onboarding.next');

void main() {
  late _MockAge age;
  late _MockAuth auth;

  setUp(() async {
    await GetIt.instance.reset();
    AppShellReadiness.reset();
    age = _MockAge();
    when(() => age.verifyAge(any())).thenAnswer(
      (_) async => const AgeVerificationResult(compliant: true, isMinor: false),
    );
    auth = _MockAuth();
    when(() => auth.currentUser).thenReturn(FakeUser(uid: 'u1'));
    when(() => auth.currentUserId).thenReturn('u1');
    when(() => auth.deleteCurrentAuthUser()).thenAnswer((_) async {});
    when(() => auth.signOut()).thenAnswer((_) async {});

    GetIt.instance
      ..registerFactory<OnboardingViewModel>(OnboardingViewModel.new)
      ..registerSingleton<AgeVerificationService>(age)
      ..registerSingleton<AuthService>(auth);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    AppShellReadiness.reset();
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  OnboardingViewModel vmOf(WidgetTester tester) =>
      Provider.of<OnboardingViewModel>(
        tester.element(find.byType(Scaffold).first),
        listen: false,
      );

  Future<void> pumpWizard(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'typing 4 digits of an under-15 year does NOT immediately lock or delete',
    (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 6, 1)), () async {
        await pumpWizard(tester);

        // Mistyping 2019 (age 7) for 1979 must stay on the birth-year page.
        await tester.enterText(find.byKey(_field), '2019');
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingAgeGatePage), findsOneWidget);
        expect(find.byType(OnboardingAgeGateBlockedView), findsNothing);
        verifyNever(() => age.verifyAge(any()));
        verifyNever(() => auth.deleteCurrentAuthUser());
        verifyNever(() => auth.signOut());

        // User notices the typo and corrects it directly before tapping Nästa.
        await tester.enterText(find.byKey(_field), '1979');
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(_next));
        await tester.pumpAndSettle();

        verify(() => age.verifyAge(1979)).called(1);
        expect(
          find.byType(OnboardingWelcomePage).hitTestable(),
          findsOneWidget,
        );
      });
    },
  );

  testWidgets(
    'tapping Nästa on an under-15 year asks to confirm and "Ändra årtal" '
    'clears the field so an adult typo never wastes an invite',
    (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 6, 1)), () async {
        await pumpWizard(tester);

        await tester.enterText(find.byKey(_field), '2019');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_next));
        await tester.pumpAndSettle();

        expect(
          find.text(_sv.onboardingAgeGateConfirmYearTitle(2019)),
          findsOneWidget,
        );
        expect(find.byType(OnboardingAgeGateBlockedView), findsNothing);
        verifyNever(() => age.verifyAge(any()));
        verifyNever(() => auth.deleteCurrentAuthUser());

        await tester.tap(find.text(_sv.onboardingAgeGateChangeYear));
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingAgeGatePage), findsOneWidget);
        expect(find.byType(OnboardingAgeGateBlockedView), findsNothing);
        expect(vmOf(tester).currentPage, 0);
        expect(vmOf(tester).selectedBirthYear, isNull);
        final input = tester.widget<TextField>(
          find.descendant(
            of: find.byKey(_field),
            matching: find.byType(TextField),
          ),
        );
        expect(input.controller?.text, isEmpty);

        // Re-entering the real adult year advances cleanly.
        await tester.enterText(find.byKey(_field), '1979');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_next));
        await tester.pumpAndSettle();

        verify(() => age.verifyAge(1979)).called(1);
        expect(
          find.byType(OnboardingWelcomePage).hitTestable(),
          findsOneWidget,
        );
      });
    },
  );

  testWidgets(
    'confirming an under-15 year enters the hard blocked screen and never '
    'advances past step 0',
    (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 6, 1)), () async {
        await pumpWizard(tester);

        await tester.enterText(find.byKey(_field), '2019');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_next));
        await tester.pumpAndSettle();

        await tester.tap(
          find.text(_sv.onboardingAgeGateConfirmYearContinue(2019)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingAgeGateBlockedView), findsOneWidget);
        expect(find.byType(OnboardingWelcomePage), findsNothing);
        verifyNever(() => age.verifyAge(any()));

        // Only explicit sign-out on the blocked screen deletes and signs out.
        await tester.tap(
          find.byKey(const Key('onboarding_age_gate_signout_button')),
        );
        await tester.pumpAndSettle();
        verify(() => auth.deleteCurrentAuthUser()).called(1);
        verify(() => auth.signOut()).called(1);
      });
    },
  );

  testWidgets(
    'dismissing the under-15 confirmation dialog stays on step 0 without '
    'bypassing the age gate',
    (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 6, 1)), () async {
        await pumpWizard(tester);

        await tester.enterText(find.byKey(_field), '2015');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_next));
        await tester.pumpAndSettle();

        // Tap outside the dialog barrier.
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingAgeGatePage), findsOneWidget);
        expect(find.byType(OnboardingWelcomePage), findsNothing);
        expect(vmOf(tester).currentPage, 0);
        expect(vmOf(tester).selectedBirthYear, isNull);
        verifyNever(() => age.verifyAge(any()));
      });
    },
  );

  testWidgets(
    'the filled button changes the year, the text button confirms, and back '
    'means change the year',
    (tester) async {
      await withClock(Clock.fixed(DateTime(2026, 6, 1)), () async {
        await pumpWizard(tester);

        await tester.enterText(find.byKey(_field), '2015');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_next));
        await tester.pumpAndSettle();

        expect(
          find.widgetWithText(FilledButton, _sv.onboardingAgeGateChangeYear),
          findsOneWidget,
        );
        expect(
          find.widgetWithText(
            TextButton,
            _sv.onboardingAgeGateConfirmYearContinue(2015),
          ),
          findsOneWidget,
        );

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        expect(find.byType(OnboardingAgeGateBlockedView), findsNothing);
        expect(vmOf(tester).currentPage, 0);
        expect(vmOf(tester).selectedBirthYear, isNull);
        verifyNever(() => age.verifyAge(any()));
        verifyNever(() => auth.deleteCurrentAuthUser());
      });
    },
  );
}
