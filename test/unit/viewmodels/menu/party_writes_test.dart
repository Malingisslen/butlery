/// BUT-2546: the week view model's party writes.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_edits.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../test_support/base_unit_test.dart';
import '../../../test_support/party_fixtures.dart';
import '../../../test_support/party_week_harness.dart';

const _sat = DayOfWeek.sat;
const _sun = DayOfWeek.sun;
const _middag = MealSlot.middag;

void main() {
  setUpAll(() async {
    await BaseUnitTest.setupUnitWithProductionLocator();
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  Future<PartyWeek> loaded(WeeklyMenuPlan plan) async {
    final week = PartyWeek(plan);
    addTearDown(week.dispose);
    await week.load();
    return week;
  }

  WeeklyMenuPlan dinner({String? householdId}) => partyWeek(
    entries: [partyDish('e-main', _sat, recipeId: 'roast')],
    householdId: householdId,
  );

  for (final householdId in [null, 'h1']) {
    final whose = householdId == null ? 'own' : 'household';
    test('makes, fills and ends a party on the $whose week', () async {
      final week = await loaded(dinner(householdId: householdId));
      final vm = week.vm;

      expect(
        await vm.editParty(
          (p) => PartyEdits.make(p, day: _sat, count: 8),
        ),
        isTrue,
      );
      await vm.editParty(
        (p) => PartyEdits.withNeeds(p, day: _sat, needs: nutFree),
      );
      expect(
        await vm.addPartyDish(
          day: _sat,
          course: PartyCourse.starter,
          recipe: partyRecipes['soup']!,
        ),
        isTrue,
      );
      expect(vm.plan!.needsOn(_sat), nutFree);
      expect(vm.plan!.eaterCountFor(_sat, _middag), 8);
      expect(
        vm.plan!.partyExtrasOn(_sat).single.course,
        PartyCourse.starter,
      );

      final before = vm.plan!;
      await vm.editParty((p) => p.withoutParty(_sat));
      expect(vm.plan!.isPartyOn(_sat), isFalse);
      expect(vm.plan!.entryAt(_sat, _middag)!.recipeId, 'roast');
      expect(vm.plan!.entries, hasLength(1));
      expect(vm.plan!.eaterCountFor(_sat, _middag), 8);

      await vm.editParty(
        (p) => PartyEdits.restore(p, before: before, day: _sat),
      );
      expect(vm.plan!.partyExtrasOn(_sat).single.recipeId, 'soup');
      expect(vm.plan!.needsOn(_sat), nutFree);
      expect(week.stored.parties, contains(_sat));
    });
  }

  test('an edit that changes nothing saves nothing', () async {
    final week = await loaded(dinner());

    expect(await week.vm.editParty((p) => p.withoutParty(_sat)), isFalse);
    expect(week.saves, 0);
  });

  test('undoing a move off the middag brings the party back', () async {
    final week = await loaded(saturdayParty(needs: nutFree));
    final vm = week.vm;
    final before = vm.plan!;
    final main = before.entryAt(_sat, _middag)!;

    await vm.moveEntry(entryId: main.id, toDay: _sun, toSlot: MealSlot.lunch);
    expect(vm.plan!.isPartyOn(_sat), isFalse);

    expect(await vm.undoPartyMove(main, before: before, toDay: _sun), isTrue);

    expect(vm.plan!.needsOn(_sat), nutFree);
    expect(vm.plan!.entryAt(_sat, _middag)!.id, main.id);
    expect(
      vm.plan!.partyExtrasOn(_sat).map((e) => e.id),
      ['e-starter', 'e-dessert'],
    );
  });

  test('undoing a moved course makes it that course again', () async {
    final week = await loaded(saturdayParty());
    final vm = week.vm;
    final before = vm.plan!;
    final starter = before.partyExtrasOn(_sat).first;

    await vm.moveEntry(
      entryId: starter.id,
      toDay: _sun,
      toSlot: MealSlot.ovrigt,
    );
    expect(vm.plan!.partyExtrasOn(_sat), hasLength(1));

    await vm.undoPartyMove(starter, before: before, toDay: _sun);

    expect(vm.plan!.partyExtrasOn(_sat).first.course, PartyCourse.starter);
  });

  test('undoing another evening\'s dish given to a party without a main dish '
      'leaves the party where it was', () async {
    final full = saturdayParty(needs: nutFree);
    final week = await loaded(
      full.copyWith(
        entries: [
          ...full.entries.where((e) => e.course != null),
          partyDish('e-sun', _sun, recipeId: 'safe'),
        ],
      ),
    );
    final vm = week.vm;
    final before = vm.plan!;
    final dish = before.entryAt(_sun, _middag)!;

    void expectAsBefore() {
      expect(vm.plan!.entryAt(_sun, _middag)?.id, 'e-sun');
      expect(vm.plan!.entryAt(_sat, _middag), isNull);
      expect(vm.plan!.parties, before.parties);
      expect(vm.plan!.partyExtrasOn(_sat), hasLength(2));
      expect(vm.plan!.eaterCountFor(_sat, _middag), 8);
      expect(vm.plan!.eaterCountFor(_sun, _middag), isNull);
    }

    await vm.moveEntry(entryId: dish.id, toDay: _sat, toSlot: _middag);
    expect(vm.plan!.needsOn(_sat), nutFree);
    expect(vm.plan!.partyExtrasOn(_sat), hasLength(2));
    await vm.undoPartyMove(dish, before: before, toDay: _sat);
    expectAsBefore();

    // The move was refused and rolled back before Ångra was tapped.
    expect(
      await vm.undoPartyMove(dish, before: before, toDay: _sat),
      isFalse,
    );
    expectAsBefore();
  });

  for (final withMain in [true, false]) {
    test('undoing an övrigt dish moved onto the party keeps the party, '
        'main dish $withMain', () async {
      final full = saturdayParty(needs: nutFree);
      final week = await loaded(
        full.copyWith(
          entries: [
            ...full.entries.where((e) => withMain || e.course != null),
            partyDish('e-extra', _sat, slot: MealSlot.ovrigt, recipeId: 'safe'),
          ],
        ),
      );
      final vm = week.vm;
      final before = vm.plan!;
      final extra = before.entries.last;

      await vm.moveEntry(entryId: extra.id, toDay: _sat, toSlot: _middag);
      await vm.undoPartyMove(
        extra,
        before: before,
        toDay: _sat,
        tradedId: before.entryAt(_sat, _middag)?.id,
      );

      expect(vm.plan!.needsOn(_sat), nutFree);
      expect(
        vm.plan!.partyExtrasOn(_sat).map((e) => e.id),
        ['e-starter', 'e-dessert'],
      );
      expect(vm.plan!.entryAt(_sat, _middag)?.id, withMain ? 'e-main' : null);
      expect(
        vm.plan!.entriesAt(_sat, MealSlot.ovrigt).map((e) => e.id),
        contains('e-extra'),
      );
    });
  }
}
