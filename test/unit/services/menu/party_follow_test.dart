/// BUT-2546: what happens to a party when the week around it is edited: it
/// goes with its main dish, ends where it cannot follow, and Ångra brings it
/// back. No box or leftover evening takes its middag.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/week_template_entry.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/leftover_dinner_planner.dart';
import 'package:butlery/services/menu/leftover_lunch_planner.dart';
import 'package:butlery/services/menu/lunchbox_follow.dart';
import 'package:butlery/services/menu/next_week_service.dart';
import 'package:butlery/services/menu/party_edits.dart';
import 'package:butlery/services/menu/pick_new_dinner_day.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/viewmodels/menu/household_put_back.dart';

import '../../../test_support/party_fixtures.dart';
import 'leftover_dinner_fixtures.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockUsers extends Mock implements UserService {}

const _mon = DayOfWeek.mon;
const _fri = DayOfWeek.fri;
const _sat = DayOfWeek.sat;
const _sun = DayOfWeek.sun;
const _middag = MealSlot.middag;
const _lunch = MealSlot.lunch;
const _ovrigt = MealSlot.ovrigt;

/// Every dish as day/slot/id and its course, in a fixed order.
List<String> _dishes(WeeklyMenuPlan plan) => [
  for (final e in plan.entries)
    '${e.day.name}/${e.slot.name}/${e.id}/${e.course?.name ?? '-'}',
]..sort();

const _box = Lunchbox(source: LunchboxSource.leftovers, fromDay: _mon);
const _evening = Lunchbox(
  source: LunchboxSource.leftovers,
  fromDay: _mon,
  portions: 2,
  dinner: LeftoverDinner.asked,
);

