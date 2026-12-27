// BUT-2726: the wizard is a PageView, so a swipe, an arrow key on the web or a
// screen reader's scroll could leave the birth-year step without the server's
// age check, and the step was then stored as done.
import 'dart:ui' show PointerDeviceKind, SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/services/account/age_verification_service.dart';
import 'package:butlery/services/onboarding/onboarding_progress_service.dart';
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_age_gate_page.dart';
import 'package:butlery/views/onboarding/onboarding_allergen_page.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/views/onboarding/onboarding_welcome_page.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

class _MockAge extends Mock implements AgeVerificationService {}

class _MockProgress extends Mock implements OnboardingProgressService {}

const _next = ValueKey('onboarding.next');

void main() {
  late _MockAge age;
  late _MockProgress progress;

  setUpAll(() => registerFallbackValue(OnboardingStep.ageGate));

  setUp(() async {
    await GetIt.instance.reset();
    age = _MockAge();
    when(() => age.verifyAge(any())).thenAnswer(
      (_) async => const AgeVerificationResult(compliant: true, isMinor: false),
    );
    progress = _MockProgress();
    when(
      () => progress.markStepComplete(
        userId: any(named: 'userId'),
        step: any(named: 'step'),
        isFinalStep: any(named: 'isFinalStep'),
      ),
    ).thenAnswer((_) async {});
    GetIt.instance
      ..registerFactory<OnboardingViewModel>(
        () => OnboardingViewModel(progressService: progress, userId: 'u1'),
      )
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

  Future<void> pumpWizard(WidgetTester tester, {int initialPage = 0}) async {
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: OnboardingView(initialPage: initialPage),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, {required bool forward}) async {
    await tester.fling(
      find.byType(PageView),
      Offset(forward ? -300 : 300, 0),
      1000,
    );
    await tester.pumpAndSettle();
  }

  void expectHeldOnAgeGate(WidgetTester tester) {
    expect(vmOf(tester).currentPage, 0);
    expect(find.byType(OnboardingAgeGatePage).hitTestable(), findsOneWidget);
    expect(find.byType(OnboardingWelcomePage), findsNothing);
    verifyNever(
      () => progress.markStepComplete(
        userId: any(named: 'userId'),
        step: any(named: 'step'),
        isFinalStep: any(named: 'isFinalStep'),
      ),
    );
  }

  testWidgets('a swipe does not leave the birth-year step', (tester) async {
    await pumpWizard(tester);

    await swipe(tester, forward: true);

    expectHeldOnAgeGate(tester);
  });

  testWidgets('a swipe does not leave it with an unchecked year either', (
    tester,
  ) async {
    await pumpWizard(tester);
    vmOf(tester).setBirthYear(1990);
    await tester.pumpAndSettle();

    await swipe(tester, forward: true);

    expectHeldOnAgeGate(tester);
    verifyNever(() => age.verifyAge(any()));
  });

  testWidgets('scroll keys do not leave it', (tester) async {
    await pumpWizard(tester);
    // The web binds a bare arrow to this intent; here it is sent to the page
    // itself, since the test host has the phone's key map.
    final page = tester.element(find.byType(OnboardingAgeGatePage));
    for (var i = 0; i < 12; i++) {
      Actions.maybeInvoke(
        page,
        const ScrollIntent(
          direction: AxisDirection.right,
          type: ScrollIncrementType.page,
        ),
      );
      await tester.pumpAndSettle();
    }
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
    }

    expectHeldOnAgeGate(tester);
  });

  testWidgets('a sideways mouse wheel does not leave it', (tester) async {
    await pumpWizard(tester);
    final centre = tester.getCenter(find.byType(PageView));
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(centre);
    await tester.sendEventToBinding(mouse.scroll(const Offset(400, 0)));
    await tester.pumpAndSettle();

    expectHeldOnAgeGate(tester);
  });

  testWidgets('a screen reader is offered no sideways scroll on it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpWizard(tester);

    expect(
      find.semantics.byAction(SemanticsAction.scrollLeft),
      findsNothing,
    );
    semantics.dispose();
  });

  testWidgets('Nästa leaves it once the server has said yes', (tester) async {
    await pumpWizard(tester);
    vmOf(tester).setBirthYear(1990);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();

    verify(() => age.verifyAge(1990)).called(1);
    expect(vmOf(tester).currentPage, 1);
    expect(find.byType(OnboardingWelcomePage).hitTestable(), findsOneWidget);
  });

  testWidgets('swiping between the later steps, and back to this one, works as '
      'before; from this one only Nästa goes on', (tester) async {
    await pumpWizard(tester, initialPage: 1);

    await swipe(tester, forward: true);
    expect(vmOf(tester).currentPage, 2);
    expect(find.byType(OnboardingAllergenPage).hitTestable(), findsOneWidget);
    await swipe(tester, forward: false);
    expect(vmOf(tester).currentPage, 1);
    await swipe(tester, forward: false);
    expect(vmOf(tester).currentPage, 0);
    expect(find.byType(OnboardingAgeGatePage).hitTestable(), findsOneWidget);

    await swipe(tester, forward: true);
    expect(vmOf(tester).currentPage, 0);
    expect(find.byType(OnboardingAgeGatePage).hitTestable(), findsOneWidget);
  });

  testWidgets('a slow drag back that crosses the middle settles on the step', (
    tester,
  ) async {
    await pumpWizard(tester, initialPage: 1);

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(PageView)) - const Offset(150, 0),
    );
    for (var i = 0; i < 15; i++) {
      await finger.moveBy(const Offset(20, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    // The finger turns back towards the later step before it lifts.
    for (var i = 0; i < 15; i++) {
      await finger.moveBy(const Offset(-20, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await finger.up();
    await tester.pumpAndSettle();

    expect(vmOf(tester).currentPage, 0);
    expect(
      tester.getTopLeft(find.byType(OnboardingAgeGatePage)).dx,
      tester.getTopLeft(find.byType(PageView)).dx,
    );
  });
}
