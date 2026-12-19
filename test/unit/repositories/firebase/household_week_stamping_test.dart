/// The household week's save is the one place a dish and the week are
/// stamped with who changed them (BUT-2561): against the revision the save
/// was built on, read from the server or sent by this device, and never
/// naming anyone outside `contributorUserIds`. A recipe deletion keeps the
/// stamps, and the largest plausible week stays far below Firestore's limit.
library;

import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/core/constants/firestore_collections.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _alice = 'user-alice';
const _bob = 'user-bob';
const _hid = 'hh1';
final _feb = DateTime(2026, 2, 3); // ISO week 2026-W06
final _now = DateTime.utc(2026, 2, 4, 12);
final _bobEarlier = ChangeStamp(
  by: _bob,
  at: _now.subtract(const Duration(hours: 5)),
);

FirebaseHouseholdWeekPlanRepository _repo(FakeFirebaseFirestore firestore) {
  final auth = FakeAuthRepository()
    ..setAuthState(
      user: FakeUser(uid: _alice),
      userId: _alice,
      isAuthenticated: true,
    );
  return FirebaseHouseholdWeekPlanRepository(
    homeHouseholdFor: (_) => null,
    firestore: firestore,
    authRepository: auth,
  );
}

DocumentReference<Map<String, dynamic>> _weekDoc(
  FakeFirebaseFirestore firestore, [
  String key = '2026-W06',
]) => firestore
    .collection(FirestoreCollections.households)
    .doc(_hid)
    .collection(FirestoreCollections.householdWeeks)
    .doc(key);

Future<FakeFirebaseFirestore> _store() async {
  final firestore = FakeFirebaseFirestore();
  await firestore.collection(FirestoreCollections.households).doc(_hid).set({
    'memberUserIds': [_alice, _bob],
  });
  return firestore;
}

WeeklyMenuPlanEntry _dish(
  String id, {
  String recipeId = 'r1',
  DayOfWeek day = DayOfWeek.mon,
  ChangeStamp? changed,
}) => WeeklyMenuPlanEntry(
  id: id,
  day: day,
  slot: MealSlot.middag,
  recipeId: recipeId,
  recipeTitle: 'Rätt $recipeId',
  changed: changed,
);

/// The week as [_bob]'s phone stored it: two dishes he stamped.
Future<WeeklyMenuPlan> _seedBobsWeek(
  FakeFirebaseFirestore firestore, {
  DateTime? date,
}) async {
  final plan =
      WeeklyMenuPlan.emptyHousehold(
            householdId: _hid,
            date: date ?? _feb,
          )
          .copyWith(
            entries: [
              _dish('keep', changed: _bobEarlier),
              _dish(
                'swap',
                recipeId: 'r2',
                day: DayOfWeek.tue,
                changed: _bobEarlier,
              ),
            ],
            contributorUserIds: [_bob],
            lastChanged: _bobEarlier,
          )
          .nextRevision();
  final key = HouseholdWeekId.weekKeyOf(_hid, plan.id)!;
  await _weekDoc(firestore, key).set(plan.toFirestore());
  return plan;
}

Future<T> _at<T>(Future<T> Function() fn) => withClock(Clock.fixed(_now), fn);

Map<String, dynamic> _stored(DocumentSnapshot<Map<String, dynamic>> snap) =>
    snap.data()!;

void _expectInvariant(Map<String, dynamic> data) {
  final contributors = Set<String>.from(data['contributorUserIds'] as List);
  for (final e in data['entries'] as List) {
    final by = (e as Map)['changedBy'];
    if (by != null) expect(contributors, contains(by));
  }
  expect(contributors, contains(data['lastChangedBy']));
}

