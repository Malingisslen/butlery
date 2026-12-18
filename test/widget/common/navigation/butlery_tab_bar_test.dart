import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/common/navigation/butlery_tab_bar.dart';

Widget _host(Widget bar) => MaterialApp(
  home: DefaultTabController(
    length: 2,
    child: Scaffold(body: Column(children: [bar])),
  ),
);

void main() {
  for (final tone in ButleryTabBarTone.values) {
    testWidgets('$tone tone draws one TabBar with its tabs', (tester) async {
      await tester.pumpWidget(
        _host(
          ButleryTabBar(
            tone: tone,
            tabs: const [
              Tab(text: 'A'),
              Tab(text: 'B'),
            ],
          ),
        ),
      );
      expect(find.byType(TabBar), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
    });
  }

  testWidgets('scrollable + startAligned starts flush', (tester) async {
    await tester.pumpWidget(
      _host(
        const ButleryTabBar(
          scrollable: true,
          startAligned: true,
          tabs: [
            Tab(text: 'A'),
            Tab(text: 'B'),
          ],
        ),
      ),
    );
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.isScrollable, isTrue);
    expect(bar.tabAlignment, TabAlignment.start);
  });

  testWidgets('scrollable alone keeps the Material default alignment', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const ButleryTabBar(
          scrollable: true,
          tabs: [
            Tab(text: 'A'),
            Tab(text: 'B'),
          ],
        ),
      ),
    );
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.isScrollable, isTrue);
    expect(bar.tabAlignment, isNull);
  });

  testWidgets('ink tone has no divider and a thick indicator', (tester) async {
    await tester.pumpWidget(
      _host(
        const ButleryTabBar(
          tone: ButleryTabBarTone.ink,
          tabs: [
            Tab(text: 'A'),
            Tab(text: 'B'),
          ],
        ),
      ),
    );
    final bar = tester.widget<TabBar>(find.byType(TabBar));
    expect(bar.dividerColor, Colors.transparent);
    expect(bar.indicatorWeight, AppDimensions.borderWidthThick);
  });
}
