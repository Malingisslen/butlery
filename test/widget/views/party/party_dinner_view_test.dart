/// BUT-2546: the party's page.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/views/party/party_dinner_view.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

class _Teen extends Mock implements HouseholdWeekViewModel {}

const _sat = DayOfWeek.sat;

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Future<PartyWeek> pump(
    WidgetTester tester,
    WeeklyMenuPlan plan, {
    HouseholdWeekViewModel? household,
    ThemeData? theme,
    double textScale = 1,
  }) async {
    final week = PartyWeek(plan);
    addTearDown(week.dispose);
    await week.load();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('sv'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: theme ?? AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: PartyDinnerView(
          vm: week.vm,
          day: _sat,
          household: household,
          householdSize: (_) => 3,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  testWidgets('shows the party with the guests counted', (tester) async {
    await pump(tester, saturdayParty());

    expect(find.text('Bjudning på lördag'), findsOneWidget);
    expect(find.text('varav 5 gäster'), findsOneWidget);
    expect(find.text('Soppa'), findsOneWidget);
    expect(find.text('Stek'), findsOneWidget);
    expect(find.text('Kaka'), findsOneWidget);
    expect(find.text('Välj'), findsOneWidget);
    expect(find.text('Läs alltid förpackningen.'), findsNothing);
  });

  testWidgets('every dish checked and free is said so', (tester) async {
    await pump(tester, saturdayParty(needs: nutFree));

    expect(find.text('Nötfri enligt ingredienslistorna'), findsOneWidget);
    expect(find.text('Läs alltid förpackningen.'), findsOneWidget);
    expect(find.text('Ej kontrollerat'), findsNothing);
  });

  for (final (starter, line) in [
    ('unknown', 'Ej kontrollerat'),
    ('not-in-the-library', 'Ej kontrollerat'),
    ('nut', 'Innehåller nötter'),
  ]) {
    testWidgets('a $starter dish is never said to be free', (tester) async {
      await pump(tester, saturdayParty(needs: nutFree, starter: starter));

      expect(find.text(line), findsOneWidget);
      expect(find.textContaining('enligt ingredienslistorna'), findsNothing);
      expect(find.text('Läs alltid förpackningen.'), findsOneWidget);
    });
  }

  group('the day\'s other food', () {
    WeeklyMenuPlan withDish(String recipeId, MealSlot slot) {
      final full = saturdayParty(needs: nutFree);
      return full.copyWith(
        entries: [
          ...full.entries,
          partyDish('e-other', _sat, slot: slot, recipeId: recipeId),
        ],
      );
    }

    for (final (slot, meal) in [
      (MealSlot.lunch, 'Lunch'),
      (MealSlot.ovrigt, 'Övrigt'),
    ]) {
      for (final (id, line) in [
        ('nut', 'Innehåller nötter'),
        ('unknown', 'Ej kontrollerat'),
      ]) {
        testWidgets('$meal with a $id dish has its row, and nothing is said to '
            'be free', (tester) async {
          await pump(tester, withDish(id, slot));

          final row = find.byKey(const ValueKey('party-dish-e-other'));
          expect(
            find.descendant(
              of: row,
              matching: find.textContaining(
                RegExp('^$meal\$', caseSensitive: false),
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(of: row, matching: find.text(line)),
            findsOneWidget,
          );
          expect(
            find.textContaining('enligt ingredienslistorna'),
            findsNothing,
          );
        });
      }

      testWidgets('$meal that suits the guests is not on the page', (
        tester,
      ) async {
        await pump(tester, withDish('safe', slot));

        expect(find.byKey(const ValueKey('party-dish-e-other')), findsNothing);
        expect(find.text('Nötfri enligt ingredienslistorna'), findsOneWidget);
      });
    }

    group('a box at the lunch', () {
      const row = ValueKey('party-box-lunch');
      WeeklyMenuPlan withBox(Lunchbox box) => saturdayParty(
        needs: nutFree,
      ).copyWith(lunchboxes: {(day: _sat, slot: MealSlot.lunch): box});
      Lunchbox of(String id) => Lunchbox(
        source: LunchboxSource.prepDay,
        recipeId: id,
        recipeTitle: id,
      );

      testWidgets('that is known to be free is not in the way of saying so', (
        tester,
      ) async {
        await pump(tester, withBox(of('safe')));

        expect(find.byKey(row), findsNothing);
        expect(find.text('Nötfri enligt ingredienslistorna'), findsOneWidget);
      });

      for (final (name, box, line) in [
        ('with nuts', of('nut'), 'Innehåller nötter'),
        ('nobody has checked', of('unknown'), 'Ej kontrollerat'),
        ('whose recipe is not here', of('gone'), 'Ej kontrollerat'),
        (
          'of an evening without a dinner',
          const Lunchbox(
            source: LunchboxSource.leftovers,
            fromDay: DayOfWeek.fri,
            portions: 2,
          ),
          'Ej kontrollerat',
        ),
      ]) {
        testWidgets('$name has its row, which a screen reader hears, and '
            'nothing is said to be free', (tester) async {
          final handle = tester.ensureSemantics();
          await pump(tester, withBox(box));

          expect(
            find.descendant(of: find.byKey(row), matching: find.text(line)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(row),
              matching: find.textContaining(
                RegExp('^Lunch · Matlåda\$', caseSensitive: false),
              ),
            ),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel(RegExp(line)), findsOneWidget);
          expect(
            find.textContaining('enligt ingredienslistorna'),
            findsNothing,
          );
          await tester.scrollUntilVisible(
            find.text('Läs alltid förpackningen.'),
            100,
          );
          handle.dispose();
        });
      }
    });

    testWidgets('without needs a lunch is nobody\'s business here', (
      tester,
    ) async {
      await pump(
        tester,
        withDish('nut', MealSlot.lunch).copyWith(parties: {_sat: const {}}),
      );

      expect(find.byKey(const ValueKey('party-dish-e-other')), findsNothing);
    });
  });

  testWidgets('the stepper saves the count', (tester) async {
    final week = await pump(tester, saturdayParty());

    await tester.tap(find.byKey(const ValueKey('party-more-eaters')));
    await tester.pumpAndSettle();

    expect(week.stored.eaterCountFor(_sat, MealSlot.middag), 9);
    expect(find.text('varav 6 gäster'), findsOneWidget);
  });

  testWidgets('a chosen need is saved when the sheet closes', (tester) async {
    final week = await pump(tester, saturdayParty());

    await tester.tap(find.byKey(const ValueKey('party-needs')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nötfri'));
    await tester.tap(find.text('Klar'));
    await tester.pumpAndSettle();

    expect(week.stored.needsOn(_sat), nutFree);
    expect(week.saves, 1);
  });

  testWidgets('removing the party keeps the main dish', (tester) async {
    final week = await pump(tester, saturdayParty());

    await tester.tap(find.byKey(const ValueKey('party-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ta bort bjudningen'));
    await tester.pumpAndSettle();

    expect(week.stored.isPartyOn(_sat), isFalse);
    expect(week.stored.entries.single.recipeId, 'roast');
  });

  testWidgets('a teen on the household week changes nothing', (tester) async {
    final teen = _Teen();
    when(() => teen.isTeen).thenReturn(true);
    when(() => teen.active).thenReturn(true);
    final week = await pump(
      tester,
      partyWeek(
        entries: saturdayParty().entries,
        parties: {_sat: const {}},
        householdId: 'h1',
      ),
      household: teen,
    );

    expect(find.byKey(const ValueKey('party-more')), findsNothing);
    expect(find.byKey(const ValueKey('party-add-side')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('party-more-eaters')));
    await tester.tap(
      find.byKey(const ValueKey('party-needs')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.text('Visa fler'), findsNothing);
    expect(week.saves, 0);
  });

  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('fits 320 dp at 200 % text, $name', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pump(
        tester,
        saturdayParty(needs: {'nötter', 'vegansk'}, starter: 'nut'),
        theme: theme,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);

      await tester.drag(find.byType(ListView), const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.drag(find.byType(ListView), const Offset(0, 2000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('party-needs')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
