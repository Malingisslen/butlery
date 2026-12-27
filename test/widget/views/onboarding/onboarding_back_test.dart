// Megagenomgång B (09): Android's back used to be swallowed on every
// onboarding step (PopScope with no handler). It now goes one step back, like
// the Tillbaka button, and stays put on the first step.
import '../../../views/design_states/state_harness.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:provider/provider.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/viewmodels/onboarding_viewmodel.dart';
import 'package:butlery/views/onboarding/onboarding_view.dart';
import 'package:butlery/views/onboarding/onboarding_welcome_page.dart';

import '../../../infrastructure/helpers/widget_test_app.dart';

void main() {
  setUp(() async {
    await GetIt.instance.reset();
    GetIt.instance.registerFactory<OnboardingViewModel>(
      () => OnboardingViewModel(),
    );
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

  testWidgets('back goes one step back, and stays on the first step', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(initialPage: 2),
      ),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    expect(vmOf(tester).currentPage, 2);

    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    expect(vmOf(tester).currentPage, 1);

    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    expect(vmOf(tester).currentPage, 0);

    unawaited(navigator.maybePop());
    await tester.pumpAndSettle();
    expect(vmOf(tester).currentPage, 0);
  });

  // A slide of zero length asserts in debug, so the step is jumped to.
  testWidgets('with reduced motion back changes the step at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(initialPage: 2),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('onboarding.back')));
    await tester.pumpAndSettle();

    expect(vmOf(tester).currentPage, 1);
    expect(find.byType(OnboardingWelcomePage).hitTestable(), findsOneWidget);
  });

  testWidgets('step text is written out and Tillbaka stands top left with '
      'one Nästa below', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(initialPage: 1),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Steg 2 av 4'), findsOneWidget);
    final back = find.byKey(const ValueKey('onboarding.back'));
    expect(back, findsOneWidget);
    expect(find.text('Tillbaka'), findsOneWidget);
    expect(
      tester.getTopLeft(back).dy,
      lessThan(tester.getTopLeft(find.text('Steg 2 av 4')).dy),
    );
    expect(find.byKey(const ValueKey('onboarding.next')), findsOneWidget);

    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(vmOf(tester).currentPage, 0);
    expect(find.byKey(const ValueKey('onboarding.back')), findsNothing);
  });

  testWidgets('at 200 % Tillbaka and Hoppa över are both whole on screen', (
    tester,
  ) async {
    await loadButlerySans();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScaffold: false,
        child: const OnboardingView(initialPage: 2),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final back = tester.getRect(find.byKey(const ValueKey('onboarding.back')));
    final skip = tester.getRect(
      find.ancestor(
        of: find.text('Hoppa över'),
        matching: find.byType(TextButton),
      ),
    );
    for (final button in [back, skip]) {
      expect(button.left, greaterThanOrEqualTo(0));
      expect(button.right, lessThanOrEqualTo(360));
      expect(button.height, greaterThanOrEqualTo(48));
    }
    expect(back.right, lessThanOrEqualTo(skip.left));
    final words = tester.getRect(find.text('Hoppa över'));
    expect(words.right, lessThanOrEqualTo(skip.right));
    expect(words.bottom, lessThanOrEqualTo(skip.bottom));
  });
}
