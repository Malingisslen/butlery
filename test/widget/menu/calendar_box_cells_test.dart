/// The week table's second line and the lunchbox edge (meny-inkop step 5b):
/// how many eat a meal, what a lunchbox holds, and a coloured or grey edge
/// that tells a box from a dish.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/theme/app_theme.dart';
import 'package:butlery/viewmodels/menu/weekly_allergen_marks.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar/calendar_cells.dart';
import 'package:butlery/widgets/menu/calendar/calendar_markers.dart';
import 'package:butlery/widgets/menu/calendar/calendar_slot_cells.dart';
import '../../infrastructure/helpers/no_trips.dart';

class _MockVm extends Mock implements WeeklyMenuPlanViewModel {}

class _FakeEntry extends Fake implements WeeklyMenuPlanEntry {}

HouseholdRosterMember _member(String id) =>
    HouseholdRosterMember.fromUser(userId: id, displayName: id);

WeeklyMenuPlanEntry _dinner(DayOfWeek day, String title) =>
    WeeklyMenuPlanEntry.create(
      day: day,
      slot: MealSlot.middag,
      recipeId: 'r-$title',
      recipeTitle: title,
    );

WeeklyMenuPlan _plan({
  List<WeeklyMenuPlanEntry> entries = const [],
  Map<DayOfWeek, Lunchbox> boxes = const {},
}) => WeeklyMenuPlan(
  id: 'u1_2026-W16',
  userId: 'u1',
  weekStartDate: DateTime.utc(2026, 4, 13),
  entries: entries,
  lunchboxes: {
    for (final e in boxes.entries) BoxSlots.lunch(e.key): e.value,
  },
  createdAt: DateTime.utc(2026, 4, 13),
  updatedAt: DateTime.utc(2026, 4, 13),
);

Widget _table(
  WeeklyMenuPlanViewModel vm,
  WeeklyMenuPlan plan,
  List<HouseholdRosterMember> roster,
) => MaterialApp(
  locale: const Locale('sv'),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  theme: AppTheme.lightTheme,
  home: Scaffold(
    body: SingleChildScrollView(
      child: CalendarWeekTable(
        vm: vm,
        plan: plan,
        todayIndex: -1,
        roster: roster,
        onTapEmptySlot: (_, _) {},
        onTapRecipe: (_, {presentServings}) {},
        onTapOvrigt: (_) {},
        onTapLunchbox: (_, _) {},
        onTapPresence: (_, _) {},
      ),
    ),
  ),
);

