/// Hem opens a party on a view model of its own (BUT-2546); what is written
/// there has to show on the week menu's.
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/viewmodels/menu/weekly_menu_plan_viewmodel.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Future<(PartyWeek, WeeklyMenuPlanViewModel, WeeklyMenuPlanViewModel)>
  twoScreens({String? householdId}) async {
    final week = PartyWeek(
      partyWeek(
        entries: [partyDish('e-main', _sat, recipeId: 'roast')],
        householdId: householdId,
      ),
    );
    addTearDown(week.dispose);
    await week.load();
    final hem = week.anotherScreen();
    addTearDown(hem.dispose);
    await hem.loadWeek(partyMonday);
    return (week, week.vm, hem);
  }

  Future<void> addStarter(WeeklyMenuPlanViewModel vm) => vm.addPartyDish(
    day: _sat,
    course: PartyCourse.starter,
    recipe: partyRecipes['soup']!,
  );

  Future<void> makeParty(WeeklyMenuPlanViewModel vm) async {
    await vm.editParty((p) => PartyEdits.make(p, day: _sat, count: 8));
    await pumpEventQueue();
  }

  test('every party write on one screen shows on the other', () async {
    final (week, menu, hem) = await twoScreens();

    await hem.editParty((p) => PartyEdits.make(p, day: _sat, count: 8));
    await pumpEventQueue();
    expect(menu.plan!.isPartyOn(_sat), isTrue);

    await addStarter(hem);
    await pumpEventQueue();
    expect(menu.plan!.partyExtrasOn(_sat).single.recipeId, 'soup');

    await hem.editParty(
      (p) => PartyEdits.withNeeds(p, day: _sat, needs: nutFree),
    );
    await hem.editParty((p) => PartyEdits.make(p, day: _sat, count: 6));
    await pumpEventQueue();
    expect(menu.plan!.needsOn(_sat), nutFree);
    expect(menu.plan!.eaterCountFor(_sat, _middag), 6);

    await hem.removeEntry(menu.plan!.partyExtrasOn(_sat).single.id);
    await pumpEventQueue();
    expect(menu.plan!.partyExtrasOn(_sat), isEmpty);

    await hem.editParty((p) => p.withoutParty(_sat));
    await pumpEventQueue();
    expect(menu.plan!.isPartyOn(_sat), isFalse);
    expect(menu.plan!.revId, week.stored.revId);
  });

  test('the next edit on the other screen builds on that write', () async {
    final (week, menu, hem) = await twoScreens();
    await hem.editParty((p) => PartyEdits.make(p, day: _sat, count: 8));
    await pumpEventQueue();
    final written = hem.plan!.revId;

    await addStarter(menu);
    await pumpEventQueue();

    expect(week.stored.baseRevId, written);
    expect(hem.plan!.partyExtrasOn(_sat), hasLength(1));
  });

  test('a write not yet answered shows on the other screen', () async {
    final (week, menu, hem) = await twoScreens();
    await makeParty(hem);
    week.serverAnswer = Completer<void>();

    unawaited(addStarter(hem));
    await pumpEventQueue();

    expect(menu.plan!.partyExtrasOn(_sat), hasLength(1));
  });

  test('a refused write is taken off the other screen again', () async {
    final (week, menu, hem) = await twoScreens();
    await makeParty(hem);
    final before = menu.plan!.revId;
    week.serverAnswer = Completer<void>();
    unawaited(addStarter(hem));
    await pumpEventQueue();

    week.serverAnswer!.completeError(StateError('refused'));
    await pumpEventQueue();

    expect(menu.plan!.revId, before);
    expect(menu.plan!.partyExtrasOn(_sat), isEmpty);
    expect(hem.plan!.partyExtrasOn(_sat), isEmpty);
  });

  test('the household week is left to its own listener', () async {
    final (week, menu, hem) = await twoScreens(householdId: 'hh');

    await makeParty(hem);

    expect(week.saves, 1);
    expect(menu.plan!.isPartyOn(_sat), isFalse);
  });

  test('a save built on another copy leaves an unanswered edit', () async {
    final (week, menu, _) = await twoScreens();
    await makeParty(menu);
    final older = menu.plan!.nextRevision();
    week.serverAnswer = Completer<void>();
    unawaited(addStarter(menu));
    await pumpEventQueue();

    unawaited(
      week.service.saveRevision(older.nextRevision(), previous: older),
    );
    await pumpEventQueue();

    expect(menu.plan!.partyExtrasOn(_sat).single.recipeId, 'soup');
  });

  test('a save of another week leaves the week shown', () async {
    final (week, menu, _) = await twoScreens();
    final next = WeeklyMenuPlan.empty(
      userId: 'u',
      date: partyMonday.add(const Duration(days: 7)),
    );
    // Neither week has been saved yet, so only the week id tells them apart.
    expect(next.revId, menu.plan!.revId);

    await week.service.saveRevision(next.nextRevision(), previous: next);
    await pumpEventQueue();

    expect(menu.plan!.weekStartDate, partyMonday);
  });

  test('a conflict is still told to the screen that saved', () async {
    final (week, menu, _) = await twoScreens();
    await makeParty(menu);
    final conflicts = <Object>[];
    final sub = menu.weekConflicts.listen(conflicts.add);
    addTearDown(sub.cancel);
    final theirs = week.stored.nextRevision();
    week.serverAnswer = Completer<void>();
    unawaited(addStarter(menu));
    await pumpEventQueue();

    week.serverAnswer!.completeError(WeekPlanConflictException(theirs));
    await pumpEventQueue();

    expect(conflicts, hasLength(1));
    expect(menu.plan!.revId, theirs.revId);
  });
}
