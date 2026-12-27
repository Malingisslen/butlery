/// BUT-2546: what the week shows of a party, in the calendar and the list, and
/// that a dish not drawn on its own still warns.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/meal_actions.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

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
    WeeklyMenuPlan plan,
    Widget Function(PartyWeek week) child, {
    double textScale = 1,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(360, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(plan);
    addTearDown(week.dispose);
    await week.load();
    await tester.pumpWidget(
      createLocalizedTestApp(
        wrapInScrollView: true,
        child: Theme(
          data: theme ?? AppTheme.lightTheme,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: ListenableBuilder(
                listenable: week.vm,
                builder: (_, _) => child(week),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  Widget table(PartyWeek week, {bool on = true}) => CalendarWeekTable(
    vm: week.vm,
    plan: week.vm.plan!,
    todayIndex: -1,
    roster: const [],
    partyEnabled: () => on,
    onTapEmptySlot: (_, _) {},
    onTapRecipe: (_, {presentServings}) {},
    onTapOvrigt: (_) {},
    onTapPresence: (_, _) {},
    onTapMeal: (_, _) {},
    onTapLunchbox: (_, _) {},
  );

  Widget list(PartyWeek week, {bool on = true}) => WeekMealList(
    vm: week.vm,
    plan: week.vm.plan!,
    partyEnabled: () => on,
    onTapEmptySlot: (_, _) {},
    onTapMeal: (_, _) {},
    onTapOvrigt: (_) {},
  );

  testWidgets('the calendar draws the party in the middag cell and nothing in '
      'Övrigt', (tester) async {
    await pump(tester, saturdayParty(), table);

    expect(find.text('Stek'), findsOneWidget);
    expect(find.text('3 rätter'), findsOneWidget);
    expect(find.text('Bjudning · 3 rätter'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Bjudning · 3 rätter')),
      findsOneWidget,
    );
    expect(find.text('bjudning'), findsOneWidget);
    expect(find.textContaining('Soppa'), findsNothing);
    expect(find.byKey(CalendarAllergenMark.markKey), findsNothing);
  });

  testWidgets('with the switch off the dishes stay in Övrigt', (tester) async {
    await pump(tester, saturdayParty(), (w) => table(w, on: false));

    expect(find.textContaining('Soppa'), findsOneWidget);
    expect(find.text('bjudning'), findsNothing);
  });

  testWidgets('a starter the guests cannot eat marks the middag cell', (
    tester,
  ) async {
    await pump(tester, saturdayParty(needs: nutFree, starter: 'nut'), table);

    expect(find.byKey(CalendarAllergenMark.markKey), findsOneWidget);
    // The guests avoid it, and nobody at home does.
    expect(find.bySemanticsLabel(RegExp('någon hemma')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('En rätt passar inte alla')),
      findsOneWidget,
    );
  });

  testWidgets('without a main dish the mark does not blame someone at home '
      'either', (tester) async {
    final full = saturdayParty(needs: nutFree, starter: 'nut');
    await pump(
      tester,
      full.copyWith(entries: [...full.entries.where((e) => e.course != null)]),
      table,
    );

    expect(find.bySemanticsLabel(RegExp('någon hemma')), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('En rätt passar inte alla')),
      findsOneWidget,
    );
  });

  testWidgets('a starter nobody checked is marked as unchecked', (
    tester,
  ) async {
    await pump(
      tester,
      saturdayParty(needs: nutFree, starter: 'unknown'),
      table,
    );

    expect(find.byKey(CalendarUnjudgedMark.markKey), findsOneWidget);
    expect(find.byKey(CalendarAllergenMark.markKey), findsNothing);
  });

  testWidgets('without a main dish the cell still stands for the party', (
    tester,
  ) async {
    final full = saturdayParty();
    await pump(
      tester,
      full.copyWith(
        entries: [...full.entries.where((e) => e.course != null)],
      ),
      table,
    );

    expect(find.text('Bjudning'), findsOneWidget);
    expect(find.text('2 rätter'), findsOneWidget);
  });

  testWidgets('the list names the other dishes and how many eat', (
    tester,
  ) async {
    await pump(tester, saturdayParty(), list);

    expect(find.text('Bjudning · 8 äter'), findsOneWidget);
    expect(find.text('Förrätt: Soppa'), findsOneWidget);
    expect(find.text('Efterrätt: Kaka'), findsOneWidget);
    expect(find.text('En rätt passar inte alla'), findsNothing);
    expect(find.text('En rätt är inte kontrollerad'), findsNothing);
  });

  testWidgets('the list says Bjudning once when no main dish is chosen', (
    tester,
  ) async {
    final full = saturdayParty();
    await pump(
      tester,
      full.copyWith(
        entries: [...full.entries.where((e) => e.course != null)],
      ),
      list,
    );

    expect(find.text('Bjudning'), findsOneWidget);
    expect(find.text('8 äter'), findsOneWidget);
    expect(find.text('Bjudning · 8 äter'), findsNothing);
  });

  testWidgets('the list says when a dish does not fit', (tester) async {
    await pump(tester, saturdayParty(needs: nutFree, dessert: 'nut'), list);

    expect(find.text('En rätt passar inte alla'), findsOneWidget);
  });

  testWidgets('the list never reads an unchecked dish as fine', (tester) async {
    await pump(tester, saturdayParty(needs: nutFree, main: 'unknown'), list);

    expect(find.text('En rätt är inte kontrollerad'), findsOneWidget);
  });

  /// The party with a nut dish at that day's [slot].
  WeeklyMenuPlan withNutAt(MealSlot slot) {
    final full = saturdayParty(needs: nutFree);
    return full.copyWith(
      entries: [
        ...full.entries,
        partyDish('nut', DayOfWeek.sat, slot: slot),
      ],
    );
  }

  for (final slot in [MealSlot.lunch, MealSlot.ovrigt]) {
    testWidgets('a ${slot.name} the guests cannot eat marks its cell without '
        'blaming someone at home', (tester) async {
      await pump(tester, withNutAt(slot), table);

      expect(find.byKey(CalendarAllergenMark.markKey), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('någon hemma')), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('En rätt passar inte alla')),
        findsOneWidget,
      );
    });
  }

  testWidgets('the list\'s Lunch says what the dish contains', (tester) async {
    await pump(tester, withNutAt(MealSlot.lunch), list);
    await tester.tap(find.textContaining(RegExp('^Lunch')));
    await tester.pumpAndSettle();

    expect(find.text('Innehåller nötter'), findsOneWidget);
  });

  testWidgets('so does the dish\'s own sheet', (tester) async {
    late BuildContext context;
    final week = await pump(
      tester,
      withNutAt(MealSlot.lunch),
      (_) => Builder(
        builder: (c) {
          context = c;
          return const SizedBox.shrink();
        },
      ),
    );
    unawaited(
      showMealActions(
        context,
        vm: week.vm,
        day: DayOfWeek.sat,
        slot: MealSlot.lunch,
        openRecipe: (_) {},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Innehåller nötter'), findsOneWidget);
  });

  testWidgets('dragging an övrigt dish the guests cannot eat onto the party '
      'asks first, and Avbryt leaves it', (tester) async {
    final full = saturdayParty(needs: nutFree);
    final plan = full.copyWith(
      entries: [
        ...full.entries,
        partyDish(
          'e-nut',
          DayOfWeek.fri,
          slot: MealSlot.ovrigt,
          recipeId: 'nut',
        ),
      ],
    );
    late BuildContext context;
    final week = await pump(
      tester,
      plan,
      (w) => Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );

    final moving = moveDishWithUndo(
      context,
      week.vm,
      entry: week.vm.plan!.entries.last,
      title: 'nut',
      toDay: _sat,
      toSlot: MealSlot.middag,
    );
    await tester.pumpAndSettle();
    expect(find.text('Lägg till ändå?'), findsOneWidget);

    await tester.tap(find.text('Avbryt'));
    await tester.pumpAndSettle();
    await moving;

    expect(
      week.vm.plan!.entryAt(_sat, MealSlot.middag)!.recipeId,
      'roast',
    );
    expect(week.saves, 0);
  });

  for (final dark in [false, true]) {
    testWidgets('calendar and list hold at 200 % text, dark $dark', (
      tester,
    ) async {
      await pump(
        tester,
        saturdayParty(needs: nutFree, starter: 'nut'),
        (w) => Column(children: [table(w), list(w)]),
        textScale: 2,
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      );

      expect(tester.takeException(), isNull);
    });
  }
}