void main() {
  late WeeklyMenuPlanService service;
  final party = saturdayParty(needs: nutFree);
  final atSaturday = [
    'sat/middag/e-main/-',
    'sat/ovrigt/e-dessert/dessert',
    'sat/ovrigt/e-starter/starter',
  ];

  setUp(() {
    service = WeeklyMenuPlanService(
      repository: _MockRepo(),
      userService: _MockUsers(),
    );
  });

  WeeklyMenuPlan move(
    WeeklyMenuPlan plan,
    String id,
    DayOfWeek day, [
    MealSlot slot = _middag,
  ]) => service.moveEntry(plan: plan, entryId: id, toDay: day, toSlot: slot);

  group('moving the main dish', () {
    test('to another middag takes the whole party, its count and needs', () {
      final moved = move(party, 'e-main', _fri);

      expect(_dishes(moved), [
        'fri/middag/e-main/-',
        'fri/ovrigt/e-dessert/dessert',
        'fri/ovrigt/e-starter/starter',
      ]);
      expect(moved.parties, {_fri: nutFree});
      expect(moved.eaterCountFor(_fri, _middag), 8);
      expect(moved.eaterCountFor(_sat, _middag), isNull);
    });

    test('onto another party trades the two whole', () {
      final both = partyWeek(
        entries: [
          ...party.entries,
          partyDish('e-fri', _fri),
          partyDish('e-fri-side', _fri, course: PartyCourse.side),
        ],
        parties: {
          _sat: nutFree,
          _fri: {'gluten'},
        },
        counts: {_sat: 8, _fri: 5},
      );

      final moved = move(both, 'e-main', _fri);

      expect(_dishes(moved), [
        'fri/middag/e-main/-',
        'fri/ovrigt/e-dessert/dessert',
        'fri/ovrigt/e-starter/starter',
        'sat/middag/e-fri/-',
        'sat/ovrigt/e-fri-side/side',
      ]);
      expect(moved.parties, {
        _fri: nutFree,
        _sat: {'gluten'},
      });
      expect(moved.eaterCountFor(_fri, _middag), 8);
      expect(moved.eaterCountFor(_sat, _middag), 5);
    });

    test('an ordinary middag dropped on the party takes the party the other '
        'way', () {
      final week = party.copyWith(
        entries: [...party.entries, partyDish('e-mon', _mon)],
      );

      final moved = move(week, 'e-mon', _sat);

      expect(moved.parties, {_mon: nutFree});
      expect(moved.entryAt(_mon, _middag)?.id, 'e-main');
      expect(moved.partyExtrasOn(_mon), hasLength(2));
      expect(moved.entryAt(_sat, _middag)?.id, 'e-mon');
      expect(moved.eaterCountFor(_mon, _middag), 8);
    });

    for (final slot in [_lunch, _ovrigt]) {
      test('to ${slot.name} ends the party: the other dishes go, the count '
          'stays, and restore brings it back', () {
        final moved = move(party, 'e-main', _sat, slot);

        expect(_dishes(moved), ['sat/${slot.name}/e-main/-']);
        expect(moved.parties, isEmpty);
        expect(moved.parties, isNotNull);
        expect(moved.eaterCountFor(_sat, _middag), 8);
      });
    }

    test('Ångra after the party ended brings dishes, needs and count back', () {
      final ended = party.withoutParty(_sat);

      final back = PartyEdits.restore(ended, before: party, day: _sat);

      expect(_dishes(back), atSaturday);
      expect(back.parties, {_sat: nutFree});
      expect(back.eaterCountFor(_sat, _middag), 8);
    });

    test('Ångra is refused when the day is a party again, or a box', () {
      final again = PartyEdits.make(
        party.withoutParty(_sat),
        day: _sat,
        count: 3,
      );
      expect(
        identical(
          PartyEdits.restore(again, before: party, day: _sat),
          again,
        ),
        isTrue,
      );

      final boxed = party
          .withoutParty(_sat)
          .copyWith(lunchboxes: {middagAt(_sat): _evening});
      expect(
        identical(
          PartyEdits.restore(boxed, before: party, day: _sat),
          boxed,
        ),
        isTrue,
      );
    });
  });

  group('moving another of the party\'s dishes', () {
    test('to another evening makes it an ordinary övrigt dish', () {
      final moved = move(party, 'e-starter', _fri, _ovrigt);

      expect(
        _dishes(moved),
        containsAll(['fri/ovrigt/e-starter/-', 'sat/middag/e-main/-']),
      );
      expect(moved.parties, {_sat: nutFree});
    });

    test('onto its own middag makes it the main dish and the old main takes '
        'its part', () {
      final moved = move(party, 'e-starter', _sat);

      expect(_dishes(moved), [
        'sat/middag/e-starter/-',
        'sat/ovrigt/e-dessert/dessert',
        'sat/ovrigt/e-main/starter',
      ]);
    });
  });

  group('removing', () {
    test('the main dish leaves the party, empty at its middag', () {
      final removed = service.removeEntry(plan: party, entryId: 'e-main');

      expect(removed.parties, {_sat: nutFree});
      expect(removed.partyExtrasOn(_sat), hasLength(2));
      expect(removed.entryAt(_sat, _middag), isNull);
    });

    test('a removed party dish returns to its part; when the part is taken it '
        'returns as an ordinary dish', () {
      final starter = party.entries.firstWhere((e) => e.id == 'e-starter');
      final removed = service.removeEntry(plan: party, entryId: 'e-starter');

      final back = service.restoreEntry(plan: removed, entry: starter);
      expect(_dishes(back), atSaturday);

      final replaced = PartyEdits.addCourse(
        removed,
        day: _sat,
        course: PartyCourse.starter,
        dish: partyDish('e-new', _sat),
      );
      final second = service.restoreEntry(plan: replaced, entry: starter);
      expect(_dishes(second), contains('sat/ovrigt/e-starter/-'));

      final ended = service.restoreEntry(
        plan: removed.withoutParty(_sat),
        entry: starter,
      );
      expect(_dishes(ended), contains('sat/ovrigt/e-starter/-'));
    });

    test('"Byt rätt" keeps the part', () {
      final swapped = service.replaceEntryRecipe(
        plan: party,
        entryId: 'e-starter',
        recipeId: 'safe',
        recipeTitle: 'safe',
      );

      expect(_dishes(swapped), atSaturday);
      expect(
        swapped.entries.firstWhere((e) => e.id == 'e-starter').recipeId,
        'safe',
      );
    });
  });

  group('clearing the day or the week', () {
    test('Rensa takes the party, also one with no dish, and Ångra brings it '
        'back', () {
      final cleared = service.clearWeek(party);
      expect(cleared.entries, isEmpty);
      expect(cleared.parties, isEmpty);
      expect(cleared.parties, isNotNull);

      final back = service.restoreWeek(
        cleared,
        party.entries,
        parties: party.parties,
      );
      expect(_dishes(back), atSaturday);
      expect(back.parties, {_sat: nutFree});

      final bare = partyWeek(parties: {_sat: nutFree});
      expect(service.clearWeek(bare).parties, isEmpty);
    });

    test('a household Ångra keeps a need added since, beside the cleared '
        'ones', () {
      final cleared = service.clearWeek(party);
      final since = cleared.copyWith(
        parties: {
          _sat: {'gluten'},
        },
      );

      final back = HouseholdPutBack.restoreOnTop(
        since,
        party.entries,
        parties: party.parties,
      )!;

      expect(back.parties, {
        _sat: {'gluten', 'nötter'},
      });
      expect(_dishes(back), atSaturday);
    });

    test('a new suggestion keeps the parties of days already cooked and drops '
        'the rest', () {
      final week = party.copyWith(
        parties: {_mon: nutFree, _sat: nutFree},
      );

      withClock(Clock.fixed(DateTime(2099, 1, 7, 12)), () {
        expect(week.withoutEntriesFromToday(clock.now()).parties!.keys, [
          _mon,
        ]);
        expect(
          week.withoutEntriesFromToday(DateTime(2099, 2, 1)).parties,
          isEmpty,
        );
      });
    });
  });

  group('boxes and leftover evenings', () {
    test('no box may be put on the party\'s middag', () {
      final put = party.withBox(middagAt(_sat), _evening);

      expect(identical(put, party), isTrue);
      expect(
        party.withBox((day: _sat, slot: _lunch), _box).lunchboxes,
        hasLength(1),
      );
    });

    test('a box from another place may not move onto it, and a box between two '
        'middagar takes the party with its dish', () {
      final withLunch = party.copyWith(
        lunchboxes: {(day: _fri, slot: _lunch): _box},
      );
      final refused = withLunch.withBoxMoved(
        (day: _fri, slot: _lunch),
        middagAt(_sat),
      );
      expect(identical(refused, withLunch), isTrue);

      final withEvening = party.copyWith(
        lunchboxes: {middagAt(_fri): _evening},
      );
      final traded = withEvening.withBoxMoved(middagAt(_fri), middagAt(_sat));
      expect(traded.parties, {_fri: nutFree});
      expect(traded.entryAt(_fri, _middag)?.id, 'e-main');
      expect(traded.lunchboxes.keys, [middagAt(_sat)]);

      final noMain = withEvening.copyWith(
        entries: withEvening.partyExtrasOn(_sat),
      );
      expect(noMain.canMoveBox(middagAt(_fri), middagAt(_sat)), isFalse);
    });

    test('a box taken out before is not put back under a party', () {
      final empty = partyWeek(parties: {_sat: nutFree});

      WeeklyMenuPlan restore(WeeklyMenuPlan week) => LunchboxFollow.restore(
        week,
        fromDay: _mon,
        boxes: {middagAt(_sat): _evening},
      );

      expect(restore(partyWeek()).lunchboxes, hasLength(1));
      expect(restore(empty).lunchboxes, isEmpty);
    });

    test('a party is neither cooked for leftovers nor turned into them', () {
      final recipes = {
        for (final id in ['gryta', 'soppa'])
          id: leftoverRecipe(id, 'Gryta $id'),
      };
      Map<DayOfWeek, Lunchbox> planned(WeekParties? parties) =>
          LeftoverDinnerPlanner.plan(
            week: leftoverWeek(middagar: {_mon: 'gryta'}).copyWith(
              parties: parties,
            ),
            cooked: {_mon},
            open: {DayOfWeek.wed},
            rules: leftoverRules(recipes, householdSize: 2),
          );

      expect(planned(null).keys, [DayOfWeek.wed]);
      expect(planned({_mon: const {}}), isEmpty);
      expect(planned({DayOfWeek.wed: const {}}), isEmpty);
    });

    test('the lunch planner does not move a party\'s middag', () {
      final week = partyWeek(
        entries: [
          partyDish('a', _mon, recipeId: 'tacos'),
          partyDish('b', DayOfWeek.tue, recipeId: 'pizza'),
          partyDish('c', _sat, recipeId: 'gryta'),
        ],
      );
      WeeklyMenuPlan prefer(WeeklyMenuPlan w) =>
          LeftoverLunchPlanner.preferSuitableMiddags(
            week: w,
            days: {DayOfWeek.wed},
            today: DateTime(2099, 1, 4),
            movableIds: {'a', 'b', 'c'},
            suitsLunchbox: (id) => id == 'gryta',
            canMoveTo: (_, _) => true,
          );

      expect(prefer(week).entryAt(_sat, _middag)?.id, isNot('c'));
      final held = week.copyWith(parties: {_sat: const {}});
      expect(prefer(held).entryAt(_sat, _middag)?.id, 'c');
    });

    test('a dinner moved away for tonight never lands on a party', () {
      final picked = pickNewDinnerDay(
        plan: partyWeek(parties: {_sat: const {}}),
        today: _fri,
        fixedDays: const {},
        recipeFor: (_) => null,
      );

      expect(picked?.day, _sun);
    });

    for (final (tonight, needs, day) in [
      ('nut', nutFree, _sun),
      ('unknown', nutFree, _sun),
      ('unread', nutFree, _sun),
      ('safe', nutFree, _fri),
      ('nut', const <String>{}, _fri),
    ]) {
      test('$tonight moved away lands on $day when an empty Friday\'s box is '
          'eaten at a party that needs $needs', () {
        final picked = pickNewDinnerDay(
          plan:
              partyWeek(
                entries: [partyDish('e', DayOfWeek.thu, recipeId: tonight)],
                parties: {_sat: needs},
              ).copyWith(
                lunchboxes: {
                  (day: _sat, slot: _lunch): const Lunchbox(
                    source: LunchboxSource.leftovers,
                    fromDay: _fri,
                  ),
                },
              ),
          today: DayOfWeek.thu,
          fixedDays: const {},
          recipeFor: (id) => {
            for (final r in [nutDish, unknownDish, safeDish]) r.id: r,
          }[id],
        );

        expect(picked?.day, day);
      });
    }
  });

  test('removing a party keeps the main dish and the count', () {
    final ended = party.withoutParty(_sat);

    expect(ended.entries.map((e) => e.id), ['e-main']);
    expect(ended.eaterCountFor(_sat, _middag), 8);
    expect(ended.parties, isNotNull);
    expect(ended.parties, isEmpty);
  });

  group('what does not come along', () {
    test('a template keeps the main dish only', () {
      final entries = WeekTemplateEntry.fromPlan(party);

      expect(entries.map((e) => e.recipeId), ['roast']);
    });

    test('"Ta med nästa vecka" is offered for the main dish only', () {
      final next = NextWeekService(
        currentUserId: () => 'u',
        isAdult: () => true,
        householdIdFor: (_) async => null,
        wishes: () => throw StateError('not read'),
        recipes: () => throw StateError('not read'),
        sharedRecipesFor: (_) async => const [],
      );
      // A household's week, where the owner alone decides, with no read.
      final week = partyWeek(
        householdId: 'hh',
        entries: [
          for (final e in party.entries)
            WeeklyMenuPlanEntry(
              id: e.id,
              day: e.day,
              slot: e.slot,
              recipeId: e.recipeId,
              recipeTitle: e.recipeTitle,
              recipeOwnerId: 'u',
              course: e.course,
            ),
        ],
        parties: party.parties,
      );
      final byId = {for (final e in week.entries) e.id: e};

      expect(next.canMarkEntry(week, byId['e-main']!), isTrue);
      expect(next.canMarkEntry(week, byId['e-starter']!), isFalse);
    });
  });
}
