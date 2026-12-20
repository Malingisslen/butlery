import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/menu/group_weekly_menu_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/interfaces/group_weekly_menu_plan_repository.dart';
import 'package:butlery/repositories/interfaces/weekly_menu_plan_repository.dart';
import 'package:butlery/services/menu/group_weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/user_service.dart';

class _MockRepo extends Mock implements WeeklyMenuPlanRepository {}

class _MockGroupRepo extends Mock implements GroupWeeklyMenuPlanRepository {}

class _MockUserService extends Mock implements UserService {}

void main() {
  final date = DateTime(2026, 2, 3);
  final stampedAt = DateTime.utc(2026, 2, 3, 18, 30);
  final dishStamp = ChangeStamp(by: 'bob', at: stampedAt);
  final weekStamp = ChangeStamp(by: 'alice', at: stampedAt);

  WeeklyMenuPlanEntry stampedEntry() => WeeklyMenuPlanEntry(
    id: 'e1',
    day: DayOfWeek.mon,
    slot: MealSlot.middag,
    recipeId: 'r1',
    recipeTitle: 'Soppa',
    changed: dishStamp,
  );

  WeeklyMenuPlan householdWeek() =>
      WeeklyMenuPlan.emptyHousehold(householdId: 'hh1', date: date).copyWith(
        entries: [stampedEntry()],
        contributorUserIds: ['alice', 'bob'],
        lastChanged: weekStamp,
      );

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

  group('cookId (hushållet del 7)', () {
    WeeklyMenuPlanEntry cooked() => WeeklyMenuPlanEntry(
      id: 'e1',
      day: DayOfWeek.mon,
      slot: MealSlot.middag,
      recipeId: 'r1',
      recipeTitle: 'Soppa',
      cookId: 'erik',
    );

    test('round-trips on a household week', () {
      final plan = WeeklyMenuPlan.emptyHousehold(
        householdId: 'hh1',
        date: date,
      ).copyWith(entries: [cooked()]);

      final back = WeeklyMenuPlan.fromMap(plan.id, plan.toFirestore());

      expect(back.entries.single.cookId, 'erik');
    });

    test('is neither written nor read on a personal week', () {
      final personal = WeeklyMenuPlan.empty(
        userId: 'alice',
        date: date,
      ).copyWith(entries: [cooked()]);
      final data = personal.toFirestore();

      final stored = (data['entries'] as List).single as Map;
      expect(stored.containsKey('cookId'), isFalse);

      // A document that carries the key anyway reads without a cook.
      (data['entries'] as List).single['cookId'] = 'erik';
      final back = WeeklyMenuPlan.fromMap(personal.id, data);
      expect(back.entries.single.cookId, isNull);
    });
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

  group('change stamps (BUT-2561)', () {
    test('a household week round-trips both stamps', () {
      final data = householdWeek().toFirestore();
      final entry = (data['entries'] as List).single as Map<String, dynamic>;
      expect(entry['changedBy'], 'bob');
      expect(entry['changedAt'], Timestamp.fromDate(stampedAt));
      expect(data['lastChangedBy'], 'alice');
      expect(data['lastChangedAt'], Timestamp.fromDate(stampedAt));

      final back = WeeklyMenuPlan.fromMap(householdWeek().id, data);

      expect(back.entries.single.changed, dishStamp);
      expect(back.lastChanged, weekStamp);
    });

    test('a personal week never stores the keys, and never reads them', () {
      final own = WeeklyMenuPlan.empty(userId: 'alice', date: date).copyWith(
        entries: [stampedEntry()],
        lastChanged: weekStamp,
      );

      final data = own.toFirestore();
      final entry = (data['entries'] as List).single as Map<String, dynamic>;
      expect(entry.keys, isNot(contains('changedBy')));
      expect(entry.keys, isNot(contains('changedAt')));
      expect(data.keys, isNot(contains('lastChangedBy')));
      expect(data.keys, isNot(contains('lastChangedAt')));

      final planted = Map<String, dynamic>.of(data)
        ..['lastChangedBy'] = 'bob'
        ..['lastChangedAt'] = Timestamp.fromDate(stampedAt)
        ..['entries'] = [
          {...entry, 'changedBy': 'bob', 'changedAt': Timestamp.now()},
        ];
      final back = WeeklyMenuPlan.fromMap(own.id, planted);
      expect(back.lastChanged, isNull);
      expect(back.entries.single.changed, isNull);
      expect(
        back.toFirestore().toString(),
        isNot(contains('changed')),
        reason: 'a round trip through the own week drops them',
      );
    });

    test('a group week never stores a dish stamp, and never reads one', () {
      final group = GroupWeeklyMenuPlan.empty(
        groupId: 'g1',
        creatorId: 'alice',
        date: date,
      ).copyWith(entries: [stampedEntry()]);

      final data = group.toFirestore();
      final entry = (data['entries'] as List).single as Map<String, dynamic>;
      expect(entry.keys, isNot(contains('changedBy')));
      expect(entry.keys, isNot(contains('changedAt')));

      final planted = Map<String, dynamic>.of(data)
        ..['entries'] = [
          {...entry, 'changedBy': 'bob', 'changedAt': Timestamp.now()},
        ];
      final back = GroupWeeklyMenuPlan.fromMap(group.id, planted);
      expect(back.entries.single.changed, isNull);
    });

    final now = Timestamp.fromDate(stampedAt);
    final bad = <String, Map<String, dynamic>>{
      'by only': {'changedBy': 'bob'},
      'at only': {'changedAt': now},
      'by empty': {'changedBy': '', 'changedAt': now},
      'by a number': {'changedBy': 42, 'changedAt': now},
      'by a list': {
        'changedBy': ['bob'],
        'changedAt': now,
      },
      'by a map': {
        'changedBy': {'uid': 'bob'},
        'changedAt': now,
      },
      'at a string': {'changedBy': 'bob', 'changedAt': '2026-02-03T18:30:00Z'},
      'at a number': {
        'changedBy': 'bob',
        'changedAt': stampedAt.millisecondsSinceEpoch,
      },
      'at a map': {
        'changedBy': 'bob',
        'changedAt': {'seconds': 1},
      },
      'at null': {'changedBy': 'bob', 'changedAt': null},
    };
    for (final c in bad.entries) {
      test('a stored pair that is not a string and a time is no stamp: '
          '${c.key}', () {
        expect(
          ChangeStamp.fromMap(c.value, byKey: 'changedBy', atKey: 'changedAt'),
          isNull,
        );
        final week = householdWeek().toFirestore();
        final entry = Map<String, dynamic>.of(
          (week['entries'] as List).single as Map<String, dynamic>,
        )..removeWhere((k, _) => k == 'changedBy' || k == 'changedAt');
        week['entries'] = [
          {...entry, ...c.value},
        ];
        week.remove('lastChangedBy');
        week.remove('lastChangedAt');
        week.addAll({
          for (final e in c.value.entries)
            e.key == 'changedBy' ? 'lastChangedBy' : 'lastChangedAt': e.value,
        });
        final back = WeeklyMenuPlan.fromMap('hh1_2026-W06', week);
        expect(back.entries.single.changed, isNull);
        expect(back.lastChanged, isNull);
      });
    }

    test('a DateTime is a time, as a write before the round trip holds it', () {
      expect(
        ChangeStamp.fromMap(
          {'changedBy': 'bob', 'changedAt': stampedAt},
          byKey: 'changedBy',
          atKey: 'changedAt',
        ),
        dishStamp,
      );
    });

    test('copyWith, nextRevision and withContentOf carry the stamps', () {
      final plan = householdWeek();
      final copied = plan.copyWith(entries: plan.entries);
      final next = plan.nextRevision();
      final over = WeeklyMenuPlan.emptyHousehold(
        householdId: 'hh1',
        date: date,
      ).withContentOf(plan);

      for (final p in [copied, next]) {
        expect(p.lastChanged, weekStamp);
        expect(p.entries.single.changed, dishStamp);
      }
      expect(over.entries.single.changed, dishStamp);
      expect(stampedEntry().copyWith(day: DayOfWeek.tue).changed, dishStamp);
      expect(stampedEntry().withChanged(null).changed, isNull);
    });

    test('moveEntry keeps the dish stamp in the personal and household '
        'service', () {
      final userService = _MockUserService();
      final service = WeeklyMenuPlanService(
        repository: _MockRepo(),
        userService: userService,
      );

      final moved = service.moveEntry(
        plan: householdWeek(),
        entryId: 'e1',
        toDay: DayOfWeek.wed,
        toSlot: MealSlot.lunch,
      );

      expect(moved.entries.single.day, DayOfWeek.wed);
      expect(moved.entries.single.changed, dishStamp);
    });

    test('moveEntry keeps the dish stamp in the group service', () {
      final service = GroupWeeklyMenuPlanService(repository: _MockGroupRepo());
      final plan = GroupWeeklyMenuPlan.empty(
        groupId: 'g1',
        creatorId: 'alice',
        date: date,
      ).copyWith(entries: [stampedEntry()]);

      final moved = service.moveEntry(
        plan: plan,
        actorId: 'alice',
        entryId: 'e1',
        toDay: DayOfWeek.wed,
        toSlot: MealSlot.lunch,
      );

      expect(moved.entries.single.day, DayOfWeek.wed);
      expect(moved.entries.single.changed, dishStamp);
    });
  });
}
