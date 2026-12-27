/// BUT-2546, V-255: which party "Senast ni bjöd" shows, what of it is kept,
/// and how many weeks are read to find it.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/last_party.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';

import '../../../test_support/party_fixtures.dart';

/// A Wednesday.
final _now = DateTime(2026, 9, 23, 18);
final _thisMonday = DateTime(2026, 9, 21);

DateTime _back(int weeks) =>
    DateTime(_thisMonday.year, _thisMonday.month, _thisMonday.day - 7 * weeks);

WeeklyMenuPlan _party(
  DateTime monday, {
  DayOfWeek day = DayOfWeek.sat,
  String main = 'roast',
  String? householdId,
}) => partyWeek(
  monday: monday,
  householdId: householdId,
  entries: [
    partyDish('m-$main', day, recipeId: main),
    partyDish('d-$main', day, recipeId: 'cake', course: PartyCourse.dessert),
  ],
  parties: {day: nutFree},
  counts: {day: 6},
);

void main() {
  late Map<DateTime, WeeklyMenuPlan> weeks;
  late Set<DateTime> unread;
  late List<DateTime> reads;
  late LastPartyReader reader;

  setUp(() {
    weeks = {};
    unread = {};
    reads = [];
    reader = LastPartyReader((monday) async {
      reads.add(monday);
      return WeeklyMenuPlanRead(
        plan: weeks[monday] ?? partyWeek(monday: monday),
        readFailed: unread.contains(monday),
      );
    });
  });

  Future<LastParty?> find({WeeklyMenuPlan? shown, DateTime? at}) => withClock(
    Clock.fixed(at ?? _now),
    () => reader.seenFrom(shown ?? partyWeek(monday: _thisMonday)),
  );

  String? mainOf(LastParty? party) => party?.dishes.first.recipeId;

  test('the latest one is found and no older week is read', () async {
    weeks[_back(1)] = _party(_back(1), main: 'newer');
    weeks[_back(3)] = _party(_back(3), main: 'older');

    final last = await find();

    expect(mainOf(last), 'newer');
    expect(last!.count, 6);
    expect(last.dishes.map((d) => d.course), [null, PartyCourse.dessert]);
    expect(reads, [_thisMonday, _back(1)]);
  });

  test('of two in one week the later day is the latest', () async {
    final both = _party(_back(1), day: DayOfWeek.sat, main: 'saturday');
    weeks[_back(1)] = both.copyWith(
      entries: [
        ...both.entries,
        partyDish('m-tue', DayOfWeek.tue, recipeId: 'tuesday'),
      ],
      parties: {DayOfWeek.tue: const {}, DayOfWeek.sat: const {}},
    );

    expect(mainOf(await find()), 'saturday');
  });

  test('yesterday counts, today and later do not', () async {
    weeks[_thisMonday] = _party(_thisMonday, day: DayOfWeek.wed);
    expect(await find(), isNull);

    final tomorrow = await find(at: DateTime(2026, 9, 24, 8));
    expect(mainOf(tomorrow), 'roast');
  });

  test('at most eight weeks are read, and once a day', () async {
    weeks[_back(LastPartyReader.weeksRead)] = _party(
      _back(LastPartyReader.weeksRead),
    );

    expect(await find(), isNull);
    expect(reads, [
      for (var i = 0; i < LastPartyReader.weeksRead; i++) _back(i),
    ]);

    await find();
    expect(reads, hasLength(LastPartyReader.weeksRead));
  });

  test('a week that could not be read hides an older party, and is asked for '
      'again', () async {
    weeks[_back(2)] = _party(_back(2));
    unread.add(_back(1));

    expect(await find(), isNull);

    unread.clear();
    expect(mainOf(await find()), 'roast');
  });

  test('a party of other weeks than those on screen is never given', () async {
    weeks[_back(1)] = _party(_back(1), householdId: 'h');

    expect(await find(), isNull);
  });

  test('a new account does not get the one before', () async {
    weeks[_back(1)] = _party(_back(1));
    expect(await find(), isNotNull);

    weeks.clear();
    final other = partyWeek(monday: _thisMonday, householdId: 'h');

    expect(await find(shown: other), isNull);
  });

  test('a party without a dish is no party to go back to', () {
    final empty = partyWeek(
      monday: _back(1),
      parties: {DayOfWeek.sat: nutFree},
    );

    expect(LastParty.of(empty, DayOfWeek.sat), isNull);
    expect(LastParty.of(_party(_back(1)), DayOfWeek.fri), isNull);
  });

  test('a swap, whose reason can be a guest\'s need, stays behind', () {
    final week = _party(_back(1));
    const swap = EntryVariant(
      ingredientIndex: 0,
      lineHash: 'h',
      chosen: 'havregrädde',
      reasonKey: 'nötter',
    );
    final swapped = week.copyWith(
      entries: [
        for (final e in week.entries) e.copyWith(variants: const [swap]),
      ],
    );

    final last = LastParty.of(swapped, DayOfWeek.sat)!;

    expect(last.dishes.expand((d) => d.variants), isEmpty);
  });
}
