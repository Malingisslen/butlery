// Megagenomgång B (09): Android's back used to be swallowed on every
// onboarding step (PopScope with no handler). It now goes one step back, like
// the Tillbaka button, and stays put on the first step.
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
}
