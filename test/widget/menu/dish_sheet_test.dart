/// The dish sheet offers swaps in the sheet itself: a tap on a suggestion
/// closes it with that dish, and the search row stays reachable when there are
/// no suggestions.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';

void main() {
  Future<DishSheetResult?> open(
    WidgetTester tester,
    Future<List<Recipe>> Function() load,
  ) async {
    DishSheetResult? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showModalBottomSheet(
                context: context,
                builder: (_) => DishSheet(
                  title: 'Soppa',
                  subtitle: 'Mån · Middag · 3 äter',
                  showWhoEats: false,
                  loadSuggestions: load,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('a tapped suggestion closes the sheet with that dish', (
    tester,
  ) async {
    final pasta = RecipeFactory.build(id: 'pasta', title: 'Pasta');
    DishSheetResult? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showModalBottomSheet(
                context: context,
                builder: (_) => DishSheet(
                  title: 'Soppa',
                  subtitle: 'Mån · Middag · 3 äter',
                  showWhoEats: false,
                  loadSuggestions: () async => [pasta],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Mån · Middag · 3 äter'), findsOneWidget);
    await tester.tap(find.text('Pasta'));
    await tester.pumpAndSettle();

    expect(result?.swapTo?.id, 'pasta');
  });

  testWidgets('a failed suggestion read still leaves the search row', (
    tester,
  ) async {
    await open(tester, () async => throw StateError('no pool'));

    expect(find.text('Sök bland alla recept'), findsOneWidget);
    expect(find.byType(PlateLine), findsNothing);
    expect(find.byType(ButleryItemRow), findsNWidgets(4));
  });

  testWidgets('offers Visa receptet, Flytta and Ta bort, each as its own row', (
    tester,
  ) async {
    await open(tester, () async => []);

    expect(find.text('Visa receptet'), findsOneWidget);
    expect(find.text('Flytta'), findsOneWidget);
    expect(find.text('Ta bort'), findsOneWidget);
    for (final action in [
      DishAction.recipe,
      DishAction.move,
      DishAction.remove,
    ]) {
      expect(find.byKey(ValueKey('dish-sheet-${action.name}')), findsOneWidget);
    }
  });

  testWidgets('shows the allergen line and "Byt tillbaka", which closes the '
      'sheet with that action', (tester) async {
    DishSheetResult? result;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showModalBottomSheet(
                context: context,
                builder: (_) => DishSheet(
                  title: 'Soppa',
                  subtitle: 'Mån · Middag',
                  showWhoEats: false,
                  allergenLine: const Text('Innehåller nötter'),
                  swapBackTitle: 'Pasta',
                  loadSuggestions: () async => const [],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Innehåller nötter'), findsOneWidget);
    await tester.tap(find.text('Byt tillbaka till Pasta'));
    await tester.pumpAndSettle();

    expect(result?.action, DishAction.swapBack);
  });
}
