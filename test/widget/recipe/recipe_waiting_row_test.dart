import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/theme/app_dimensions.dart';
import 'package:butlery/widgets/recipe/recipe_waiting_row.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    int count, {
    VoidCallback? onTap,
  }) async {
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
        home: Scaffold(
          body: RecipeWaitingRow(count: count, onTap: onTap ?? () {}),
        ),
      ),
    );
  }

  testWidgets('is hidden at zero', (tester) async {
    await pump(tester, 0);
    expect(find.byKey(RecipeWaitingRow.rowKey), findsNothing);
  });

  testWidgets('says "1 sak" for one', (tester) async {
    await pump(tester, 1);
    expect(find.text('1 sak väntar på dig'), findsOneWidget);
  });

  testWidgets('says "saker" for several', (tester) async {
    await pump(tester, 3);
    expect(find.text('3 saker väntar på dig'), findsOneWidget);
  });

  testWidgets('calls onTap and meets the 48 dp tap target', (tester) async {
    var taps = 0;
    await pump(tester, 2, onTap: () => taps++);
    expect(
      tester.getSize(find.byType(InkWell)).height,
      greaterThanOrEqualTo(AppDimensions.minTouchTarget),
    );
    await tester.tap(find.byType(InkWell));
    expect(taps, 1);
  });

  testWidgets('has a button semantics label', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, 2);
    expect(
      find.bySemanticsLabel(RegExp('Visa vad som väntar')),
      findsOneWidget,
    );
    handle.dispose();
  });
}
