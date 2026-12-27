/// BUT-2546: which dish a party gets when two dishes trade places: a party
/// without a main dish stays where it is, and a dish at another meal never
/// becomes one of the party's.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../test_support/party_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUsers extends Mock implements UserService {}

const _mon = DayOfWeek.mon;
const _fri = DayOfWeek.fri;
const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;
const _lunch = MealSlot.lunch;

/// Every dish as day/slot/id and its course, in a fixed order.
List<String> _dishes(WeeklyMenuPlan plan) => [
  for (final e in plan.entries)
    '${e.day.name}/${e.slot.name}/${e.id}/${e.course?.name ?? '-'}',
]..sort();

void main() {
  final service = WeeklyMenuPlanService(
    repository: _MockRepo(),
    userService: _MockUsers(),
  );
  final party = saturdayParty(needs: nutFree);

  WeeklyMenuPlan move(
    WeeklyMenuPlan plan,
    String id,
    DayOfWeek day, [
    MealSlot slot = _middag,
  ]) => service.moveEntry(plan: plan, entryId: id, toDay: day, toSlot: slot);

  test('another evening\'s dish becomes the main one of a party that has '
      'none, and the party stays', () {
    final week = service
        .removeEntry(plan: party, entryId: 'e-main')
        .copyWith(
          entries: [
            ...party.partyExtrasOn(_sat),
            partyDish('e-mon', _mon),
          ],
        );

    final moved = move(week, 'e-mon', _sat);

    expect(_dishes(moved), [
      'sat/middag/e-mon/-',
      'sat/ovrigt/e-dessert/dessert',
      'sat/ovrigt/e-starter/starter',
    ]);
    expect(moved.parties, {_sat: nutFree});
    expect(moved.eaterCountFor(_sat, _middag), 8);
    expect(moved.eaterCountFor(_mon, _middag), isNull);
  });

  test('onto a party without a main dish trades the two whole, so no need '
      'is lost', () {
    final both = party.copyWith(
      parties: {
        _sat: nutFree,
        _fri: {'gluten'},
      },
    );

    final moved = move(both, 'e-main', _fri);

    expect(moved.parties, {
      _fri: nutFree,
      _sat: {'gluten'},
    });
    expect(move(moved, 'e-main', _sat).parties, both.parties);
  });

  for (final day in [_sat, _fri]) {
    test('onto ${day.name}\'s lunch where a dish stands makes that one an '
        'ordinary övrigt dish, never the party\'s', () {
      final week = party.copyWith(
        entries: [
          ...party.entries,
          partyDish('e-lunch', day, slot: _lunch),
        ],
      );

      final moved = move(week, 'e-starter', day, _lunch);

      expect(_dishes(moved), [
        '${day.name}/lunch/e-starter/-',
        'sat/middag/e-main/-',
        'sat/ovrigt/e-dessert/dessert',
        'sat/ovrigt/e-lunch/-',
      ]);
      expect(moved.parties, {_sat: nutFree});
    });
  }

  test('a box from a day that is over does not send the party there, and '
      'Ångra still can', () {
    final week = party.withBox(
      (day: _fri, slot: _middag),
      const Lunchbox(
        source: LunchboxSource.suggestion,
        recipeId: 'nut',
        recipeTitle: 'nut',
      ),
    );
    const from = (day: _fri, slot: _middag);
    const to = (day: _sat, slot: _middag);
    // Saturday and Friday of the fixtures' week.
    withClock(Clock.fixed(DateTime(2099, 1, 10, 12)), () {
      expect(week.canMoveBox(from, to), isFalse);
      expect(move(week, 'e-main', _fri), same(week));
      expect(
        service.moveBox(plan: week, from: from, to: to, takingBack: true),
        isNot(same(week)),
      );
    });
    withClock(Clock.fixed(DateTime(2099, 1, 9, 12)), () {
      expect(week.canMoveBox(from, to), isTrue);
      expect(move(week, 'e-main', _fri).needsOn(_fri), nutFree);
    });
  });
}
