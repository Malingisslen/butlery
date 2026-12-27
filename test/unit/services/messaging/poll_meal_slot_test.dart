/// V-296: a menu poll's winner goes to the first empty middag it may stand
/// at, a party's needs counted, and closing says when that moved it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/models/messaging/poll.dart';
import 'package:butlery/models/recipe_unified.dart';
import 'package:butlery/services/menu/party_needs_verdict.dart';
import 'package:butlery/services/messaging/poll_meal_slot.dart';

import '../../../test_support/party_fixtures.dart';

const _thu = DayOfWeek.thu;
const _fri = DayOfWeek.fri;
const _sat = DayOfWeek.sat;
const _sun = DayOfWeek.sun;

/// Thursday of the fixtures' week.
final _thursday = DateTime(2099, 1, 8, 18);
final _sunday = DateTime(2099, 1, 11, 9);

PollMealSlot? _place(WeeklyMenuPlan plan, Recipe winner, {DateTime? now}) =>
    pollMealSlot(
      now ?? _thursday,
      plan.isOccupied,
      allows: (day, slot) => PartyNeedsVerdict.allows(plan, winner, day, slot),
    );

WeeklyMenuPlan _week({
  List<DayOfWeek> dinners = const [],
  Set<DayOfWeek> parties = const {},
  Map<BoxSlot, Lunchbox> boxes = const {},
}) => partyWeek(
  entries: [for (final d in dinners) partyDish('e-${d.name}', d)],
  parties: {for (final d in parties) d: nutFree},
).copyWith(lunchboxes: boxes);

void main() {
  test('without a party it is the first empty middag from today', () {
    expect(_place(_week(dinners: [_thu]), nutDish), (
      day: _fri,
      slot: MealSlot.middag,
      moved: false,
    ));
  });

  test('without a party a full week gives today\'s övrigt, a box there or '
      'not', () {
    for (final boxes in [
      const <BoxSlot, Lunchbox>{},
      {
        (day: _thu, slot: MealSlot.ovrigt): const Lunchbox(
          source: LunchboxSource.prepDay,
          recipeId: 'safe',
        ),
      },
    ]) {
      expect(
        _place(_week(dinners: [_thu, _fri, _sat, _sun], boxes: boxes), nutDish),
        (day: _thu, slot: MealSlot.ovrigt, moved: false),
      );
    }
  });

  test('a dish known to be free is served at the party', () {
    expect(_place(_week(parties: {_thu}), safeDish), (
      day: _thu,
      slot: MealSlot.middag,
      moved: false,
    ));
  });

  for (final dish in [nutDish, unknownDish]) {
    test('the ${dish.id} dish passes over the party and says so', () {
      expect(_place(_week(parties: {_thu}), dish), (
        day: _fri,
        slot: MealSlot.middag,
        moved: true,
      ));
    });
  }

  test('with no empty middag it may stand at, övrigt on a day without a '
      'party', () {
    expect(
      _place(_week(dinners: [_fri, _sat, _sun], parties: {_thu}), nutDish),
      (day: _fri, slot: MealSlot.ovrigt, moved: true),
    );
  });

  test('a party all that is left of the week has no place for it', () {
    expect(_place(_week(parties: {_sun}), nutDish, now: _sunday), isNull);
    expect(_place(_week(parties: {_sun}), safeDish, now: _sunday)?.day, _sun);
  });

  test('a middag whose box is eaten at the party counts as the party\'s', () {
    final plan = _week(
      parties: {_sat},
      boxes: {
        BoxSlots.lunch(_sat): const Lunchbox(
          source: LunchboxSource.leftovers,
          fromDay: _thu,
        ),
      },
    );

    expect(_place(plan, nutDish)?.day, _fri);
    expect(_place(plan, safeDish)?.day, _thu);
  });

  test('closing says the day only when a party moved it, and only once it is '
      'saved', () async {
    var saves = 0;
    Future<void> save() async => saves++;

    await pollWinnerSave((
      day: _fri,
      slot: MealSlot.middag,
      moved: false,
    ), save)();
    expect(saves, 1);

    const moved = (day: _fri, slot: MealSlot.middag, moved: true);
    await expectLater(
      pollWinnerSave(moved, save)(),
      throwsA(
        isA<PollWinnerMovedException>().having((e) => e.day, 'day', _fri),
      ),
    );
    expect(saves, 2);
    await expectLater(
      pollWinnerSave(moved, () async => throw StateError('refused'))(),
      throwsStateError,
    );
  });
}
