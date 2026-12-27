/// BUT-2546: a dish put on a party by drag, from the tray or by a move, Ångra
/// after it, and a dish whose recipe this phone cannot read.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_drag.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import 'package:butlery/widgets/menu/calendar/move_with_undo.dart';
import 'package:butlery/widgets/menu/calendar/overflow_actions.dart';
import 'package:butlery/widgets/menu/calendar/tray_place_sheet.dart';
import 'package:butlery/widgets/menu/week_list/week_meal_list.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/helpers/widget_test_app.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

const _mon = DayOfWeek.mon;
const _sat = DayOfWeek.sat;
const _sun = DayOfWeek.sun;
const _middag = MealSlot.middag;
const _lunch = MealSlot.lunch;

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  late BuildContext context;

  Future<PartyWeek> pump(
    WidgetTester tester,
    WeeklyMenuPlan plan, {
    Widget Function(BuildContext context, PartyWeek week)? child,
  }) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final week = PartyWeek(
      plan,
      safePool: () async => partyRecipes.values.toList(),
    );
    addTearDown(week.dispose);
    await week.load();
    await tester.pumpWidget(
      createLocalizedTestApp(
        child: ListenableBuilder(
          listenable: week.vm,
          builder: (_, _) => Builder(
            builder: (c) {
              context = c;
              return child?.call(c, week) ?? const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return week;
  }

  Future<void> move(
    WidgetTester tester,
    PartyWeek week,
    String entryId,
    DayOfWeek day,
    MealSlot slot,
  ) async {
    unawaited(
      moveDishWithUndo(
        context,
        week.vm,
        entry: week.vm.plan!.entries.firstWhere((e) => e.id == entryId),
        title: entryId,
        toDay: day,
        toSlot: slot,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  String? dinnerOn(PartyWeek week, DayOfWeek day) =>
      week.vm.plan!.entryAt(day, _middag)?.recipeId;

  List<String> coursesOn(PartyWeek week, DayOfWeek day) => [
    for (final e in week.vm.plan!.partyExtrasOn(day)) e.recipeId,
  ];

  /// A party whose main dish is not chosen yet.
  WeeklyMenuPlan noMain() {
    final full = saturdayParty(needs: nutFree);
    return full.copyWith(
      entries: [...full.entries.where((e) => e.course != null)],
    );
  }

  testWidgets('a tray dish the guests cannot eat is asked about before it '
      'goes on the party', (tester) async {
    final week = await pump(tester, noMain());
    await week.vm.trayForPlacingSelf({
      'Middag': [nutDish],
    });

    Future<void> pickFromTray() async {
      unawaited(
        showPlaceFromTray(context, vm: week.vm, day: _sat, slot: _middag),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(TrayPlaceSheet.dishKey('nut')));
      await tester.pumpAndSettle();
      expect(find.text('Lägg till ändå?'), findsOneWidget);
    }

    await pickFromTray();
    await tapText(tester, 'Avbryt');

    expect(dinnerOn(week, _sat), isNull);
    expect(week.vm.overflow.map((r) => r.id), ['nut']);
    expect(week.saves, 0);

    await pickFromTray();
    await tapText(tester, 'Lägg till ändå');

    expect(dinnerOn(week, _sat), 'nut');
    expect(week.vm.overflow, isEmpty);
    expect(week.vm.plan!.needsOn(_sat), nutFree);
  });

  testWidgets('a tray dish dragged onto the party is asked about, and Avbryt '
      'leaves the party as it was', (tester) async {
    final week = await pump(
      tester,
      saturdayParty(needs: nutFree),
      child: (c, w) => Column(
        children: [
          wrapAsDraggable(
            context: c,
            payload: OverflowPayload(nutDish),
            child: const SizedBox(height: 40, child: Text('chip')),
          ),
          wrapAsDropTarget(
            context: c,
            vm: w.vm,
            day: _sat,
            slot: _middag,
            child: const SizedBox(height: 80, child: Text('lördagens ruta')),
          ),
        ],
      ),
    );

    final drag = await tester.startGesture(tester.getCenter(find.text('chip')));
    await tester.pump(const Duration(milliseconds: 600));
    await drag.moveTo(tester.getCenter(find.text('lördagens ruta')));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();

    expect(find.text('Lägg till ändå?'), findsOneWidget);
    await tapText(tester, 'Avbryt');

    expect(dinnerOn(week, _sat), 'roast');
    expect(week.saves, 0);
  });

  testWidgets('Ångra after the party dinner went to a lunch brings back the '
      'party, its dishes and what the guests avoid', (tester) async {
    final week = await pump(tester, saturdayParty(needs: nutFree));

    await move(tester, week, 'e-main', _sun, _lunch);
    expect(week.vm.plan!.isPartyOn(_sat), isFalse);

    await tapText(tester, 'Ångra');

    expect(week.vm.plan!.needsOn(_sat), nutFree);
    expect(dinnerOn(week, _sat), 'roast');
    expect(coursesOn(week, _sat), ['soup', 'cake']);
    expect(week.vm.plan!.eaterCountFor(_sat, _middag), 8);
    expect(week.vm.plan!.entryAt(_sun, _lunch), isNull);
  });

  testWidgets('Ångra after another dish was let onto the party puts the '
      'party dinner back', (tester) async {
    final full = saturdayParty(needs: nutFree);
    final week = await pump(
      tester,
      full.copyWith(
        entries: [
          ...full.entries,
          partyDish('nut', _mon, slot: _lunch),
        ],
      ),
    );

    await move(tester, week, 'nut', _sat, _middag);
    await tapText(tester, 'Lägg till ändå');
    expect(dinnerOn(week, _sat), 'nut');

    await tapText(tester, 'Ångra');

    expect(dinnerOn(week, _sat), 'roast');
    expect(week.vm.plan!.entryAt(_mon, _lunch)?.recipeId, 'nut');
    expect(coursesOn(week, _sat), ['soup', 'cake']);
  });

  testWidgets('Ångra after the starter traded places with that day\'s lunch '
      'puts both back', (tester) async {
    final full = saturdayParty(needs: nutFree);
    final week = await pump(
      tester,
      full.copyWith(
        entries: [
          ...full.entries,
          partyDish('nut', _sat, slot: _lunch),
        ],
      ),
    );

    await move(tester, week, 'e-starter', _sat, _lunch);
    expect(week.vm.plan!.entryAt(_sat, _lunch)?.recipeId, 'soup');
    expect(coursesOn(week, _sat), ['cake']);

    await tapText(tester, 'Ångra');

    expect(week.vm.plan!.entryAt(_sat, _lunch)?.recipeId, 'nut');
    expect(coursesOn(week, _sat), ['soup', 'cake']);
    expect(dinnerOn(week, _sat), 'roast');
    expect(week.vm.plan!.needsOn(_sat), nutFree);
  });

  testWidgets('a party dish whose recipe cannot be read is never read as '
      'fine, also after it was moved there', (tester) async {
    final week = await pump(
      tester,
      partyWeek(
        entries: [partyDish('gone', _mon, slot: _lunch)],
        parties: {_sat: nutFree},
        counts: {_sat: 8},
      ),
      child: (c, w) => SingleChildScrollView(
        child: WeekMealList(
          vm: w.vm,
          plan: w.vm.plan!,
          partyEnabled: () => true,
          onTapEmptySlot: (_, _) {},
          onTapMeal: (_, _) {},
          onTapOvrigt: (_) {},
        ),
      ),
    );

    await move(tester, week, 'gone', _sat, _middag);

    expect(dinnerOn(week, _sat), 'gone');
    expect(find.text('En rätt är inte kontrollerad'), findsOneWidget);
  });

  testWidgets(
    'another evening\'s dish moved to a party without a main dish leaves the '
    'guests\' needs on the party evening',
    (tester) async {
      final plan = noMain();
      final week = await pump(
        tester,
        plan.copyWith(
          entries: [...plan.entries, partyDish('nut', _mon)],
        ),
      );

      await move(tester, week, 'nut', _sat, _middag);
      expect(find.text('Lägg till ändå?'), findsOneWidget);
      await tapText(tester, 'Lägg till ändå');

      expect(dinnerOn(week, _sat), 'nut');
      expect(week.vm.plan!.needsOn(_sat), nutFree);
      expect(week.vm.plan!.needsOn(_mon), isEmpty);
    },
  );

  testWidgets(
    'offline, a party broken up by a move can still be taken back',
    (tester) async {
      final week = await pump(tester, saturdayParty(needs: nutFree));
      week.serverAnswer = Completer<void>();

      await move(tester, week, 'e-main', _sun, _lunch);
      expect(week.vm.plan!.isPartyOn(_sat), isFalse);

      expect(find.text('Ångra'), findsOneWidget);

      await tapText(tester, 'Ångra');

      expect(week.vm.plan!.needsOn(_sat), nutFree);
      expect(dinnerOn(week, _sat), 'roast');
      expect(coursesOn(week, _sat), ['soup', 'cake']);
    },
  );

  testWidgets('a move the server refuses is rolled back, and Ångra then '
      'changes nothing', (tester) async {
    final week = await pump(tester, saturdayParty(needs: nutFree));
    final answer = week.serverAnswer = Completer<void>();

    await move(tester, week, 'e-main', _sun, _lunch);
    answer.completeError(StateError('refused'));
    await tester.pumpAndSettle();

    expect(week.vm.error, isNotNull);
    expect(week.vm.plan!.needsOn(_sat), nutFree);
    expect(dinnerOn(week, _sat), 'roast');

    final saves = week.saves;
    await tapText(tester, 'Ångra');

    expect(week.saves, saves);
    expect(week.vm.plan!.needsOn(_sat), nutFree);
    expect(coursesOn(week, _sat), ['soup', 'cake']);
  });

  testWidgets('another evening\'s dish the guests cannot eat is asked about '
      'before it goes on a party without a main dish, and Ångra takes it '
      'home alone', (tester) async {
    final plan = noMain();
    final week = await pump(
      tester,
      plan.copyWith(entries: [...plan.entries, partyDish('nut', _mon)]),
    );

    await move(tester, week, 'nut', _sat, _middag);
    expect(find.text('Lägg till ändå?'), findsOneWidget);
    await tapText(tester, 'Avbryt');
    expect(dinnerOn(week, _mon), 'nut');
    expect(week.saves, 0);

    await move(tester, week, 'nut', _sat, _middag);
    await tapText(tester, 'Lägg till ändå');
    expect(dinnerOn(week, _sat), 'nut');
    expect(coursesOn(week, _sat), ['soup', 'cake']);

    await tapText(tester, 'Ångra');
    expect(dinnerOn(week, _mon), 'nut');
    expect(dinnerOn(week, _sat), isNull);
    expect(week.vm.plan!.needsOn(_sat), nutFree);
    expect(week.vm.plan!.isPartyOn(_mon), isFalse);
    expect(coursesOn(week, _sat), ['soup', 'cake']);
  });

  Future<void> moveSelected(
    WidgetTester tester,
    PartyWeek week,
    List<String> ids,
    String target,
  ) async {
    ids.forEach(week.vm.toggleSelection);
    unawaited(moveSelectionWithResult(context, week.vm));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(target));
    await tapText(tester, target);
  }

  testWidgets('"Flytta" of several dishes asks before one the guests cannot '
      'eat goes on the party, also offline', (tester) async {
    final full = saturdayParty(needs: nutFree);
    final week = await pump(
      tester,
      full.copyWith(
        entries: [
          ...full.entries,
          partyDish('safe', _mon, slot: _lunch),
          partyDish('nut', _sun, slot: _lunch),
        ],
      ),
    );
    week.serverAnswer = Completer<void>();

    await moveSelected(tester, week, ['safe', 'nut'], 'Lör · middag');
    expect(find.text('Lägg till ändå?'), findsOneWidget);
    await tapText(tester, 'Avbryt');

    expect(dinnerOn(week, _sat), 'roast');
    expect(week.vm.selectedEntryIds, {'safe', 'nut'});
    expect(week.saves, 0);

    unawaited(moveSelectionWithResult(context, week.vm));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lör · middag'));
    await tapText(tester, 'Lör · middag');
    await tapText(tester, 'Lägg till ändå');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(week.saves, 1);
    expect(dinnerOn(week, _sat), 'nut');
    expect(week.vm.plan!.needsOn(_sat), nutFree);
    expect(coursesOn(week, _sat), ['soup', 'cake']);
  });

  testWidgets('"Flytta" asks nothing when no guest gets the dish', (
    tester,
  ) async {
    final full = saturdayParty(needs: nutFree);
    final week = await pump(
      tester,
      full.copyWith(entries: [...full.entries, partyDish('nut', _mon)]),
    );

    // The party goes with its own dinner, so the guests do not eat this one.
    await moveSelected(tester, week, ['nut'], 'Lör · middag');

    expect(find.text('Lägg till ändå?'), findsNothing);
    expect(dinnerOn(week, _sat), 'nut');
    expect(week.vm.plan!.needsOn(_sat), isEmpty);
    expect(dinnerOn(week, _mon), 'roast');
    expect(week.vm.plan!.needsOn(_mon), nutFree);
  });

  for (final asList in [false, true]) {
    testWidgets('"Jag placerar själv": a party without a main dish takes the '
        'picked tray dish, guests asked first '
        '(${asList ? 'list' : 'calendar'})', (tester) async {
      var opened = 0;
      void place(BuildContext c, PartyWeek w, DayOfWeek d, MealSlot s) =>
          unawaited(showPlaceFromTray(c, vm: w.vm, day: d, slot: s));
      final week = await pump(
        tester,
        noMain(),
        child: (c, w) => SingleChildScrollView(
          child: asList
              ? WeekMealList(
                  vm: w.vm,
                  plan: w.vm.plan!,
                  partyEnabled: () => true,
                  onTapEmptySlot: (d, s) => place(c, w, d, s),
                  onTapMeal: (_, _) => opened++,
                  onTapOvrigt: (_) {},
                )
              : CalendarWeekTable(
                  vm: w.vm,
                  plan: w.vm.plan!,
                  partyEnabled: () => true,
                  todayIndex: -1,
                  roster: const [],
                  isLit: w.vm.isPlaceSelfTarget,
                  onTapEmptySlot: (d, s) => place(c, w, d, s),
                  onTapMeal: (_, _) => opened++,
                  onTapRecipe: (_, {presentServings}) {},
                  onTapOvrigt: (_) {},
                  onTapPresence: (_, _) {},
                  onTapLunchbox: (_, _) {},
                ),
        ),
      );
      await week.vm.trayForPlacingSelf({
        'Middag': [nutDish],
      });
      await tester.pumpAndSettle();

      if (!asList) {
        final cell = find.widgetWithText(CalendarDishCell, 'Bjudning');
        expect(tester.widget<CalendarDishCell>(cell).selected, isTrue);
      }
      await tapText(tester, 'Bjudning');
      await tester.tap(find.byKey(TrayPlaceSheet.dishKey('nut')));
      await tester.pumpAndSettle();
      expect(find.text('Lägg till ändå?'), findsOneWidget);
      await tapText(tester, 'Lägg till ändå');

      expect(dinnerOn(week, _sat), 'nut');
      expect(opened, 0);
    });
  }

  testWidgets('a dish dragged in the list onto a party without a main dish is '
      'asked about too', (tester) async {
    final plan = noMain();
    final week = await pump(
      tester,
      plan.copyWith(entries: [...plan.entries, partyDish('nut', _mon)]),
      child: (c, w) => SingleChildScrollView(
        child: WeekMealList(
          vm: w.vm,
          plan: w.vm.plan!,
          partyEnabled: () => true,
          onTapEmptySlot: (_, _) {},
          onTapMeal: (_, _) {},
          onTapOvrigt: (_) {},
        ),
      ),
    );

    tester
        .widget<ReorderableListView>(find.byType(ReorderableListView))
        .onReorderItem!(_mon.index, _sat.index);
    await tester.pumpAndSettle();

    expect(find.text('Lägg till ändå?'), findsOneWidget);
    await tapText(tester, 'Avbryt');
    expect(dinnerOn(week, _mon), 'nut');
    expect(week.saves, 0);
  });
}
