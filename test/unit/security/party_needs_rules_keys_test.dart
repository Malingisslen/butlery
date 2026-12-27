// BUT-2546: `weekPartiesOk` in firestore.rules names the need keys itself, so
// a key added to `PartyNeeds.keys` without the rule would make every save of
// a week holding it fail with permission-denied, and a word added to the rule
// would let something other than a food be stored about a guest.
import 'dart:io';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:flutter_test/flutter_test.dart';

final _rules = File('firestore.rules').readAsStringSync();

String _weekPartiesOk() {
  final fn = RegExp(
    r'function weekPartiesOk\(\) \{([\s\S]*?)\n    \}',
  ).firstMatch(_rules);
  expect(fn, isNotNull, reason: 'weekPartiesOk is gone');
  return fn!.group(1)!;
}

String _pattern(String field) {
  final found = RegExp(
    "d\\.$field\\.matches\\('([^']*)'\\)",
  ).firstMatch(_weekPartiesOk());
  expect(found, isNotNull, reason: 'the $field pattern is gone');
  return found!.group(1)!;
}

Iterable<Set<String>> _groups(String pattern) => RegExp(
  r'\(([a-zåäö|]+)\)',
).allMatches(pattern).map((m) => m.group(1)!.split('|').toSet());

void main() {
  final days = {for (final d in DayOfWeek.values) d.name};

  test('the needs pattern names exactly the app\'s keys, both times', () {
    final groups = _groups(_pattern('partyNeeds')).toList();

    expect(groups, [days, PartyNeeds.keys, PartyNeeds.keys]);
  });

  test('the days pattern names exactly the week\'s days', () {
    expect(_groups(_pattern('parties')).toList(), [days]);
  });

  test('the server\'s rule tests use the same keys', () {
    final source = File(
      'functions/src/__tests__/_party-cases.ts',
    ).readAsStringSync();
    final list = RegExp(
      r'PARTY_NEED_KEYS = \[([^\]]*)\]',
    ).firstMatch(source);
    expect(list, isNotNull, reason: 'PARTY_NEED_KEYS is gone');

    final keys = RegExp(
      '"([^"]+)"',
    ).allMatches(list!.group(1)!).map((m) => m.group(1)!).toList();

    expect(keys, unorderedEquals(PartyNeeds.keys));
  });

  test('a week with every key on every day is what the rules accept', () {
    final data = WeeklyMenuPlan.empty(userId: 'u', date: DateTime(2099, 1, 5))
        .copyWith(
          parties: {for (final d in DayOfWeek.values) d: PartyNeeds.keys},
        )
        .toFirestore();
    final needs = data['partyNeeds'] as String;
    final limit = int.parse(
      RegExp(
        r'd\.partyNeeds\.size\(\) <= (\d+)',
      ).firstMatch(_weekPartiesOk())!.group(1)!,
    );

    expect(needs.length, lessThanOrEqualTo(limit));
    expect(RegExp(_pattern('partyNeeds')).hasMatch(needs), isTrue);
    expect(
      RegExp(_pattern('parties')).hasMatch(data['parties'] as String),
      isTrue,
    );
  });

  test('both kinds of week are held to it, on create and on update', () {
    // Three uses: the own week's create and update, and
    // `householdWeekWriteValid`, which the household week's create and update
    // both go through.
    expect(RegExp(r'&& weekPartiesOk\(\)').allMatches(_rules), hasLength(3));
    expect(RegExp(r'&& weekPartiesKept\(\)').allMatches(_rules), hasLength(2));
  });
}
