// PQ-17: the shell itself. Four tabs Hem · Meny · Inköp · Mer, deep links
// open the right one, Back from another tab returns to Hem, the keyboard
// shortcuts still switch, and the chosen tab survives state restoration.
//
// The tab views are replaced through LayoutScaffolds.mainMenu(tabBuilder:),
// so the shell is tested without the views' providers.

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/keyboard/app_actions.dart'
    show mainTabSwitchRequest;
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/layout/detail_pane.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';
import 'package:butlery/widgets/common/layout/main_tab_shown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const _names = ['tab-hem', 'tab-meny', 'tab-inkop', 'tab-mer'];

Widget _tab(int i) => Center(child: Text(_names[i]));

/// A tab with a list and a right side, as Hem, Meny and Mer have.
Widget _paneTab(int i) => DetailPaneHost(
  master: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () => openDetail(context, '/a'),
        child: Text(_names[i]),
      ),
    ),
  ),
  onGenerateRoute: (settings) => MaterialPageRoute<void>(
    settings: settings,
    builder: (_) => const Text('page a'),
  ),
);

Widget _shellApp({int initialIndex = 0, Widget Function(int) tab = _tab}) =>
    MaterialApp(
      restorationScopeId: 'app',
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.lightTheme,
      home: LayoutScaffolds.mainMenu(
        initialIndex: initialIndex,
        tabBuilder: tab,
      ),
    );

/// The tab the IndexedStack shows.
int _shown(WidgetTester tester) =>
    tester.widget<IndexedStack>(find.byType(IndexedStack)).index!;

/// A phone: the bottom row, not the rail.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() => mainTabSwitchRequest.value = 0);

  testWidgets('every tab opens its own view', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_shellApp());
    expect(_shown(tester), LayoutScaffolds.homeTab);

    const routes = [
      Routes.home,
      Routes.weeklyMenu,
      Routes.shoppingList,
      Routes.more,
    ];
    for (var i = routes.length - 1; i >= 0; i--) {
      await tester.tap(find.byKey(ValueKey('test-nav-${routes[i]}')));
      await tester.pump();
      expect(_shown(tester), i, reason: routes[i]);
    }
  });

  for (final entry in {
    LayoutScaffolds.homeTab: 'Hem',
    LayoutScaffolds.menuTab: 'Meny',
    LayoutScaffolds.shoppingTab: 'Inköp',
    LayoutScaffolds.moreTab: 'Mer',
  }.entries) {
    testWidgets('a deep link to ${entry.value} opens that tab', (tester) async {
      await tester.pumpWidget(_shellApp(initialIndex: entry.key));
      expect(_shown(tester), entry.key);
    });
  }

  testWidgets('Back from another tab returns to Hem', (tester) async {
    await tester.pumpWidget(_shellApp(initialIndex: LayoutScaffolds.moreTab));
    final popped = await tester.binding.handlePopRoute();
    await tester.pump();
    expect(popped, isTrue);
    expect(_shown(tester), LayoutScaffolds.homeTab);
  });

  // BUT-2696: a page that filled the screen when the tablet was turned owns
  // the back button, and only on its own tab.
  testWidgets('Back closes a turned page before it leaves the tab', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _shellApp(initialIndex: LayoutScaffolds.moreTab, tab: _paneTab),
    );
    await tester.tap(find.text('tab-mer'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(800, 1280);
    await tester.pumpAndSettle();
    expect(find.text('page a'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_shown(tester), LayoutScaffolds.moreTab);
    expect(find.text('page a'), findsNothing);
    expect(find.text('tab-mer'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_shown(tester), LayoutScaffolds.homeTab);
  });

  testWidgets('a turned page on a hidden tab leaves Back alone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _shellApp(initialIndex: LayoutScaffolds.moreTab, tab: _paneTab),
    );
    await tester.tap(find.text('tab-mer'));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(800, 1280);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('test-rail-${Routes.home}')));
    await tester.pumpAndSettle();

    expect(_shown(tester), LayoutScaffolds.homeTab);
    expect(await tester.binding.handlePopRoute(), isFalse);
  });

  testWidgets('the keyboard shortcut switches tab', (tester) async {
    await tester.pumpWidget(_shellApp());
    mainTabSwitchRequest.value = LayoutScaffolds.shoppingTab;
    await tester.pump();
    expect(_shown(tester), LayoutScaffolds.shoppingTab);
  });

  testWidgets('the chosen tab survives state restoration', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_shellApp());
    await tester.tap(find.byKey(const ValueKey('test-nav-${Routes.more}')));
    await tester.pump();
    expect(_shown(tester), LayoutScaffolds.moreTab);

    await tester.restartAndRestore();
    expect(_shown(tester), LayoutScaffolds.moreTab);
  });

  testWidgets('the plus is no tab: it leaves the chosen tab as it is', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(_shellApp(initialIndex: LayoutScaffolds.menuTab));
    await tester.tap(find.byKey(const ValueKey('test-nav-add')));
    await tester.pumpAndSettle();
    expect(_shown(tester), LayoutScaffolds.menuTab);
  });

  testWidgets('on a tablet the rail switches the same tabs', (tester) async {
    tester.view.physicalSize = const Size(1024, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_shellApp());
    await tester.tap(find.byKey(const ValueKey('test-rail-${Routes.more}')));
    await tester.pump();
    expect(_shown(tester), LayoutScaffolds.moreTab);
  });

  testWidgets('only the chosen tab is told it is on screen', (tester) async {
    _phone(tester);
    final seen = <int, bool>{};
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
        home: LayoutScaffolds.mainMenu(
          tabBuilder: (i) => Builder(
            builder: (context) {
              seen[i] = MainTabShown.of(context);
              return Text(_names[i]);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    expect(seen, {0: true, 1: false, 2: false, 3: false});

    await tester.tap(
      find.byKey(const ValueKey('test-nav-${Routes.shoppingList}')),
    );
    await tester.pump();
    expect(seen, {0: false, 1: false, 2: true, 3: false});
  });
}