void main() {
  test(
    'a new week: every dish and the week are stamped by the saver',
    () async {
      final firestore = await _store();
      final repo = _repo(firestore);
      final plan =
          WeeklyMenuPlan.emptyHousehold(
                householdId: _hid,
                date: _feb,
              )
              .copyWith(
                entries: [
                  _dish('a'),
                  _dish('b', day: DayOfWeek.wed),
                ],
              )
              .nextRevision();

      await _at(() => repo.save(plan));

      final data = _stored(await _weekDoc(firestore).get());
      for (final e in data['entries'] as List) {
        expect((e as Map)['changedBy'], _alice);
        expect(e['changedAt'], Timestamp.fromDate(_now));
      }
      expect(data['lastChangedBy'], _alice);
      expect(data['lastChangedAt'], Timestamp.fromDate(_now));
      _expectInvariant(data);
    },
  );

  test('on a week read from the server, only the dish the save changed is '
      'stamped; the other keeps the stamp its writer left', () async {
    final firestore = await _store();
    await _seedBobsWeek(firestore);
    final repo = _repo(firestore);
    final read = (await repo.fetchForWeek(userId: _hid, weekStart: _feb))!;
    final mine = read
        .copyWith(
          entries: [
            read.entries.first,
            read.entries.last.copyWith(day: DayOfWeek.fri),
          ],
        )
        .nextRevision();

    await _at(() => repo.save(mine));

    final week = WeeklyMenuPlan.fromMap(
      read.id,
      _stored(await _weekDoc(firestore).get()),
    );
    final byId = {for (final e in week.entries) e.id: e};
    expect(byId['keep']!.changed, _bobEarlier);
    expect(byId['swap']!.changed, ChangeStamp(by: _alice, at: _now));
    expect(week.lastChanged, ChangeStamp(by: _alice, at: _now));
    expect(week.contributorUserIds, containsAll([_alice, _bob]));
  });

  test('a save on a revision this device never saw gives no dish a new '
      'stamp', () async {
    final firestore = await _store();
    final seeded = await _seedBobsWeek(firestore);
    final mine = seeded
        .copyWith(
          entries: [
            ...seeded.entries,
            _dish('new', recipeId: 'r3'),
          ],
        )
        .nextRevision();

    await _at(() => _repo(firestore).save(mine));

    final week = WeeklyMenuPlan.fromMap(
      seeded.id,
      _stored(await _weekDoc(firestore).get()),
    );
    final byId = {for (final e in week.entries) e.id: e};
    expect(byId['new']!.changed, isNull);
    expect(byId['keep']!.changed, _bobEarlier);
    expect(week.lastChanged, ChangeStamp(by: _alice, at: _now));
  });

  test('a second save builds on the first one this device sent', () async {
    final firestore = await _store();
    final repo = _repo(firestore);
    final first = WeeklyMenuPlan.emptyHousehold(
      householdId: _hid,
      date: _feb,
    ).copyWith(entries: [_dish('a')]).nextRevision();
    await _at(() => repo.save(first));

    final later = _now.add(const Duration(minutes: 10));
    final second = first
        .copyWith(
          entries: [
            ...first.entries,
            _dish('b', recipeId: 'r2'),
          ],
        )
        .nextRevision();
    await withClock(Clock.fixed(later), () => repo.save(second));

    final week = WeeklyMenuPlan.fromMap(
      first.id,
      _stored(await _weekDoc(firestore).get()),
    );
    final byId = {for (final e in week.entries) e.id: e};
    expect(
      byId['a']!.changed,
      ChangeStamp(by: _alice, at: _now),
      reason: 'the first save\'s stamp, not the second\'s',
    );
    expect(byId['b']!.changed, ChangeStamp(by: _alice, at: later));
  });

  test('a recipe deletion keeps the stamps of the dishes left and the '
      'week\'s own', () async {
    final firestore = await _store();
    final seeded = await _seedBobsWeek(firestore);
    final repo = _repo(firestore);

    final changed = await withClock(
      Clock.fixed(DateTime(2026, 2, 3, 9)),
      () => repo.removeRecipeFromAllPlans(userId: _hid, recipeId: 'r2'),
    );

    expect(changed, 1);
    final data = _stored(await _weekDoc(firestore).get());
    final week = WeeklyMenuPlan.fromMap(seeded.id, data);
    expect(week.entries.single.id, 'keep');
    expect(week.entries.single.changed, _bobEarlier);
    expect(week.lastChanged, _bobEarlier);
    expect(week.revId, isNot(seeded.revId));
  });

  test('the largest plausible week stays under 100 KB', () async {
    final firestore = await _store();
    final repo = _repo(firestore);
    final members = [for (var i = 0; i < 10; i++) 'user-${'m' * 20}-$i'];
    final title = 'Långsamkokt ${'ö' * 90}';
    final image = 'https://firebasestorage.googleapis.com/${'x' * 180}';
    final entries = <WeeklyMenuPlanEntry>[
      for (final day in DayOfWeek.values)
        for (final (slot, count) in [
          (MealSlot.lunch, 1),
          (MealSlot.middag, 1),
          (MealSlot.ovrigt, 6),
        ])
          for (var i = 0; i < count; i++)
            WeeklyMenuPlanEntry(
              id: 'e-${day.name}-${slot.name}-$i-${'i' * 24}',
              day: day,
              slot: slot,
              recipeId: 'recipe-${'r' * 20}-${day.name}-$i',
              recipeTitle: title,
              recipeImageUrl: image,
              proposedBy: members.first,
              votedInBy: members,
              changed: ChangeStamp(by: members.last, at: _now),
            ),
    ];
    final everyone = {
      for (final day in DayOfWeek.values)
        day: {for (final slot in kPresenceSlots) slot: members},
    };
    final plan = WeeklyMenuPlan.emptyHousehold(householdId: _hid, date: _feb)
        .copyWith(
          entries: entries,
          presenceBySlot: everyone,
          awayBySlot: everyone,
          eaterCounts: {
            for (final day in DayOfWeek.values)
              day: {for (final slot in kPresenceSlots) slot: 12},
          },
          lunchboxes: {
            for (final day in DayOfWeek.values)
              for (final slot in MealSlot.values)
                (day: day, slot: slot): Lunchbox(
                  source: LunchboxSource.leftovers,
                  fromDay: day,
                  portions: 4,
                  takerIds: members,
                ),
          },
          // With the saver, exactly the 200 the rules allow.
          contributorUserIds: [
            for (var i = 0; i < 189; i++) 'user-${'c' * 22}-$i',
            ...members,
          ],
        )
        .nextRevision();

    await _at(() => repo.save(plan));

    final data = _stored(await _weekDoc(firestore).get());
    expect((data['entries'] as List), hasLength(56), reason: 'premise');
    expect(data['contributorUserIds'], hasLength(200), reason: 'premise');
    expect(
      (data['entries'] as List).every((e) => (e as Map)['changedBy'] != null),
      isTrue,
      reason: 'premise: every dish carries a stamp',
    );
    final bytes = utf8.encode(jsonEncode(_jsonable(data))).length;
    expect(bytes, lessThan(100 * 1024), reason: '$bytes bytes');
  });
}

Object? _jsonable(Object? value) {
  if (value is Timestamp) return value.toDate().toIso8601String();
  if (value is Map) {
    return {for (final e in value.entries) '${e.key}': _jsonable(e.value)};
  }
  if (value is List) return value.map(_jsonable).toList();
  return value;
}