/// The colour of the left edge of the cell that holds [text], or null.
Color? _edgeOf(WidgetTester tester, String text) {
  final cell = find.ancestor(
    of: find.text(text),
    matching: find.byType(CalendarDishCell),
  );
  return tester.widget<CalendarDishCell>(cell.first).edgeColor;
}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
  });

  late _MockVm vm;
  final household = [_member('u1'), _member('g1')];

  setUp(() {
    vm = _MockVm();
    when(() => vm.tripOverlay).thenReturn(noTrips());
    when(() => vm.selectionMode).thenReturn(false);
    when(() => vm.isRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.isLunchboxRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.isSelected(any())).thenReturn(false);
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.isFixedDayBroken(any())).thenReturn(false);
    when(() => vm.placementOrderOf(any())).thenReturn(null);
    when(() => vm.boxVerdict(any(), any())).thenReturn(null);
    when(() => vm.boxTitle(any(), any())).thenAnswer((_) => 'Lasagne');
    when(() => vm.entryTitle(any())).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).recipeTitle,
    );
  });

  testWidgets('a dish says how many eat, the whole household by default', (
    tester,
  ) async {
    await tester.pumpWidget(
      _table(vm, _plan(entries: [_dinner(DayOfWeek.mon, 'Soppa')]), household),
    );

    expect(find.text('2 äter'), findsOneWidget);
  });

  testWidgets('a solo account says nothing about eaters', (tester) async {
    await tester.pumpWidget(
      _table(vm, _plan(entries: [_dinner(DayOfWeek.mon, 'Soppa')]), [
        _member('u1'),
      ]),
    );

    expect(find.textContaining('äter'), findsNothing);
  });

  testWidgets('a box from the fridge has a grey edge and says where it is', (
    tester,
  ) async {
    final fridge = Lunchbox(
      source: LunchboxSource.leftovers,
      fromPreviousWeek: true,
      recipeTitle: 'Lasagne',
      portions: 2,
      mealBoxLocation: MealBoxLocation.fridge,
    );
    await tester.pumpWidget(
      _table(vm, _plan(boxes: {DayOfWeek.tue: fridge}), household),
    );

    expect(find.text('2 st, kylen'), findsOneWidget);
    expect(
      _edgeOf(tester, 'Lasagne'),
      Theme.of(
        tester.element(find.byType(CalendarWeekTable)),
      ).colorScheme.outline,
    );
  });

  testWidgets('leftovers name their middag day, and the middag shows the '
      'boxes it makes in the same colour', (tester) async {
    const leftovers = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
      portions: 2,
    );
    await tester.pumpWidget(
      _table(
        vm,
        _plan(
          entries: [_dinner(DayOfWeek.mon, 'Gryta')],
          boxes: {DayOfWeek.wed: leftovers},
        ),
        household,
      ),
    );

    expect(find.text('2 st, från mån'), findsOneWidget);
    expect(find.text('2 + 2 lådor'), findsOneWidget);
    final boxEdge = _edgeOf(tester, 'Lasagne');
    expect(boxEdge, isNotNull);
    expect(_edgeOf(tester, 'Gryta'), boxEdge);
  });

  testWidgets('a dish without boxes has no edge', (tester) async {
    await tester.pumpWidget(
      _table(vm, _plan(entries: [_dinner(DayOfWeek.mon, 'Soppa')]), household),
    );

    expect(_edgeOf(tester, 'Soppa'), isNull);
  });

  testWidgets('the legend explains the edge when a box is on screen', (
    tester,
  ) async {
    const box = Lunchbox(
      source: LunchboxSource.leftovers,
      fromPreviousWeek: true,
      recipeTitle: 'Lasagne',
    );
    when(() => vm.boxVerdict(any(), any())).thenReturn(LunchboxVerdict.safe);
    await tester.pumpWidget(
      _table(vm, _plan(boxes: {DayOfWeek.tue: box}), household),
    );

    expect(
      find.textContaining('Kant till vänster betyder matlåda'),
      findsOneWidget,
    );
    expect(find.byKey(CalendarLegend.legendKey), findsOneWidget);
  });

  testWidgets('a freezer box says the freezer and a single box says "1 låda"', (
    tester,
  ) async {
    const freezer = Lunchbox(
      source: LunchboxSource.leftovers,
      fromPreviousWeek: true,
      recipeTitle: 'Lasagne',
      portions: 3,
      mealBoxLocation: MealBoxLocation.freezer,
    );
    const one = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
    );
    await tester.pumpWidget(
      _table(
        vm,
        _plan(
          entries: [_dinner(DayOfWeek.mon, 'Gryta')],
          boxes: {DayOfWeek.tue: freezer, DayOfWeek.wed: one},
        ),
        household,
      ),
    );

    expect(find.text('3 st, frysen'), findsOneWidget);
    expect(find.text('2 + 1 låda'), findsOneWidget);
  });

  testWidgets('a solo account still sees the boxes a middag makes', (
    tester,
  ) async {
    const box = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
      portions: 2,
    );
    await tester.pumpWidget(
      _table(
        vm,
        _plan(
          entries: [_dinner(DayOfWeek.mon, 'Gryta')],
          boxes: {DayOfWeek.wed: box},
        ),
        [_member('u1')],
      ),
    );

    expect(find.text('2 lådor'), findsOneWidget);
  });

  testWidgets('two middagar that make boxes get two different colours', (
    tester,
  ) async {
    const fromMon = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
    );
    const fromTue = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.tue,
    );
    await tester.pumpWidget(
      _table(
        vm,
        _plan(
          entries: [
            _dinner(DayOfWeek.mon, 'Gryta'),
            _dinner(DayOfWeek.tue, 'Pasta'),
          ],
          boxes: {DayOfWeek.wed: fromMon, DayOfWeek.thu: fromTue},
        ),
        household,
      ),
    );

    final mon = _edgeOf(tester, 'Gryta');
    final tue = _edgeOf(tester, 'Pasta');
    expect(mon, isNotNull);
    expect(tue, isNotNull);
    expect(mon, isNot(tue));
  });

  testWidgets('a box from the fridge or freezer has the grey edge, a leftover '
      'box that follows its middag has a colour that is not grey', (
    tester,
  ) async {
    const freezer = Lunchbox(
      source: LunchboxSource.leftovers,
      fromPreviousWeek: true,
      recipeTitle: 'Lasagne',
      mealBoxLocation: MealBoxLocation.freezer,
    );
    const leftover = Lunchbox(
      source: LunchboxSource.leftovers,
      fromDay: DayOfWeek.mon,
    );
    await tester.pumpWidget(
      _table(
        vm,
        _plan(
          entries: [_dinner(DayOfWeek.mon, 'Gryta')],
          boxes: {DayOfWeek.tue: freezer, DayOfWeek.wed: leftover},
        ),
        household,
      ),
    );

    final outline = Theme.of(
      tester.element(find.byType(CalendarWeekTable)),
    ).colorScheme.outline;
    final cells = tester
        .widgetList<CalendarDishCell>(find.byType(CalendarDishCell))
        .where((c) => c.edgeColor != null)
        .map((c) => c.edgeColor!)
        .toList();

    expect(cells.where((c) => c == outline), hasLength(1));
    expect(cells.where((c) => c != outline), hasLength(2));
  });
}
