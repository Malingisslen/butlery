import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/views/unified_shopping/widgets/category_order_sheet.dart';
import 'package:butlery/widgets/common/sheets/butlery_sheet_card.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';

void main() {
  late int resets;
  late int saves;

  Future<void> openSheet(WidgetTester tester, {String? storeName}) async {
    resets = 0;
    saves = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('sv'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => CategoryOrderSheet.show(
                context,
                storeName: storeName,
                currentOrder: const [],
                onSave: (_) async => saves++,
                onReset: () async => resets++,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('Återställ calls the reset and closes the sheet', (tester) async {
    await openSheet(tester);

    await tester.tap(find.text('Återställ'));
    await tester.pumpAndSettle();

    expect(resets, 1);
    expect(saves, 0);
    expect(find.text('Återställ'), findsNothing);
  });

  testWidgets('the rows are one white card with the drag handles in it', (
    tester,
  ) async {
    await openSheet(tester);

    // U-13: the rows stand in the sheet's white card.
    expect(
      find.ancestor(
        of: find.byType(ButleryItemRow).first,
        matching: find.byType(ButlerySheetListCard),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Spara saves the order and closes the sheet', (tester) async {
    await openSheet(tester);

    await tester.tap(find.text('Spara ordning'));
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(resets, 0);
    expect(find.text('Spara ordning'), findsNothing);
  });

  testWidgets('the sheet explains what the order is for, naming the store', (
    tester,
  ) async {
    await openSheet(tester, storeName: 'ICA Maxi');

    expect(
      find.text(
        'Dra i handtaget. Varorna sorteras så här när du handlar i ICA Maxi.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('without a store the explanation does not name one', (
    tester,
  ) async {
    await openSheet(tester);

    expect(
      find.text('Dra i handtaget. Varorna sorteras så här när du handlar.'),
      findsOneWidget,
    );
  });
}
