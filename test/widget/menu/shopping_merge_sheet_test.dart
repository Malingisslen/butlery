/// P6-U02: the merge sheet (#inkopmergeoppen).
///
/// Summary first: the line "N rätter ger M rader. Efter sammanslagning blir
/// det K varor." and three figures. "Visa detaljer" opens the three switches.
/// The hero says what will be
/// written, the pantry's degraded mode is said with a retry
/// and nothing is written by the sheet itself.
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/pantry/pantry_item.dart';
import 'package:butlery/models/recipe/recipe_ingredient.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/models/unified/unified_shopping_list.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart' show DayOfWeek;
import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/services/shopping/menu_shopping_list_generator.dart';
import 'package:butlery/services/shopping/sent_weeks.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/theme/app_mode_colors.dart';
import 'package:butlery/widgets/menu/shopping_merge_sheet.dart';

Recipe _recipe(String id, List<RecipeIngredient> entries) => Recipe(
  core: RecipeCore(
    id: id,
    title: id,
    description: '',
    ingredients: entries.map((e) => e.raw).toList(),
    structuredIngredients: entries,
    instructions: const ['x'],
    mealType: 'Middag',
  ),
  type: RecipeType.personal,
);

RecipeIngredient _ing(double amount, String unit, String name) =>
    RecipeIngredient(amount: amount, unit: unit, name: name, raw: name);

/// 3 dishes, 6 rows, 3 items after merging (1 row converted).
final _source = MenuShoppingListGenerator.sourceForMenu({
  'Middag': [
    _recipe('r1', [_ing(1, 'st', 'gul lök'), _ing(2, 'dl', 'mjölk')]),
    _recipe('r2', [_ing(1, 'st', 'gul lök'), _ing(100, 'ml', 'mjölk')]),
    _recipe('r3', [_ing(1, 'st', 'gul lök'), _ing(500, 'g', 'pasta')]),
  ],
}, DateTime(2026, 6, 10));

final _pasta = PantryItem(
  id: 'p1',
  ingredientName: 'pasta',
  quantity: 1,
  unit: 'kg',
  location: PantryLocation.pantry,
  addedAt: DateTime(2026, 6, 1),
);

class _Harness {
  ShoppingMergeChoice? result;
  bool closed = false;
  int retries = 0;
}

