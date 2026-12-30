/// BUT-2801 (F-02): `LayoutScaffolds.mainMenu` builds only the active tab on
/// first frame, builds other tabs lazily on first visit, and retains visited
/// tabs inside the `IndexedStack`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/layout/layout_scaffolds.dart';

import '../../infrastructure/helpers/base_widget_test.dart';

void main() {
  setUpAll(() async {
    await BaseWidgetTest.setupWidget();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() async {
    await BaseWidgetTest.teardownWidget();
  });

  testWidgets(
    'builds only active tab initially, builds others on visit, and retains them',
    (tester) async {
      final builtTabs = <int>[];
      final initCounts = <int, int>{};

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
            initialIndex: LayoutScaffolds.homeTab,
            tabBuilder: (tab) {
              builtTabs.add(tab);
              return _CountingTab(
                tab: tab,
                onInit: () => initCounts[tab] = (initCounts[tab] ?? 0) + 1,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Only the active tab (Hem) was built on frame 1.
      expect(builtTabs, [LayoutScaffolds.homeTab]);
      expect(initCounts, {LayoutScaffolds.homeTab: 1});

      // Switch to Meny tab (index 1).
      await tester.tap(find.text('Meny').first);
      await tester.pumpAndSettle();

      expect(builtTabs, [LayoutScaffolds.homeTab, LayoutScaffolds.menuTab]);
      expect(initCounts, {
        LayoutScaffolds.homeTab: 1,
        LayoutScaffolds.menuTab: 1,
      });

      // Switch back to Hem tab — neither tab should be rebuilt/re-initialized.
      await tester.tap(find.text('Hem').first);
      await tester.pumpAndSettle();

      expect(builtTabs, [LayoutScaffolds.homeTab, LayoutScaffolds.menuTab]);
      expect(initCounts, {
        LayoutScaffolds.homeTab: 1,
        LayoutScaffolds.menuTab: 1,
      });
    },
  );
}

class _CountingTab extends StatefulWidget {
  const _CountingTab({required this.tab, required this.onInit});

  final int tab;
  final VoidCallback onInit;

  @override
  State<_CountingTab> createState() => _CountingTabState();
}

class _CountingTabState extends State<_CountingTab> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) =>
      Center(child: Text('Tab ${widget.tab}'));
}
