// The household week exactly as the app sends it, pinned in a fixture that the
// rules suite sends to the emulator
// (`functions/src/__tests__/household-week-dart-payload-rules.test.ts`), so a
// field the Dart model adds is tested against `firestore.rules` (BUT-2561).
//
// Regenerate after an intended change of shape:
//   UPDATE_HOUSEHOLD_WEEK_FIXTURE=1 flutter test test/unit/repositories/firebase/household_week_payload_fixture_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';

const _fixturePath = 'test/fixtures/household_week/serialized_week.json';
const _hid = 'hh-fixture';
const _writer = 'hw-fixture-adult';
const _other = 'hw-fixture-other';

/// When the fixture's save runs; [_otherStamp] is from earlier the same day.
final _savedAt = DateTime.utc(2026, 1, 31, 18);
final _otherStamp = ChangeStamp(by: _other, at: DateTime.utc(2026, 1, 31, 12));

/// The revision the fixture's save is built on: [_other] put the first dish
/// there, so the save keeps their stamp on it and stamps the second as the
/// writer's.
WeeklyMenuPlan _base() {
  final week = _week();
  return WeeklyMenuPlan(
    id: week.id,
    userId: _hid,
    householdId: _hid,
    weekStartDate: week.weekStartDate,
    createdAt: week.createdAt,
    updatedAt: week.createdAt,
    revId: 'rev-fixture-0',
    contributorUserIds: const [_other],
    entries: [week.entries.first.withChanged(_otherStamp)],
  );
}

WeeklyMenuPlan _week() {
  final monday = DateTime.utc(2026, 2, 2);
  final base = WeeklyMenuPlan.emptyHousehold(householdId: _hid, date: monday);
  return WeeklyMenuPlan(
    id: base.id,
    userId: _hid,
    householdId: _hid,
    weekStartDate: base.weekStartDate,
    createdAt: DateTime.utc(2026, 1, 30, 9),
    updatedAt: _savedAt,
    revId: 'rev-fixture-1',
    baseRevId: 'rev-fixture-0',
    contributorUserIds: const [_other],
    entries: const [
      WeeklyMenuPlanEntry(
        id: 'e1',
        day: DayOfWeek.mon,
        slot: MealSlot.middag,
        recipeId: 'r1',
        recipeTitle: 'Linssoppa',
        proposedBy: _other,
        recipeOwnerId: _other,
        votedInBy: [_other, _writer],
      ),
      WeeklyMenuPlanEntry(
        id: 'e2',
        day: DayOfWeek.wed,
        slot: MealSlot.ovrigt,
        recipeId: 'r2',
        recipeTitle: 'Bullar',
      ),
    ],
    presenceBySlot: const {
      DayOfWeek.mon: {
        MealSlot.middag: [_writer, _other],
      },
    },
    awayBySlot: const {
      DayOfWeek.tue: {
        MealSlot.lunch: [_other],
      },
    },
    eaterCounts: const {
      DayOfWeek.mon: {MealSlot.middag: 3},
    },
    usualEaters: {
      DayOfWeek.wed: {
        MealSlot.lunch: const MealEaters.count(2),
        MealSlot.middag: MealEaters.members([_writer]),
      },
    },
    lunchboxes: const {
      (day: DayOfWeek.tue, slot: MealSlot.lunch): Lunchbox(
        source: LunchboxSource.leftovers,
        fromDay: DayOfWeek.mon,
        portions: 2,
        takerIds: [_writer],
      ),
    },
  );
}

/// Timestamps as `{"__timestamp": iso}`, which the rules suite turns back.
Object? _jsonable(Object? value) {
  if (value is Timestamp) {
    return {'__timestamp': value.toDate().toUtc().toIso8601String()};
  }
  if (value is Map) {
    final keys = value.keys.map((k) => k.toString()).toList()..sort();
    return {for (final k in keys) k: _jsonable(value[k])};
  }
  if (value is List) return value.map(_jsonable).toList();
  return value;
}

void main() {
  test('the household week the app writes matches the rules fixture', () async {
    final firestore = FakeFirebaseFirestore();
    await firestore.doc('households/$_hid').set({
      'memberUserIds': [_writer, _other],
    });
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _writer),
        userId: _writer,
        isAuthenticated: true,
      );
    final repo = FirebaseHouseholdWeekPlanRepository(
      homeHouseholdFor: (_) => null,
      firestore: firestore,
      authRepository: auth,
    );
    repo.baseCopies.recordServer(_writer, _base());
    await withClock(Clock.fixed(_savedAt), () => repo.save(_week()));
    final stored = await firestore.doc('households/$_hid/weeks/2026-W06').get();
    final actual = const JsonEncoder.withIndent('  ').convert({
      'householdId': _hid,
      'writer': _writer,
      'weekKey': '2026-W06',
      'data': _jsonable(stored.data()),
    });

    final file = File(_fixturePath);
    if (Platform.environment['UPDATE_HOUSEHOLD_WEEK_FIXTURE'] == '1') {
      file.writeAsStringSync('$actual\n');
    }
    expect(
      file.existsSync(),
      isTrue,
      reason: 'Run with UPDATE_HOUSEHOLD_WEEK_FIXTURE=1 to write $_fixturePath',
    );
    expect(actual, file.readAsStringSync().trim());
  });
}
