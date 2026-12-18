// One page change for the whole app (rörelse skiva 2a): slide in from the
// right over AppMotion.standard, the iOS edge swipe back kept, the end state
// at once under reduced motion.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_motion.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/theme/components/page_transition_theme.dart';

Widget _app({
  required TargetPlatform platform,
  bool reduced = false,
  required GlobalKey<NavigatorState> navigator,
  ThemeData? theme,
}) {
  return MaterialApp(
    navigatorKey: navigator,
    theme:
        theme ??
        ThemeData(
          platform: platform,
          pageTransitionsTheme: PageTransitionsTheme(
            builders: {
              for (final p in TargetPlatform.values)
                p: const ButleryPageTransitionsBuilder(),
            },
          ),
        ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: child!,
    ),
    home: const Scaffold(body: Text('home')),
  );
}

Future<void> _pushDetail(
  WidgetTester tester,
  GlobalKey<NavigatorState> navigator,
) async {
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: Center(
          child: ElevatedButton(
            onPressed: () {},
            child: const Text('detail'),
          ),
        ),
      ),
    ),
  );
}

double _detailLeft(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ElevatedButton)).dx;

Future<void> _pushFullscreen(GlobalKey<NavigatorState> navigator) async {
  navigator.currentState!.push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => Scaffold(
        body: Center(
          child: ElevatedButton(onPressed: () {}, child: const Text('detail')),
        ),
      ),
    ),
  );
}

double _detailTop(WidgetTester tester) =>
    tester.getTopLeft(find.byType(ElevatedButton)).dy;

void main() {
  test('the app theme gives every platform the shared builder', () {
    final builders = AppTheme.lightTheme.pageTransitionsTheme.builders;
    for (final platform in TargetPlatform.values) {
      expect(builders[platform], isA<ButleryPageTransitionsBuilder>());
    }
  });

  testWidgets(
    'a MaterialPageRoute under the app theme slides in from the right '
    'over AppMotion.standard',
    (tester) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _app(
          platform: TargetPlatform.android,
          navigator: nav,
          theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.android),
        ),
      );
      await _pushDetail(tester, nav);
      await tester.pump();
      await tester.pump(AppMotion.standard ~/ 4);
      final mid = _detailLeft(tester);
      await tester.pump(AppMotion.standard);
      final end = _detailLeft(tester);
      expect(mid, greaterThan(end));
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  test('the route takes AppMotion.standard', () {
    expect(
      const ButleryPageTransitionsBuilder().transitionDuration,
      AppMotion.standard,
    );
  });

  testWidgets('with reduced motion on the platform the route has no duration', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    expect(
      const ButleryPageTransitionsBuilder().transitionDuration,
      Duration.zero,
    );
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    group('$platform', () {
      testWidgets('slides in from the right over 240 ms', (tester) async {
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(_app(platform: platform, navigator: nav));
        await _pushDetail(tester, nav);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        final width =
            tester.view.physicalSize.width / tester.view.devicePixelRatio;
        final mid = _detailLeft(tester);
        expect(mid, greaterThan(0));
        expect(mid, lessThan(width * 1.5));
        await tester.pump(const Duration(milliseconds: 180));
        final end = _detailLeft(tester);
        await tester.pump(const Duration(milliseconds: 20));
        expect(tester.hasRunningAnimations, isFalse);
        expect(_detailLeft(tester), end);
        expect(mid, greaterThan(end));
        expect(find.text('home'), findsNothing);
      });

      testWidgets('a drag from the left edge pops the route', (tester) async {
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(_app(platform: platform, navigator: nav));
        await _pushDetail(tester, nav);
        await tester.pumpAndSettle();
        expect(find.text('detail'), findsOneWidget);

        final gesture = await tester.startGesture(const Offset(2, 300));
        await gesture.moveBy(const Offset(100, 0));
        await tester.pump();
        await gesture.moveBy(const Offset(300, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();

        expect(find.text('detail'), findsNothing);
        expect(find.text('home'), findsOneWidget);
      });

      testWidgets('reduced motion: the page is in place and reachable', (
        tester,
      ) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          _app(platform: platform, reduced: true, navigator: nav),
        );
        await _pushDetail(tester, nav);
        await tester.pump();
        await tester.pump();
        final left = _detailLeft(tester);
        expect(left, lessThan(400));
        await tester.tap(find.byType(ElevatedButton));
        await tester.pump();
        expect(tester.takeException(), isNull);
        // The page under is not reachable in the semantics at the same time.
        final handle = tester.ensureSemantics();
        expect(find.bySemanticsLabel('home'), findsNothing);
        handle.dispose();
        // Focus goes to the page.
        expect(FocusManager.instance.primaryFocus, isNotNull);
      });

      testWidgets('a pop in the middle of the slide leaves the page below', (
        tester,
      ) async {
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(_app(platform: platform, navigator: nav));
        await _pushDetail(tester, nav);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        nav.currentState!.pop();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('home'), findsOneWidget);
        expect(find.text('detail'), findsNothing);
      });
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('$platform: a fullscreen dialog rises from the bottom', (
      tester,
    ) async {
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_app(platform: platform, navigator: nav));
      await _pushFullscreen(nav);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final mid = _detailTop(tester);
      final left = _detailLeft(tester);
      await tester.pumpAndSettle();
      final end = _detailTop(tester);
      expect(mid, greaterThan(end));
      expect(_detailLeft(tester), left);
    });

    testWidgets('$platform: a fullscreen dialog does not slide when reduced', (
      tester,
    ) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        _app(platform: platform, reduced: true, navigator: nav),
      );
      await _pushFullscreen(nav);
      await tester.pump();
      await tester.pump();
      final top = _detailTop(tester);
      await tester.pumpAndSettle();
      expect(_detailTop(tester), top);
    });
  }
}
