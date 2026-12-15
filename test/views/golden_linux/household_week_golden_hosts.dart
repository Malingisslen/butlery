/// Hosts for the household week's key screens: the calendar of a household
/// week with another member's change lines, and the dialog that says my
/// change did not come along.
///
/// The pieces are the widget tests' own (test/widget/menu/
/// household_week_harness.dart): the real week menu view models over a mocked
/// service. Stamps are cut from the clock the golden runs on, so "i dag"
/// reads the same on every run.
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:mocktail/mocktail.dart';
import 'package:provider/provider.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/household_week_merge.dart';
import 'package:butlery/services/menu/seen_changes_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/viewmodels/menu/household_week_viewmodel.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';
import 'package:butlery/widgets/menu/calendar_weekly_menu_widget.dart';
import 'package:butlery/widgets/menu/household_week_line.dart';
import 'package:butlery/widgets/menu/household_week_notices.dart';

import '../../widget/menu/household_week_harness.dart';
import '../design_states/state_host.dart';

/// What the calendar shows beside the plain dishes.
enum HouseholdGolden {
  /// Two dishes each saved on their own by Erik, so each carries its line.
  changedDish,

  /// Three dishes saved together by Erik: one line for the week.
  bulkChange,

  /// A merge of my save that lost a dish, so the dialog opens.
  lostDialog,
}

WeeklyMenuPlan _plan(HouseholdGolden kind) {
  final now = clock.now();
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final at = now.subtract(const Duration(hours: 1));
  ChangeStamp? erik(bool yes) => yes ? ChangeStamp(by: 'erik', at: at) : null;
  final bulk = kind == HouseholdGolden.bulkChange;
  final stamped = kind != HouseholdGolden.lostDialog;
  WeeklyMenuPlanEntry dish(
    String id,
    DayOfWeek day,
    String title, {
    MealSlot slot = MealSlot.middag,
    bool changed = false,
  }) => WeeklyMenuPlanEntry(
    id: id,
    day: day,
    slot: slot,
    recipeId: 'r-$id',
    recipeTitle: title,
    changed: changed && stamped ? erik(true) : null,
  );
  return WeeklyMenuPlan(
    id: 'hh1_golden',
    userId: 'hh1',
    weekStartDate: monday,
    entries: [
      dish('a', DayOfWeek.mon, 'Pannkakor', changed: true),
      dish('b', DayOfWeek.tue, 'Soppa', changed: bulk),
      dish('c', DayOfWeek.wed, 'Fiskgratäng', changed: bulk),
      dish('d', DayOfWeek.thu, 'Linsgryta'),
      dish('e', DayOfWeek.mon, 'Gröt', slot: MealSlot.lunch),
    ],
    createdAt: monday,
    updatedAt: monday,
    householdId: 'hh1',
  );
}

/// The household week's calendar (or list), signed in as `me`, who is an
/// adult unless [adult] is false.
StateHost householdWeekHost(
  HouseholdGolden kind, {
  bool adult = true,
  bool asList = false,
}) {
  late StreamController<HouseholdMerge> merges;
  return StateHost(
    build: (ctx) async {
      merges = StreamController<HouseholdMerge>.broadcast();
      final service = HouseholdWeekService();
      final recipes = MockRecipes();
      when(() => recipes.stateStream).thenAnswer((_) => const Stream.empty());
      when(() => recipes.getRecipeById(any())).thenReturn(null);
      final plan = _plan(kind);
      when(() => service.readWeek(any())).thenAnswer(
        (_) async => WeeklyMenuPlanRead(plan: plan, readFailed: false),
      );
      final vm = WeeklyMenuPlanViewModel(
        service: service,
        recipeService: recipes,
        shoppingListGenerator: MockShopping(),
      );
      final household = HouseholdWeekViewModel(
        loadRoster: () async => hhRoster,
        currentUserId: () => 'me',
        isAdult: () => adult,
        seen: SeenChangesStore(writeDelay: Duration.zero),
      );
      ctx.disposers
        ..add(vm.dispose)
        ..add(household.dispose)
        ..add(service.writes.close)
        ..add(merges.close);
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<WeeklyMenuPlanViewModel>.value(value: vm),
          ChangeNotifierProvider<HouseholdWeekViewModel?>.value(
            value: household,
          ),
        ],
        child: HouseholdWeekNotices(
          merges: merges.stream,
          changes: const Stream.empty(),
          me: () => 'me',
          roster: () => hhRoster,
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const HouseholdWeekLine(),
                  CalendarWeeklyMenuWidget(asList: asList),
                ],
              ),
            ),
          ),
        ),
      );
    },
    reach: (tester, ctx) async {
      await tester.pumpAndSettle();
      if (kind != HouseholdGolden.lostDialog) return;
      merges.add(
        HouseholdMerge(
          outcome: HouseholdMergeOutcome.lost,
          before: _plan(kind),
          after: _plan(kind),
          lost: [hhDish('x', DayOfWeek.fri, 'Tacos')],
        ),
      );
      await tester.pumpAndSettle();
    },
  );
}
