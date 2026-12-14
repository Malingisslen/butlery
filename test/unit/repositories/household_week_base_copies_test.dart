/// The household week revisions a save is compared against (BUT-2561): keyed
/// on week and `revId`, at most 20 per week, kept from the newest confirmed
/// revision or the oldest unconfirmed own save, and cleared when the account
/// or household changes.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/household_week_base_copies.dart';

const _alice = 'user-alice';

WeeklyMenuPlan _rev(
  String revId, {
  String householdId = 'hh1',
  DateTime? date,
  String? baseRevId,
}) {
  final empty = WeeklyMenuPlan.emptyHousehold(
    householdId: householdId,
    date: date ?? DateTime(2026, 2, 3),
  );
  return WeeklyMenuPlan(
    id: empty.id,
    userId: householdId,
    householdId: householdId,
    weekStartDate: empty.weekStartDate,
    entries: [
      WeeklyMenuPlanEntry(
        id: 'e-$revId',
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Soppa',
      ),
    ],
    createdAt: empty.createdAt,
    updatedAt: empty.updatedAt,
    revId: revId,
    baseRevId: baseRevId,
  );
}

void main() {
  late HouseholdWeekBaseCopies copies;
  final weekId = _rev('x').id;

  setUp(() => copies = HouseholdWeekBaseCopies());

  bool has(String revId, {String? week}) =>
      copies.lookup(_alice, week ?? weekId, revId) != null;

  test('a revision is found by week and revId, not by revId alone', () {
    copies.recordServer(_alice, _rev('r1'));
    final otherWeek = _rev('r1', date: DateTime(2026, 2, 10)).id;

    expect(copies.lookup(_alice, weekId, 'r1')!.revId, 'r1');
    expect(copies.lookup(_alice, otherWeek, 'r1'), isNull);
    expect(has('r2'), isFalse);
  });

  test('at most 20 per week: the oldest goes first', () {
    copies.recordServer(_alice, _rev('server'));
    for (var i = 1; i <= 25; i++) {
      copies.recordPending(_alice, _rev('p$i'));
    }

    expect(has('server'), isFalse);
    expect(has('p5'), isFalse);
    for (var i = 6; i <= 25; i++) {
      expect(has('p$i'), isTrue, reason: 'p$i');
    }
  });

  test('a confirmed revision makes every older one unneeded', () {
    copies.recordServer(_alice, _rev('r1'));
    copies.recordPending(_alice, _rev('p2'));
    copies.confirm(_alice, _rev('p2'));

    expect(has('r1'), isFalse);
    expect(has('p2'), isTrue);
  });

  test('everything from the oldest unconfirmed own save is kept, even past '
      'a newer server revision', () {
    copies.recordServer(_alice, _rev('r1'));
    copies.recordPending(_alice, _rev('p2'));
    copies.recordServer(_alice, _rev('r3'));

    expect(has('r1'), isFalse);
    expect(has('p2'), isTrue);
    expect(has('r3'), isTrue);
  });

  test('a save the server did not take is forgotten', () {
    copies.recordServer(_alice, _rev('r1'));
    copies.recordPending(_alice, _rev('p2'));
    copies.forget(_alice, _rev('p2'));

    expect(has('p2'), isFalse);
    expect(has('r1'), isTrue);
  });

  test('another account sees nothing, and recording for it clears the '
      'first account\'s copies', () {
    copies.recordServer(_alice, _rev('r1'));

    expect(copies.lookup('user-bob', weekId, 'r1'), isNull);
    copies.recordServer('user-bob', _rev('b1'));
    expect(copies.lookup('user-bob', weekId, 'r1'), isNull);
    expect(copies.lookup('user-bob', weekId, 'b1'), isNotNull);
  });

  test('another household clears the copies', () {
    copies.recordServer(_alice, _rev('r1'));
    copies.recordServer(_alice, _rev('h2', householdId: 'hh2'));

    expect(has('r1'), isFalse);
  });

  test('clear empties every week', () {
    copies.recordServer(_alice, _rev('r1'));
    copies.clear();
    expect(has('r1'), isFalse);
  });

  test('a revision without a revId is not recorded and changes nothing', () {
    copies.recordServer(_alice, _rev('r1'));
    copies.recordServer(
      _alice,
      WeeklyMenuPlan.emptyHousehold(householdId: 'hh2', date: DateTime(2026)),
    );
    expect(has('r1'), isTrue);
  });

  group('entriesBefore', () {
    test('a save naming no base is the week\'s creation: no dishes', () {
      expect(copies.entriesBefore(_alice, _rev('first')), isEmpty);
    });

    test('a save on a recorded revision gets its dishes', () {
      copies.recordServer(_alice, _rev('r1'));
      expect(
        copies.entriesBefore(_alice, _rev('r2', baseRevId: 'r1'))!.single.id,
        'e-r1',
      );
    });

    test('a save on a revision not here gets null', () {
      expect(copies.entriesBefore(_alice, _rev('r2', baseRevId: 'r1')), isNull);
    });
  });

  test('the least recently recorded week goes first past the week limit', () {
    final first = DateTime(2026, 2, 3);
    String weekAt(int i) =>
        _rev('r$i', date: first.add(Duration(days: 7 * i))).id;
    for (var i = 0; i <= HouseholdWeekBaseCopies.maxWeeks; i++) {
      copies.recordServer(
        _alice,
        _rev('r$i', date: first.add(Duration(days: 7 * i))),
      );
    }

    expect(has('r0', week: weekAt(0)), isFalse);
    expect(has('r1', week: weekAt(1)), isTrue);
    expect(
      has(
        'r${HouseholdWeekBaseCopies.maxWeeks}',
        week: weekAt(HouseholdWeekBaseCopies.maxWeeks),
      ),
      isTrue,
    );
  });
}
