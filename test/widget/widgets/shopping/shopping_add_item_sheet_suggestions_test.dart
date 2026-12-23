/// V-141: the add sheet offers items while the name is typed, and a tap on
/// one fills the name.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/shopping/shopping_item_suggester.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/shopping/shopping_add_item_sheet.dart';

Future<void> _pump(WidgetTester tester, Future<ShoppingItemSuggester>? s) =>
    tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ShoppingAddItemSheet(
            suggestCategory: (_) => null,
            suggester: s,
          ),
        ),
      ),
    );

void main() {
  const suggestions = ValueKey('shopping-add-suggestions');

  testWidgets('typing offers pantry and registry items, and a tap fills the '
      'name', (tester) async {
    await _pump(
      tester,
      Future.value(
        const ShoppingItemSuggester(
          pantryNames: ['Mjölk'],
          registryNames: ['mjöl'],
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(suggestions), findsNothing);

    await tester.enterText(find.byType(TextFormField).first, 'mj');
    await tester.pump();
    expect(find.byKey(suggestions), findsOneWidget);
    expect(find.text('Mjölk'), findsOneWidget);
    expect(find.text('Mjöl'), findsOneWidget);
    // The reason stands beside the pantry's name and not the registry's.
    expect(find.text('Finns i skafferiet'), findsOneWidget);
    expect(find.bySemanticsLabel('Mjölk, Finns i skafferiet'), findsOneWidget);

    await tester.tap(find.text('Mjölk'));
    await tester.pump();
    expect(
      tester
          .widget<TextFormField>(find.byType(TextFormField).first)
          .controller!
          .text,
      'Mjölk',
    );
  });

  testWidgets('no suggester means no suggestions and no failure', (
    tester,
  ) async {
    await _pump(tester, null);
    await tester.enterText(find.byType(TextFormField).first, 'mj');
    await tester.pump();
    expect(find.byKey(suggestions), findsNothing);
  });
}