Future<_Harness> _open(
  WidgetTester tester, {
  ThemeData? theme,
  MenuShoppingPantry pantry = const MenuShoppingPantry.read([]),
  MenuShoppingPantry retryAnswer = const MenuShoppingPantry.read([]),
  bool updatesList = false,
  bool emptyWeek = false,
  int unresolvedRecipes = 0,
  int lunchboxPortions = 0,
  MenuShoppingListTargets? targets,
  MenuShoppingSource? source,
}) async {
  final harness = _Harness();
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      locale: const Locale('sv'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              harness.result = await showShoppingMergeSheet(
                context,
                source:
                    source ??
                    MenuShoppingSource(
                      week: _source.week,
                      placements: emptyWeek ? const [] : _source.placements,
                      recipeCount: _source.recipeCount,
                      unresolvedRecipes: unresolvedRecipes,
                      lunchboxPortions: lunchboxPortions,
                    ),
                pantry: pantry,
                retryPantry: () async {
                  harness.retries++;
                  return retryAnswer;
                },
                updatesList: updatesList,
                targets: targets,
              );
              harness.closed = true;
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return harness;
}

Finder _hero(String label) => find.descendant(
  of: find.byKey(ShoppingMergeSheet.confirmKey),
  matching: find.text(label),
);

void main() {
  testWidgets('a week with lunchbox portions says the list counts them; '
      'without any the line is absent', (tester) async {
    await _open(tester, lunchboxPortions: 2);
    final line = find.byKey(const ValueKey('shopping-merge-lunchbox-portions'));
    expect(line, findsOneWidget);
    expect(
      tester.widget<Text>(line).data,
      'Listan räknar med 2 extra portioner till lunch',
    );

    await tester.pumpWidget(const SizedBox());
    await _open(tester);
    expect(
      find.byKey(const ValueKey('shopping-merge-lunchbox-portions')),
      findsNothing,
    );
  });

  testWidgets('summary first: the line, the three figures '
      '(TR::FLOW::02::veckomeny::till-inköpslistan)', (tester) async {
    await _open(
      tester,
      pantry: MenuShoppingPantry.read([_pasta]),
    );

    expect(find.text('Till inköpslistan'), findsOneWidget);
    final summary = tester.widget<Text>(
      find.byKey(ShoppingMergeSheet.summaryKey),
    );
    expect(
      summary.textSpan!.toPlainText(),
      '3 rätter ger 6 rader. Efter sammanslagning blir det 2 varor.',
    );
    Finder stat(String id, String value) => find.descendant(
      of: find.byKey(ShoppingMergeSheet.statKey(id)),
      matching: find.text(value),
    );
    expect(stat('merged', '3'), findsOneWidget);
    expect(stat('converted', '1'), findsOneWidget);
    expect(stat('atHome', '1'), findsOneWidget);
    expect(_hero('Lägg till 2 varor'), findsOneWidget);
    // Details closed: no rule shows.
    expect(find.text('Slå samman dubbletter'), findsNothing);
  });

  testWidgets('two weeks sent together are summed up by their dates '
      '(BUT-2548)', (tester) async {
    await _open(
      tester,
      source: MenuShoppingSource(
        week: DateTime(2026, 12, 28),
        placements: _source.placements,
        recipeCount: _source.recipeCount,
        sent: SentWeeks.of(
          [DateTime(2026, 12, 28), DateTime(2027, 1, 4)],
          const [],
          now: DateTime(2026, 12, 28),
        ),
      ),
    );

    final summary = tester.widget<Text>(
      find.byKey(ShoppingMergeSheet.summaryKey),
    );
    expect(
      summary.textSpan!.toPlainText(),
      '3 rätter, 28 dec till 10 jan. Efter sammanslagning blir det 3 varor.',
    );
  });

  testWidgets('one week left of a pair reads as one week', (tester) async {
    await _open(
      tester,
      source: MenuShoppingSource(
        week: DateTime(2027, 1, 4),
        placements: _source.placements,
        recipeCount: _source.recipeCount,
        sent: SentWeeks.of(
          [DateTime(2026, 12, 28), DateTime(2027, 1, 4)],
          const [],
          now: DateTime(2027, 1, 5),
        ),
      ),
    );

    final summary = tester.widget<Text>(
      find.byKey(ShoppingMergeSheet.summaryKey),
    );
    expect(
      summary.textSpan!.toPlainText(),
      '3 rätter ger 6 rader. Efter sammanslagning blir det 3 varor.',
    );
  });

  testWidgets('Visa detaljer opens the three switches, and they change what '
      'the hero will add', (tester) async {
    await _open(tester);

    await tester.tap(find.byKey(ShoppingMergeSheet.detailsToggleKey));
    await tester.pumpAndSettle();

    for (final title in [
      'Slå samman dubbletter',
      'Konvertera enheter',
      'Dra bort skafferivaror',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.textContaining('Ersätt'), findsNothing);
    expect(find.text('Dölj detaljer'), findsOneWidget);
    expect(_hero('Lägg till 3 varor'), findsOneWidget);

    await tester.tap(
      find.byKey(ShoppingMergeSheet.switchKey(ShoppingMergeSwitch.duplicates)),
    );
    await tester.pumpAndSettle();
    expect(_hero('Lägg till 6 varor'), findsOneWidget);
  });

  testWidgets('a list that already holds the week\'s rows: the hero says '
      'Uppdatera listan and a caption says what is kept', (tester) async {
    final harness = await _open(tester, updatesList: true);

    expect(_hero('Uppdatera listan'), findsOneWidget);
    expect(_hero('Lägg till 3 varor'), findsNothing);
    final caption = find.byKey(ShoppingMergeSheet.updatesListKey);
    expect(caption, findsOneWidget);
    expect(
      tester.widget<Text>(caption).data,
      AppLocalizationsSv().shoppingMergeUpdateBody,
    );

    await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
    await tester.pumpAndSettle();
    expect(harness.result!.merge.itemCount, 3);
  });

  testWidgets('a first merge says Lägg till and shows no update caption', (
    tester,
  ) async {
    await _open(tester);

    expect(_hero('Lägg till 3 varor'), findsOneWidget);
    expect(find.byKey(ShoppingMergeSheet.updatesListKey), findsNothing);
  });

  testWidgets('an update with nothing left to buy can still be confirmed, '
      'because it takes the old rows off', (tester) async {
    final harness = await _open(tester, updatesList: true, emptyWeek: true);

    expect(_hero('Uppdatera listan'), findsOneWidget);
    await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
    await tester.pumpAndSettle();

    expect(harness.closed, isTrue);
    expect(harness.result!.merge.itemCount, 0);
  });

  testWidgets('a first merge with nothing to add cannot be confirmed', (
    tester,
  ) async {
    final harness = await _open(tester, emptyWeek: true);

    await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
    await tester.pumpAndSettle();

    expect(harness.closed, isFalse);
    expect(find.byKey(ShoppingMergeSheet.confirmKey), findsOneWidget);
  });
  testWidgets('what is at home is listed with why it was left off', (
    tester,
  ) async {
    await _open(tester, pantry: MenuShoppingPantry.read([_pasta]));

    final card = find.byKey(ShoppingMergeSheet.coveredKey);
    expect(
      find.descendant(of: card, matching: find.text('pasta')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: card, matching: find.text('1 kg · Skafferi')),
      findsOneWidget,
    );
  });

  testWidgets(
    'Slut puts the row on the list and Har hemma takes it off again',
    (
      tester,
    ) async {
      final harness = await _open(
        tester,
        pantry: MenuShoppingPantry.read([_pasta]),
      );
      expect(_hero('Lägg till 2 varor'), findsOneWidget);

      await tester.tap(find.byKey(ShoppingMergeSheet.ranOutKey('pasta')));
      await tester.pumpAndSettle();
      expect(_hero('Lägg till 3 varor'), findsOneWidget);
      expect(find.text('Hamnar på listan'), findsOneWidget);

      await tester.tap(find.byKey(ShoppingMergeSheet.ranOutKey('pasta')));
      await tester.pumpAndSettle();
      expect(_hero('Lägg till 2 varor'), findsOneWidget);
      expect(find.text('Hamnar på listan'), findsNothing);

      await tester.tap(find.byKey(ShoppingMergeSheet.ranOutKey('pasta')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
      await tester.pumpAndSettle();
      expect(
        [for (final item in harness.result!.merge.usedUp) item.id],
        ['p1'],
      );
    },
  );

  testWidgets('a screen reader hears which row Slut and Har hemma answer for', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await _open(tester, pantry: MenuShoppingPantry.read([_pasta]));

      final ranOut = find.bySemanticsLabel('Slut, pasta');
      expect(
        tester.getSemantics(ranOut),
        isSemantics(isButton: true, hasTapAction: true),
      );

      tester.semantics.tap(find.semantics.byLabel('Slut, pasta'));
      await tester.pumpAndSettle();

      expect(_hero('Lägg till 3 varor'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Har hemma, pasta')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(find.bySemanticsLabel('Slut, pasta'), findsNothing);
    } finally {
      handle.dispose();
    }
  });

  testWidgets('a staple is at home with no Slut', (tester) async {
    await _open(
      tester,
      pantry: MenuShoppingPantry.read([_pasta.copyWith(isStaple: true)]),
    );

    expect(find.byKey(ShoppingMergeSheet.coveredKey), findsOneWidget);
    expect(find.byKey(ShoppingMergeSheet.ranOutKey('pasta')), findsNothing);
  });

  testWidgets('an unreadable pantry is said, with Försök igen that reads it '
      'again', (tester) async {
    final harness = await _open(
      tester,
      pantry: const MenuShoppingPantry.unavailable(),
      retryAnswer: MenuShoppingPantry.read([_pasta]),
    );

    expect(find.byKey(ShoppingMergeSheet.pantryUnavailableKey), findsOneWidget);
    expect(
      find.text(
        'Skafferiet gick inte att läsa, så listan görs utan skafferiavdrag.',
      ),
      findsOneWidget,
    );
    expect(_hero('Lägg till 3 varor'), findsOneWidget);

    await tester.tap(find.byKey(ShoppingMergeSheet.pantryRetryKey));
    await tester.pumpAndSettle();

    expect(harness.retries, 1);
    expect(find.byKey(ShoppingMergeSheet.pantryUnavailableKey), findsNothing);
    expect(_hero('Lägg till 2 varor'), findsOneWidget);
  });

  testWidgets('the hero returns the merge it showed; Avbryt returns nothing '
      'and writes nothing', (tester) async {
    var harness = await _open(tester);
    await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
    await tester.pumpAndSettle();
    expect(harness.closed, isTrue);
    expect(harness.result, isNotNull);
    expect(harness.result!.merge.itemCount, 3);

    harness = await _open(tester);
    await tester.tap(find.byKey(ShoppingMergeSheet.cancelKey));
    await tester.pumpAndSettle();
    expect(harness.closed, isTrue);
    expect(harness.result, isNull);
  });

  for (final (mode, theme, paper, secondary, link) in [
    (
      'light',
      AppTheme.lightTheme,
      const Color(0xFFF5F4ED),
      const Color(0xFF5B6959),
      const Color(0xFF8A5212),
    ),
    (
      'dark',
      AppTheme.darkTheme,
      const Color(0xFF0E1812),
      const Color(0xFFA9B2A0),
      const Color(0xFFDCA968),
    ),
  ]) {
    testWidgets('figures on the sheet paper with text.secondary labels, '
        'Visa detaljer in text.link ($mode)', (tester) async {
      await _open(tester, theme: theme);

      final cell = tester.widget<ColoredBox>(
        find
            .ancestor(
              of: find.byKey(ShoppingMergeSheet.statKey('merged')),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(cell.color, paper);
      expect(cell.color, theme.bottomSheetTheme.backgroundColor);
      final figureLabel = tester.widget<Text>(find.text('slås samman'));
      expect(figureLabel.style!.color, secondary);
      final summary = tester.widget<Text>(
        find.byKey(ShoppingMergeSheet.summaryKey),
      );
      expect(summary.style!.color, secondary);
      final label = tester.widget<Text>(find.text('Visa detaljer'));
      expect(label.style!.color, link);
      expect(
        ModeColors.of(theme.brightness).textLink,
        link,
        reason: 'the literal pair above is text.link',
      );
    });
  }

  // BUT-2193, BUT-2219: Avbryt is whole at a large system text size instead of
  // ending in "…".
  testWidgets('Avbryt is whole instead of being cut at a large text size', (
    tester,
  ) async {
    await _open(tester);
    tester.view.physicalSize = const Size(640, 1400);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();

    final label = find.descendant(
      of: find.byKey(ShoppingMergeSheet.cancelKey),
      matching: find.text('Avbryt'),
    );
    final text = tester.widget<Text>(label);
    expect(text.overflow, isNull);
    expect(text.maxLines, isNull);
    expect(tester.takeException(), isNull);
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(paragraph.didExceedMaxLines, isFalse);
    // A word wider than the button scales down instead of breaking between
    // letters, so the one-word label stays on one line.
    expect(
      tester.getSize(label).height,
      lessThan(paragraph.preferredLineHeight * 1.5),
    );
  });

  testWidgets('no figure label word is split at text scale 2 on a 360 dp '
      'phone', (tester) async {
    await _open(tester);
    tester.view.physicalSize = const Size(720, 2400);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final label in ['slås samman', 'konverteras', 'finns hemma']) {
      final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
      for (final word in RegExp(r'\S+').allMatches(label)) {
        final lines = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: word.start, extentOffset: word.end),
            )
            .map((box) => box.top)
            .toSet();
        expect(lines, hasLength(1), reason: '"${word[0]}" is split');
      }
    }
  });

  testWidgets('fits a 320 dp phone with details open, without overflow', (
    tester,
  ) async {
    await _open(tester);
    tester.view.physicalSize = const Size(640, 1400);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ShoppingMergeSheet.detailsToggleKey));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(ShoppingMergeSheet.confirmKey), findsOneWidget);
  });

  testWidgets('says how many dishes were left out because their recipe is '
      'gone', (tester) async {
    await _open(tester, unresolvedRecipes: 2);

    expect(
      find.descendant(
        of: find.byKey(ShoppingMergeSheet.unresolvedRecipesKey),
        matching: find.text(
          '2 rätter kunde inte räknas med, eftersom receptet inte finns kvar.',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('no notice when every planned recipe was found', (tester) async {
    await _open(tester);

    expect(find.byKey(ShoppingMergeSheet.summaryKey), findsOneWidget);
    expect(find.byKey(ShoppingMergeSheet.unresolvedRecipesKey), findsNothing);
  });

  // Meny till lista B (Malin 2026-12-07): the user sees and picks the list.
  group('Lägg till i', () {
    UnifiedShoppingList list(String id, String name, {String? week}) =>
        UnifiedShoppingList(
          id: id,
          name: name,
          ownerId: 'u',
          ownerDisplayName: 'U',
          generatedForWeek: week,
        );
    final weekList = list('week', 'Inköpslista vecka 24', week: '2026-W24');
    final coop = list('coop', 'Coop');

    testWidgets('with only the week list the row is not there and the sheet '
        'returns the week list', (tester) async {
      final harness = await _open(
        tester,
        targets: MenuShoppingListTargets(
          weekList: weekList,
          newWeekListName: 'Inköpslista vecka 24',
        ),
      );

      expect(find.byKey(ShoppingMergeSheet.targetKey), findsNothing);
      expect(find.text('Lägg till i'), findsNothing);
      await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
      await tester.pumpAndSettle();
      expect(harness.result!.targetListId, isNull);
    });

    testWidgets('with another list the row names the week list, and the '
        'picked list is returned', (tester) async {
      final harness = await _open(
        tester,
        updatesList: true,
        targets: MenuShoppingListTargets(
          weekList: weekList,
          newWeekListName: 'Inköpslista vecka 24',
          others: [coop],
        ),
      );

      final row = find.byKey(ShoppingMergeSheet.targetKey);
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('Lägg till i')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Inköpslista vecka 24')),
        findsOneWidget,
      );
      expect(_hero('Uppdatera listan'), findsOneWidget);

      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(find.text('Välj lista'), findsOneWidget);
      await tester.tap(find.byKey(ShoppingMergeSheet.targetOptionKey('coop')));
      await tester.pumpAndSettle();

      expect(
        find.descendant(of: row, matching: find.text('Coop')),
        findsOneWidget,
      );
      // Another list only gets the rows added, so the sheet says so.
      expect(_hero('Lägg till 3 varor'), findsOneWidget);
      expect(find.byKey(ShoppingMergeSheet.updatesListKey), findsNothing);

      await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
      await tester.pumpAndSettle();
      expect(harness.result!.targetListId, 'coop');
      expect(harness.result!.merge.itemCount, 3);
    });

    testWidgets('fresh food for two ends of the week is two rows in the week '
        'list and one in another list (BUT-2545)', (tester) async {
      final dish = _recipe('gryta', [_ing(600, 'g', 'kycklingfilé')]);
      final harness = await _open(
        tester,
        source: MenuShoppingSource(
          week: _source.week,
          placements: [
            (recipe: dish, factor: 1),
            (recipe: dish, factor: 1),
          ],
          slots: const [
            (day: DayOfWeek.tue, meal: ShoppingOriginMeal.middag),
            (day: DayOfWeek.sun, meal: ShoppingOriginMeal.middag),
          ],
          recipeCount: 1,
        ),
        targets: MenuShoppingListTargets(
          weekList: weekList,
          newWeekListName: 'Inköpslista vecka 24',
          others: [coop],
        ),
      );
      expect(_hero('Lägg till 2 varor'), findsOneWidget);

      await tester.tap(find.byKey(ShoppingMergeSheet.targetKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ShoppingMergeSheet.targetOptionKey('coop')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
      await tester.pumpAndSettle();

      final line = harness.result!.merge.lines.single;
      expect((line.amount, line.unit, line.part), (1.2, 'kg', 1));
    });

    testWidgets('a missing week list shows as the list the merge creates, and '
        'picking it again returns the week list', (tester) async {
      final harness = await _open(
        tester,
        targets: MenuShoppingListTargets(
          weekList: null,
          newWeekListName: 'Inköpslista vecka 24',
          others: [coop],
        ),
      );

      final row = find.byKey(ShoppingMergeSheet.targetKey);
      expect(
        find.descendant(
          of: row,
          matching: find.text('Inköpslista vecka 24 (ny)'),
        ),
        findsOneWidget,
      );

      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ShoppingMergeSheet.targetOptionKey('coop')));
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ShoppingMergeSheet.targetOptionKey(null)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ShoppingMergeSheet.confirmKey));
      await tester.pumpAndSettle();
      expect(harness.result!.targetListId, isNull);
    });
  });
}
