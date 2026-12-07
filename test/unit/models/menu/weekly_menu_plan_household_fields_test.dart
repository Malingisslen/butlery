import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';

void main() {
  final date = DateTime(2026, 2, 3);

  test('a personal plan is stored without household keys', () {
    final data = WeeklyMenuPlan.empty(
      userId: 'alice',
      date: date,
    ).toFirestore();
    expect(data.containsKey('householdId'), isFalse);
    expect(data.containsKey('contributorUserIds'), isFalse);
  });

  test('a household plan round-trips householdId and contributors', () {
    final plan = WeeklyMenuPlan.emptyHousehold(
      householdId: 'hh1',
      date: date,
    ).copyWith(contributorUserIds: ['alice', 'bob']);

    final back = WeeklyMenuPlan.fromMap(plan.id, plan.toFirestore());

    expect(back.householdId, 'hh1');
    expect(back.userId, 'hh1');
    expect(back.contributorUserIds, ['alice', 'bob']);
  });

  test('a document without the keys reads as a personal plan', () {
    final plan = WeeklyMenuPlan.empty(userId: 'alice', date: date);
    final back = WeeklyMenuPlan.fromMap(plan.id, plan.toFirestore());
    expect(back.householdId, isNull);
    expect(back.contributorUserIds, isEmpty);
  });

  test('nextRevision and copyWith keep household identity', () {
    final plan = WeeklyMenuPlan.emptyHousehold(
      householdId: 'hh1',
      date: date,
    ).copyWith(contributorUserIds: ['alice']);

    final next = plan.nextRevision();
    final copy = plan.copyWith(entries: const []);

    for (final p in [next, copy]) {
      expect(p.householdId, 'hh1');
      expect(p.contributorUserIds, ['alice']);
    }
    expect(copy.copyWith(contributorUserIds: ['bob']).householdId, 'hh1');
  });
}
