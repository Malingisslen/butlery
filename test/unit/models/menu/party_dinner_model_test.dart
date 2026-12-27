/// BUT-2546: a party's dishes and limits, how a week stores its parties, and
/// that no way of copying the week drops them.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/party_edits.dart';

import '../../../test_support/party_fixtures.dart';

const _sat = DayOfWeek.sat;
const _middag = MealSlot.middag;

WeeklyMenuPlan _read(Map<String, dynamic> extra) {
  final data = partyWeek(entries: const []).toFirestore()..addAll(extra);
  return WeeklyMenuPlan.fromMap('u_2099-W02', data);
}

WeeklyMenuPlan _roundTrip(WeeklyMenuPlan plan) =>
    WeeklyMenuPlan.fromMap(plan.id, plan.toFirestore());

WeeklyMenuPlan _add(WeeklyMenuPlan plan, PartyCourse course, String id) =>
    PartyEdits.addCourse(
      plan,
      day: _sat,
      course: course,
      dish: partyDish(id, DayOfWeek.mon),
    );

void main() {
  group('what is written', () {
    test('a week that never had a party writes neither field', () {
      final data = partyWeek().toFirestore();

      expect(data.containsKey('parties'), isFalse);
      expect(data.containsKey('partyNeeds'), isFalse);
    });

    test('a week that had one keeps saying so, with no needs field', () {
      final data = partyWeek(parties: const {}).toFirestore();

      expect(data['parties'], '');
      expect(data.containsKey('partyNeeds'), isFalse);
    });

    test('days and needs are written in week and key order, and a day '
        'without needs is only named', () {
      final data = partyWeek(
        parties: {
          DayOfWeek.sat: {'vegansk', 'nötter'},
          DayOfWeek.fri: const {},
        },
      ).toFirestore();

      expect(data['parties'], 'fri;sat;');
      expect(data['partyNeeds'], 'sat:nötter,vegansk;');
    });

    test('a course is stored on its own row only', () {
      final entries = saturdayParty().toFirestore()['entries'] as List;
      final byId = {for (final e in entries) (e as Map)['id']: e};

      expect((byId['e-starter'] as Map)['course'], 'starter');
      expect((byId['e-starter'] as Map)['slot'], 'ovrigt');
      expect((byId['e-main'] as Map).containsKey('course'), isFalse);
    });
  });

  group('round trip', () {
    test('parties, needs and courses survive', () {
      final read = _roundTrip(saturdayParty(needs: {'nötter', 'gluten'}));

      expect(read.parties, {
        DayOfWeek.sat: {'nötter', 'gluten'},
      });
      expect(
        read.partyExtrasOn(DayOfWeek.sat).map((e) => (e.id, e.course)),
        [
          ('e-starter', PartyCourse.starter),
          ('e-dessert', PartyCourse.dessert),
        ],
      );
    });

    test('never had and had are told apart after reading', () {
      expect(_roundTrip(partyWeek()).parties, isNull);
      expect(_roundTrip(partyWeek(parties: const {})).parties, isEmpty);
      expect(_roundTrip(partyWeek(parties: const {})).parties, isNotNull);
    });
  });

  group('reading is tolerant', () {
    test('needs without the day named still make it a party', () {
      final plan = _read({'parties': '', 'partyNeeds': 'sun:laktos;'});

      expect(plan.isPartyOn(DayOfWeek.sun), isTrue);
      expect(plan.storedNeedsOn(DayOfWeek.sun), {'laktos'});
    });

    test('a key this app does not know is kept and written back', () {
      final plan = _read({'partyNeeds': 'sat:nötter,nytt;'});

      expect(plan.storedNeedsOn(DayOfWeek.sat), {'nötter', 'nytt'});
      expect(plan.toFirestore()['partyNeeds'], 'sat:nötter,nytt;');
    });

    test('a day that is none and a row without a colon are dropped', () {
      final plan = _read({
        'parties': 'lör;sat;;',
        'partyNeeds': 'nötter;xyz:gluten;fri:ägg;',
      });

      expect(plan.parties!.keys, {DayOfWeek.sat, DayOfWeek.fri});
      expect(plan.storedNeedsOn(DayOfWeek.sat), isEmpty);
      expect(plan.storedNeedsOn(DayOfWeek.fri), {'ägg'});
    });

    test('a field of the wrong type gives no party, without throwing', () {
      final plan = _read({
        'parties': ['sat'],
        'partyNeeds': {'sat': 'nötter'},
      });

      expect(plan.parties, isEmpty);
    });

    test('a course without a party that day, or on another slot, is an '
        'ordinary dish', () {
      final data = saturdayParty().toFirestore()..remove('parties');
      final none = WeeklyMenuPlan.fromMap('w', data);
      expect(none.entries.map((e) => e.course).toSet(), {null});

      final moved = saturdayParty().toFirestore();
      for (final e in moved['entries'] as List) {
        if ((e as Map)['id'] == 'e-starter') e['slot'] = 'lunch';
      }
      final read = WeeklyMenuPlan.fromMap('w', moved);
      expect(
        read.entries.firstWhere((e) => e.id == 'e-starter').course,
        isNull,
      );
      expect(
        read.entries.firstWhere((e) => e.id == 'e-dessert').course,
        PartyCourse.dessert,
      );
    });

    test('an unknown course name is an ordinary dish', () {
      final data = saturdayParty().toFirestore();
      for (final e in data['entries'] as List) {
        if ((e as Map)['id'] == 'e-starter') e['course'] = 'aperitif';
      }

      final read = WeeklyMenuPlan.fromMap('w', data);

      expect(
        read.entries.firstWhere((e) => e.id == 'e-starter').course,
        isNull,
      );
    });
  });

  group('copies of the week', () {
    final party = saturdayParty(needs: nutFree);

    test('a course dish is eaten at the middag, others where they stand', () {
      expect(partyDish('a', DayOfWeek.sat).meal, MealSlot.middag);
      final starter = party.entries.firstWhere((e) => e.id == 'e-starter');
      expect(starter.meal, MealSlot.middag);
      expect(
        partyDish('b', DayOfWeek.sat, slot: MealSlot.ovrigt).meal,
        MealSlot.ovrigt,
      );
    });

    test('every entry copy keeps the course', () {
      final starter = party.entries.firstWhere((e) => e.id == 'e-starter');

      expect(starter.copyWith(day: DayOfWeek.fri).course, PartyCourse.starter);
      expect(starter.withCook('x').course, PartyCourse.starter);
      expect(starter.withChanged(null).course, PartyCourse.starter);
      expect(starter.copyWith(variants: const []).course, PartyCourse.starter);
    });

    test('copyWith and nextRevision carry the parties', () {
      final next = party.copyWith(entries: const []).nextRevision();

      expect(next.parties, {DayOfWeek.sat: nutFree});
    });

    test('nextRevision keeps a week that had a party from forgetting it', () {
      expect(partyWeek(parties: const {}).nextRevision().parties, isEmpty);
      expect(partyWeek(parties: const {}).nextRevision().parties, isNotNull);
      expect(partyWeek().nextRevision().parties, isNull);
    });

    test('withContentOf takes the other week\'s parties', () {
      final empty = partyWeek(parties: const {});

      expect(empty.withContentOf(party).parties, {DayOfWeek.sat: nutFree});
    });

    test('withContentOf of a week without parties clears them and still says '
        'the week had one', () {
      final back = party.withContentOf(partyWeek());

      expect(back.parties, isNotNull);
      expect(back.parties, isEmpty);
      expect(partyWeek().withContentOf(partyWeek()).parties, isNull);
    });

    test('a household week keeps them through a round trip', () {
      final plan = partyWeek(
        householdId: 'hh',
        parties: {DayOfWeek.sat: nutFree},
      );

      expect(_roundTrip(plan).parties, {DayOfWeek.sat: nutFree});
    });
  });

  group('when a need ends', () {
    final party = saturdayParty(needs: nutFree);
    final saturday = DateTime(2099, 1, 10);

    T at<T>(int daysAfter, T Function() read) => withClock(
      Clock.fixed(saturday.add(Duration(days: daysAfter, hours: 23))),
      read,
    );

    test('it holds through its own day and not after', () {
      expect(at(0, () => party.needsOn(DayOfWeek.sat)), nutFree);
      expect(at(1, () => party.needsOn(DayOfWeek.sat)), isEmpty);
      expect(at(1, () => party.storedNeedsOn(DayOfWeek.sat)), nutFree);
    });

    test('a save the day after still stores it, two days after does not', () {
      expect(at(1, () => party.nextRevision().parties), {
        DayOfWeek.sat: nutFree,
      });
      expect(at(2, () => party.nextRevision().parties), {
        DayOfWeek.sat: <String>{},
      });
    });

    // BUT-2748: the server finds the dish's reason by the need.
    test('a need a dish at the party was chosen for stays for the server', () {
      WeeklyMenuPlan withReason(
        String key, {
        DayOfWeek day = DayOfWeek.sat,
        MealSlot slot = MealSlot.middag,
        PartyCourse? course,
      }) => party.copyWith(
        parties: {
          DayOfWeek.sat: {...nutFree, 'mjölk'},
        },
        entries: [
          WeeklyMenuPlanEntry(
            id: 'chosen',
            day: day,
            slot: slot,
            course: course,
            recipeId: 'kaka',
            recipeTitle: 'Kaka',
            variants: [
              EntryVariant(
                ingredientIndex: 0,
                lineHash: '0123456789abcdef',
                chosen: 'margarin',
                reasonKey: key,
              ),
            ],
          ),
        ],
      );
      Set<String>? stored(WeeklyMenuPlan week) =>
          at(2, () => week.nextRevision().parties)?[DayOfWeek.sat];

      expect(stored(withReason('mjölk')), {'mjölk'});
      expect(stored(withReason('ägg')), isEmpty);
      expect(stored(withReason('mjölk', day: DayOfWeek.fri)), isEmpty);
      expect(
        stored(
          withReason(
            'mjölk',
            slot: MealSlot.ovrigt,
            course: PartyCourse.starter,
          ),
        ),
        {'mjölk'},
        reason: 'a course dish is eaten at the party',
      );
      expect(
        stored(withReason('mjölk', slot: MealSlot.lunch)),
        {'mjölk'},
        reason: 'the needs hold for that day\'s lunch too',
      );
    });
  });

  group('courses', () {
    final empty = partyWeek();
    final party = PartyEdits.make(empty, day: _sat, count: 8);

    test('there is one starter and one dessert, a new one replacing the old; '
        'sides are added', () {
      var plan = _add(party, PartyCourse.starter, 'a');
      plan = _add(plan, PartyCourse.starter, 'b');
      plan = _add(plan, PartyCourse.side, 'c');
      plan = _add(plan, PartyCourse.side, 'd');

      expect(plan.partyExtrasOn(_sat).map((e) => e.id), ['b', 'c', 'd']);
      expect(
        plan.partyExtrasOn(_sat).map((e) => (e.day, e.slot, e.meal)).toSet(),
        {(_sat, MealSlot.ovrigt, _middag)},
      );
    });

    test('at most six beside the main dish, but the dessert can still be '
        'changed when full', () {
      var plan = _add(party, PartyCourse.dessert, 'd');
      for (var i = 0; i < 5; i++) {
        plan = _add(plan, PartyCourse.side, 's$i');
      }
      expect(plan.partyExtrasOn(_sat), hasLength(6));
      expect(identical(_add(plan, PartyCourse.side, 's9'), plan), isTrue);
      expect(identical(_add(plan, PartyCourse.starter, 'st'), plan), isTrue);

      final changed = _add(plan, PartyCourse.dessert, 'd2');
      expect(
        changed.partyExtrasOn(_sat).map((e) => e.id),
        containsAll(['d2']),
      );
      expect(changed.partyExtrasOn(_sat), hasLength(6));
    });

    test('a recipe the party already has, and a day without a party, are '
        'refused', () {
      final plan = _add(saturdayParty(), PartyCourse.side, 'soup');

      expect(plan.partyExtrasOn(_sat), hasLength(2));
      expect(_add(plan, PartyCourse.side, 'roast').entries, plan.entries);
      expect(identical(_add(empty, PartyCourse.side, 'x'), empty), isTrue);
    });
  });
}
