// BUT-2727: Nästa was live until the next frame, so two taps ran two age
// checks, and a tap while the next step slid in went past the welcome page.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/views/onboarding/onboarding_welcome_page.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockAge extends Mock implements AgeVerificationService {}

const _next = ValueKey('onboarding.next');

void main() {
  late _MockAge age;
  late Completer<AgeVerificationResult> answer;

  setUp(() async {
    await GetIt.instance.reset();
    age = _MockAge();
    when(() => age.verifyAge(any())).thenAnswer((_) => answer.future);
    GetIt.instance
      ..registerFactory<OnboardingViewModel>(OnboardingViewModel.new)
      ..registerSingleton<AgeVerificationService>(age);
    prod.ServiceLocator.initialize(DIContainer());
  });

  tearDown(() async {
    prod.ServiceLocator.reset();
    await GetIt.instance.reset();
  });

  OnboardingViewModel vmOf(WidgetTester tester) =>
      Provider.of<OnboardingViewModel>(
        tester.element(find.byType(Scaffold).first),
        listen: false,
      );

  Future<void> pumpWithYear(WidgetTester tester) async {
    // Made here, since a future from setUp completes outside the test's clock.
    answer = Completer();
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(),
      ),
    );
    await tester.pumpAndSettle();
    vmOf(tester).setBirthYear(1990);
    await tester.pumpAndSettle();
  }

  void allow() => answer.complete(
    const AgeVerificationResult(compliant: true, isMinor: false),
  );

  void expectWelcome(WidgetTester tester) {
    expect(vmOf(tester).currentPage, 1);
    expect(find.byType(OnboardingWelcomePage).hitTestable(), findsOneWidget);
  }

  testWidgets('two taps before the button is redrawn ask once and go one '
      'step', (tester) async {
    await pumpWithYear(tester);

    await tester.tap(find.byKey(_next));
    await tester.tap(find.byKey(_next));
    await tester.pump();
    allow();
    await tester.pumpAndSettle();

    expectWelcome(tester);
    verify(() => age.verifyAge(1990)).called(1);
  });

  testWidgets('a tap while the step is sliding in does not skip it', (
    tester,
  ) async {
    await pumpWithYear(tester);

    await tester.tap(find.byKey(_next));
    allow();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(vmOf(tester).currentPage, 1);
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();

    expectWelcome(tester);

    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
    expect(vmOf(tester).currentPage, 2);
  });

  testWidgets('with reduced motion the step changes at once and Nästa works '
      'again', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await pumpWithYear(tester);

    await tester.tap(find.byKey(_next));
    allow();
    await tester.pumpAndSettle();
    expectWelcome(tester);
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
    expect(vmOf(tester).currentPage, 2);
  });
}
