/// The line under the week table names only the marks the week shows: the
/// new dot, the allergen warning and the "not everyone is home" mark each
/// follow their own flag.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/l10n/app_localizations_sv.dart';
import 'package:butlery/models/household_roster_member.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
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

final _sv = AppLocalizationsSv();

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeEntry());
    registerFallbackValue(DayOfWeek.mon);
    registerFallbackValue(MealSlot.lunch);
  });

  late _MockVm vm;

  setUp(() {
    vm = _MockVm();
    when(() => vm.tripOverlay).thenReturn(noTrips());
    when(() => vm.selectionMode).thenReturn(false);
    when(() => vm.isRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.isSelected(any())).thenReturn(false);
    when(() => vm.isAllergenUnsafe(any())).thenReturn(false);
    when(() => vm.isAllergenUnchecked(any())).thenReturn(false);
    when(() => vm.isFixedDayBroken(any())).thenReturn(false);
    when(() => vm.placementOrderOf(any())).thenReturn(null);
    when(() => vm.isLunchboxRecentlyPlaced(any())).thenReturn(false);
    when(() => vm.boxVerdict(any(), any())).thenReturn(LunchboxVerdict.safe);
    when(() => vm.boxTitle(any(), any())).thenReturn('Lasagne');
    when(() => vm.entryTitle(any())).thenAnswer(
      (i) => (i.positionalArguments.first as WeeklyMenuPlanEntry).recipeTitle,
    );
  });

  final roster = [
    HouseholdRosterMember.fromUser(userId: 'u1', displayName: 'Malin'),
    HouseholdRosterMember.fromUser(userId: 'g1', displayName: 'Mormor'),
  ];

  WeeklyMenuPlan plan({
    Map<DayOfWeek, Map<MealSlot, List<String>>>? presence,
    Map<BoxSlot, Lunchbox> lunchboxes = const {},
    Map<DayOfWeek, Map<MealSlot, int>> eaterCounts = const {},
    List<WeeklyMenuPlanEntry> extra = const [],
  }) => WeeklyMenuPlan(
    id: 'u1_2026-W16',
    userId: 'u1',
    weekStartDate: DateTime.utc(2026, 4, 13),
    entries: [
      WeeklyMenuPlanEntry.create(
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Köttbullar',
      ),
      ...extra,
    ],
    createdAt: DateTime.utc(2026, 4, 13),
    updatedAt: DateTime.utc(2026, 4, 13),
    presenceBySlot: presence ?? const {},
    lunchboxes: lunchboxes,
    eaterCounts: eaterCounts,
  );

  Future<void> pump(WidgetTester tester, WeeklyMenuPlan plan) async {
    await tester.pumpWidget(
      MaterialApp(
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
              onTapEmptySlot: (_, _) {},
              onTapRecipe: (_, {presentServings}) {},
              onTapOvrigt: (_) {},
              onTapLunchbox: (_, _) {},
              roster: roster,
              onTapPresence: (_, _) {},
            ),
          ),
        ),
      ),
    );
    // Premise for every case: the dish is on screen.
    expect(find.text('Köttbullar'), findsOneWidget);
  }

  testWidgets('a week with no marks has no legend', (tester) async {
    await pump(tester, plan());

    expect(find.byKey(CalendarLegend.legendKey), findsNothing);
  });

  testWidgets('a new dish adds "ny" and nothing else', (tester) async {
    when(() => vm.isRecentlyPlaced(any())).thenReturn(true);
    await pump(tester, plan());

    expect(find.text(_sv.weeklyMenuLegendNew), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendAllergen), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendPresence), findsNothing);
    expect(find.byKey(CalendarNewDot.dotKey), findsOneWidget);
  });

  testWidgets('an unsafe dish adds the allergen entry and nothing else', (
    tester,
  ) async {
    when(() => vm.isAllergenUnsafe(any())).thenReturn(true);
    await pump(tester, plan());

    expect(find.text(_sv.weeklyMenuLegendAllergen), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendNew), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendPresence), findsNothing);
  });

  testWidgets('a dish that breaks the fixed day shows its own mark, label '
      'and legend entry, not the household warning', (tester) async {
    final handle = tester.ensureSemantics();
    when(() => vm.isFixedDayBroken(any())).thenReturn(true);
    await pump(tester, plan());

    expect(find.byKey(CalendarFixedDayMark.markKey), findsWidgets);
    expect(find.byKey(CalendarAllergenMark.markKey), findsNothing);
    expect(find.byTooltip(_sv.menuFixedDayAllergenBroken), findsWidgets);
    expect(find.byTooltip(_sv.menuAllergenUnsafeAtMeal), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendFixedDay), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendAllergen), findsNothing);
    handle.dispose();
  });

  testWidgets('control: a dish that keeps the fixed day shows no such mark', (
    tester,
  ) async {
    await pump(tester, plan());

    expect(find.byKey(CalendarFixedDayMark.markKey), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendFixedDay), findsNothing);
  });

  testWidgets('a dish kept out only because an allergen is unchecked shows '
      'the unjudged mark and not the allergen warning', (tester) async {
    final handle = tester.ensureSemantics();
    when(() => vm.isAllergenUnchecked(any())).thenReturn(true);
    await pump(tester, plan());

    expect(find.byKey(CalendarUnjudgedMark.markKey), findsOneWidget);
    expect(find.byKey(CalendarAllergenMark.markKey), findsNothing);
    expect(find.bySemanticsLabel(_sv.menuAllergenUnsafeAtMeal), findsNothing);
    // The legend explains the mark.
    expect(find.text(_sv.lunchboxUnjudgedMark), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendAllergen), findsNothing);
    handle.dispose();
  });

  testWidgets('an Övrigt dish kept out only because an allergen is unchecked '
      'shows the unjudged mark in its own cell', (tester) async {
    final snack = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.ovrigt,
      recipeId: 'r2',
      recipeTitle: 'Nötmix',
    );
    when(() => vm.isAllergenUnchecked(snack.id)).thenReturn(true);
    await pump(tester, plan(extra: [snack]));

    expect(find.text('Nötmix'), findsOneWidget);
    expect(find.byKey(CalendarUnjudgedMark.markKey), findsOneWidget);
    expect(find.text(_sv.lunchboxUnjudgedMark), findsOneWidget);
  });

  testWidgets('an Övrigt dish that breaks the fixed day shows the mark in its '
      'own cell', (tester) async {
    final snack = WeeklyMenuPlanEntry.create(
      day: DayOfWeek.tue,
      slot: MealSlot.ovrigt,
      recipeId: 'r2',
      recipeTitle: 'Nötmix',
    );
    when(() => vm.isFixedDayBroken(snack.id)).thenReturn(true);
    await pump(tester, plan(extra: [snack]));

    expect(find.text('Nötmix'), findsOneWidget);
    expect(find.byKey(CalendarFixedDayMark.markKey), findsOneWidget);
  });

  testWidgets('a dish that contains the allergen shows the warning and not '
      'the unjudged mark', (tester) async {
    when(() => vm.isAllergenUnsafe(any())).thenReturn(true);
    await pump(tester, plan());

    expect(find.byKey(CalendarAllergenMark.markKey), findsOneWidget);
    expect(find.byKey(CalendarUnjudgedMark.markKey), findsNothing);
  });

  WeeklyMenuPlanEntry swapped({
    String? id = 'old-r',
    String? title = 'Gammal',
  }) => WeeklyMenuPlanEntry(
    id: 'e-swapped',
    day: DayOfWeek.tue,
    slot: MealSlot.ovrigt,
    recipeId: 'r3',
    recipeTitle: 'Nötmix',
    previousRecipeId: id,
    previousRecipeTitle: title,
  );

  testWidgets('a swapped dish adds the swap entry and nothing else', (
    tester,
  ) async {
    await pump(tester, plan(extra: [swapped()]));

    expect(find.byKey(CalendarSwappedMark.markKey), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendSwapped), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendNew), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendAllergen), findsNothing);
  });

  testWidgets('a dish that replaced none leaves the swap entry out, and so '
      'does one with a stored name but no id', (tester) async {
    await pump(tester, plan(extra: [swapped(id: null, title: 'Gammal')]));

    expect(find.byKey(CalendarSwappedMark.markKey), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendSwapped), findsNothing);
  });

  testWidgets('a meal with only some home says so in its cell, not in the '
      'legend', (tester) async {
    await pump(
      tester,
      plan(
        presence: {
          DayOfWeek.mon: {
            MealSlot.middag: ['g1'],
          },
        },
      ),
    );

    expect(find.text(_sv.weeklyMenuCellEaters(1)), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendPresence), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendNew), findsNothing);
    expect(find.text(_sv.weeklyMenuLegendAllergen), findsNothing);
  });

  testWidgets('a meal with a set number of eaters shows the number in its '
      'cell although nobody is marked away', (tester) async {
    await pump(
      tester,
      plan(
        eaterCounts: {
          DayOfWeek.mon: {MealSlot.middag: 5},
        },
      ),
    );

    expect(find.text(_sv.weeklyMenuCellEaters(5)), findsOneWidget);
    expect(find.text(_sv.weeklyMenuLegendPresence), findsNothing);
  });

  // BUT-2486 part 6: a box the suggested week placed is new like a dish is.
  group('a lunchbox the latest suggestion placed', () {
    const box = Lunchbox(
      source: LunchboxSource.suggestion,
      recipeId: 'r-box',
      recipeTitle: 'Lasagne',
      mealBoxId: 'box-1',
    );
    final boxes = {
      BoxSlots.lunch(DayOfWeek.wed): box,
      BoxSlots.lunch(DayOfWeek.thu): box,
    };

    testWidgets('is marked new on its own day, and the legend names "ny"', (
      tester,
    ) async {
      when(
        () => vm.isLunchboxRecentlyPlaced(DayOfWeek.wed),
      ).thenReturn(true);
      await pump(tester, plan(lunchboxes: boxes));

      expect(find.text(_sv.weeklyMenuLegendNew), findsOneWidget);
      expect(find.byKey(CalendarLunchboxMark.markKey), findsNWidgets(2));
      final dot = find.byKey(CalendarNewDot.dotKey);
      expect(dot, findsOneWidget);
      final cell = tester.widget<CalendarDishCell>(
        find.ancestor(of: dot, matching: find.byType(CalendarDishCell)),
      );
      expect(
        cell.semanticsLabel,
        _sv.a11yLunchboxOpen(DayOfWeek.wed.displayLabel),
      );
    });

    testWidgets('placed earlier is not marked and adds no "ny"', (
      tester,
    ) async {
      await pump(tester, plan(lunchboxes: boxes));

      expect(find.byKey(CalendarLunchboxMark.markKey), findsNWidgets(2));
      expect(find.byKey(CalendarNewDot.dotKey), findsNothing);
      expect(find.text(_sv.weeklyMenuLegendNew), findsNothing);
    });
  });
}
