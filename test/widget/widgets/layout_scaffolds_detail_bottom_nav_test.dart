// BUT-1589: widget test for LayoutScaffolds.detailBottomNav (shipped BUT-1526).
//
// The shared detail/leaf bottom nav (used on settings, legal, notifications,
// FAQ) must keep the four main destinations one tap away, render NOTHING as
// selected (currentIndex null — no leaf view is a main tab), and push each
// destination's route with stack-based `pushNamed` so Back returns to the leaf
// view. Hem is the exception: it unwinds to the existing `/` instead.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/common/navigation/adaptive_navigation.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/helpers/base_widget_test.dart';

/// Records the names of routes pushed onto the navigator so the test can assert
/// which destination `detailBottomNav` navigated to. A NavigatorObserver is used
/// (rather than onGenerateRoute) because pushNamed('/') resolves to MaterialApp's
/// `home` and never reaches onGenerateRoute — the observer sees every push.
class _RoutePushRecorder extends NavigatorObserver {
  final List<String> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final name = route.settings.name;
    if (name != null) pushed.add(name);
    super.didPush(route, previousRoute);
  }
}

void main() {
  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
  });

  tearDown(() async {
    await BaseWidgetTest.teardownWidget();
  });

  // The four main destinations, in order, keyed by the `test-nav-<route>` keys
  // ButleryBottomNavigation stamps on each item.
  // PQ-17: Hem · Meny · Inköp · Mer; "Lägg till" is the separate plus.
  const expectedRoutes = ['/', '/veckomeny', '/inkopslista', '/mer'];

  final navigatorKey = GlobalKey<NavigatorState>();
  const homeKey = ValueKey('home');

  // Pumps the detail bottom nav on a leaf page above home, as in the app, and
  // returns the observer recording every pushed route name.
  Future<_RoutePushRecorder> pumpDetailNav(WidgetTester tester) async {
    final recorder = _RoutePushRecorder();
    await tester.pumpWidget(
      MaterialApp(
        // Fresh key per pump so a re-pump tears down the previous navigator
        // (a route pushed by an earlier tap would otherwise cover the nav).
        key: UniqueKey(),
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.lightTheme,
        navigatorKey: navigatorKey,
        navigatorObservers: [recorder],
        // Named pushes resolve to a throwaway page so navigation completes.
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          builder: (context) => settings.name == '/leaf'
              ? Scaffold(
                  bottomNavigationBar: LayoutScaffolds.detailBottomNav(
                    context,
                  ),
                )
              : const SizedBox.shrink(),
          settings: settings,
        ),
        home: const SizedBox(key: homeKey),
      ),
    );
    navigatorKey.currentState!.pushNamed('/leaf');
    await tester.pumpAndSettle();
    // Drop the setup pushes so only tap-driven navigation is recorded.
    recorder.pushed.clear();
    return recorder;
  }

  group('LayoutScaffolds.detailBottomNav', () {
    for (final signedIn in [true, false]) {
      testWidgets('the tab bar is ${signedIn ? 'kept' : 'left out'} when '
          '${signedIn ? 'signed in' : 'signed out'}', (tester) async {
        await TestServiceLocator.initialize();
        TestServiceLocator.registerMock<AuthService>(
          MockFactory.createAuthService(isAuthenticated: signedIn),
        );
        prod.ServiceLocator.initialize(DIContainer());
        addTearDown(prod.ServiceLocator.reset);

        await pumpDetailNav(tester);

        expect(
          find.byType(ButleryBottomNavigation),
          signedIn ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('a signed-out page ends above the system bar', (tester) async {
      await TestServiceLocator.initialize();
      TestServiceLocator.registerMock<AuthService>(
        MockFactory.createAuthService(isAuthenticated: false),
      );
      prod.ServiceLocator.initialize(DIContainer());
      addTearDown(prod.ServiceLocator.reset);
      tester.view.padding = const FakeViewPadding(bottom: 90);
      addTearDown(tester.view.reset);
      const body = Key('body');

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: const SizedBox.expand(key: body),
              bottomNavigationBar: LayoutScaffolds.detailBottomNav(context),
            ),
          ),
        ),
      );

      final view = tester.view;
      expect(
        tester.getRect(find.byKey(body)).bottom,
        (view.physicalSize.height - 90) / view.devicePixelRatio,
      );
    });

    testWidgets(
      'renders the shared bottom nav with the four main destinations and '
      'nothing selected',
      (tester) async {
        await pumpDetailNav(tester);

        // The shared bottom nav widget is used (not a bespoke one-off bar).
        final navFinder = find.byType(ButleryBottomNavigation);
        expect(navFinder, findsOneWidget);

        final nav = tester.widget<ButleryBottomNavigation>(navFinder);

        // All four main destinations are present, in mockup order.
        expect(nav.items.map((i) => i.route).toList(), expectedRoutes);

        // No leaf view is a main tab → nothing renders as selected.
        expect(nav.currentIndex, isNull);

        // Each destination is tappable (keyed for a11y/route matching).
        for (final route in expectedRoutes) {
          expect(
            find.byKey(ValueKey('test-nav-$route')),
            findsOneWidget,
            reason: 'missing nav item for route $route',
          );
        }
      },
    );

    testWidgets(
      'tapping a destination pushes its route (stack-based, Back returns)',
      (tester) async {
        for (final route in expectedRoutes.skip(1)) {
          final recorder = await pumpDetailNav(tester);

          await tester.tap(find.byKey(ValueKey('test-nav-$route')));
          await tester.pumpAndSettle();

          expect(
            recorder.pushed,
            contains(route),
            reason: 'tapping the $route destination should pushNamed($route)',
          );
        }
      },
    );

    // Pushing `/` would build a second MaterialApp.home — in the app a second
    // AuthWrapper with the same GlobalKey, left black under the new one.
    testWidgets('tapping Hem unwinds to the existing home', (tester) async {
      final recorder = await pumpDetailNav(tester);

      await tester.tap(find.byKey(const ValueKey('test-nav-/')));
      await tester.pumpAndSettle();

      expect(recorder.pushed, isEmpty);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(find.byKey(homeKey), findsOneWidget);
    });
  });
}
