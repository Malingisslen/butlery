/// The dish sheet offers swaps in the sheet itself: a tap on a suggestion
/// closes it with that dish, and the search row stays reachable when there are
/// no suggestions.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/services/menu/dish_shortfall.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/common/indicators/plate_line.dart';
import 'package:butlery/widgets/common/list/butlery_item_row.dart';
import 'package:butlery/widgets/menu/calendar/dish_sheet.dart';

import '../../infrastructure/factories/recipe_factory.dart';

void main() {
  Future<DishSheetResult?> open(
    WidgetTester tester,
    Future<SwapOffer> Function() load,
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
                  loadSuggestions: () async => SwapOffer([pasta]),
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

  testWidgets('says who can open the recipe, and nothing when everyone '
      'can', (tester) async {
    const line = 'Bara du kan öppna receptet';
    for (final whoCanOpen in [line, null]) {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('sv'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: DishSheet(
              title: 'Annas lasagne',
              subtitle: 'Mån · Middag',
              showWhoEats: false,
              whoCanOpen: whoCanOpen,
              loadSuggestions: () async => const SwapOffer([]),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('dish-sheet-who-can-open')),
        whoCanOpen == null ? findsNothing : findsOneWidget,
      );
      expect(
        find.text(line),
        whoCanOpen == null ? findsNothing : findsOneWidget,
      );
    }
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
    await open(tester, () async => const SwapOffer([]));

    expect(find.text('Visa receptet'), findsOneWidget);
    expect(find.text('Flytta'), findsOneWidget);
    expect(find.text('Ta bort'), findsOneWidget);
    for (final action in [
      DishAction.recipe,
      DishAction.move,
      DishAction.remove,
    ]) {
      final row = find.byKey(ValueKey('dish-sheet-${action.name}'));
      expect(row, findsOneWidget);
      // Only the row that takes the dish away is drawn in red.
      expect(
        tester.widget<ButleryItemRow>(row).danger,
        action == DishAction.remove,
      );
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
                  loadSuggestions: () async => const SwapOffer([]),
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

  testWidgets('few suggestions say how many recipes each demand kept out', (
    tester,
  ) async {
    final pasta = RecipeFactory.build(id: 'pasta', title: 'Pasta');
    await open(
      tester,
      () async => SwapOffer(
        [pasta],
        shortfall: const DishShortfall(unsafe: 15, offWish: 6, inWeek: 2),
      ),
    );

    expect(find.text('Pasta'), findsOneWidget);
    expect(
      find.text(
        'Varför inte fler? 15 passar inte säkert allergier och kost, '
        '6 följer inte önskemålet och 2 finns redan i veckan.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('no suggestion and nothing kept out says there are no more '
      'recipes', (tester) async {
    await open(
      tester,
      () async => const SwapOffer([], shortfall: DishShortfall()),
    );

    expect(
      find.text('Du har inte fler recept för den här måltiden.'),
      findsOneWidget,
    );
  });

  testWidgets('a full list says nothing about more', (tester) async {
    await open(tester, () async => const SwapOffer([]));

    expect(find.byKey(const ValueKey('dish-sheet-why-few')), findsNothing);
  });

  testWidgets('a pool that cannot be read is not called a lack of recipes', (
    tester,
  ) async {
    await open(tester, () async => throw StateError('offline'));

    expect(find.text('Förslagen kunde inte läsas.'), findsOneWidget);
    expect(find.text('Sök bland alla recept'), findsOneWidget);
  });
}
