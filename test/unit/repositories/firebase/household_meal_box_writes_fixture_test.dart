// The household's fridge and freezer boxes exactly as the app writes them,
// pinned in a fixture that the rules suite replays against the emulator
// (`functions/src/__tests__/household-meal-boxes-app-writes-rules.test.ts`),
// so a write the repository changes is tried against `firestore.rules`, not
// only against a hand-written body (BUT-2561).
//
// The repositories run against `WriteRecordingFirestore`, which captures
// every write as sent, sentinels included, grouped by commit.
//
// The week's dates are local; the fixture is written and compared in UTC, as
// for `household_week_payload_fixture_test.dart`. Regenerate after an intended
// change of shape:
//   TZ=UTC UPDATE_HOUSEHOLD_MEAL_BOX_FIXTURE=1 flutter test test/unit/repositories/firebase/household_meal_box_writes_fixture_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/menu/entry_variant.dart';
import 'package:butlery/models/menu/lunchbox_plan.dart';
import 'package:butlery/models/menu/meal_box.dart';
import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/repositories/firebase/firebase_household_week_plan_repository.dart';
import 'package:butlery/repositories/firebase/firebase_meal_box_repository.dart';

import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/fake_field_value_platform.dart';
import '../../../test_support/write_recording_firestore.dart';

const _fixturePath =
    'functions/src/__tests__/fixtures/household-meal-box-writes.json';
const _hid = 'hh-fixture';
const _a = 'adult-a';
const _b = 'adult-b';
final _now = DateTime.utc(2026, 1, 10, 12);
const _grace = Duration(days: 30);

Map<String, dynamic> _stored({
  int count = 4,
  Map<String, int> takes = const {},
  String by = _b,
}) => {
  'recipeId': 'r1',
  'recipeTitle': 'Köttbullar',
  'location': 'fridge',
  'storedOn': Timestamp.fromDate(DateTime.utc(2026, 1, 2)),
  'count': count,
  if (takes.isNotEmpty) 'takes': takes,
  'updatedAt': Timestamp.fromDate(DateTime.utc(2025, 11, 1)),
  'updatedBy': by,
};

String _boxPath(String id) => 'households/$_hid/household_meal_boxes/$id';

/// The two repositories the app writes the household's boxes through, signed
/// in as [_a], over one recording database.
class _App {
  _App(this.fake) : fs = WriteRecordingFirestore(fake) {
    final auth = FakeAuthRepository()
      ..setAuthState(
        user: FakeUser(uid: _a),
        userId: _a,
        isAuthenticated: true,
      );
    boxes = FirebaseMealBoxRepository.household(
      _hid,
      firestore: fs,
      authRepository: auth,
    );
    weeks = FirebaseHouseholdWeekPlanRepository(
      homeHouseholdFor: (_) => null,
      firestore: fs,
      authRepository: auth,
      mealBoxHousehold: (_) async => _hid,
    );
  }

  final FakeFirebaseFirestore fake;
  final WriteRecordingFirestore fs;
  late final FirebaseMealBoxRepository boxes;
  late final FirebaseHouseholdWeekPlanRepository weeks;
}

/// A household week whose Tuesday lunch is taken from [box], or none.
WeeklyMenuPlan _week(MealBox? box, {required String revId, String? baseRevId}) {
  final base = WeeklyMenuPlan.emptyHousehold(
    householdId: _hid,
    date: DateTime.utc(2026, 1, 12),
  );
  return WeeklyMenuPlan(
    id: base.id,
    userId: _hid,
    householdId: _hid,
    weekStartDate: base.weekStartDate,
    createdAt: DateTime.utc(2026, 1, 9, 9),
    updatedAt: _now,
    revId: revId,
    baseRevId: baseRevId,
    entries: const [],
    lunchboxes: {
      if (box != null)
        (day: DayOfWeek.tue, slot: MealSlot.lunch): Lunchbox.fromStock(
          box,
          takerIds: const [_a],
        ),
    },
  );
}

Future<Map<String, Object?>> _case(
  Future<void> Function(_App app) act, {
  Map<String, Map<String, dynamic>> seed = const {},
}) async {
  final fake = FakeFirebaseFirestore();
  await fake.doc('households/$_hid').set({
    'memberUserIds': [_a, _b],
  });
  for (final e in seed.entries) {
    await fake.doc(_boxPath(e.key)).set(e.value);
  }
  final app = _App(fake);
  await withClock(Clock.fixed(_now), () => act(app));
  return {
    'seed': [
      for (final e in seed.entries)
        {'path': _boxPath(e.key), 'data': wireValue(e.value)},
    ],
    'commits': [for (final c in app.fs.commits) c.toJson()],
  };
}

MealBox _box(String id, Map<String, dynamic> data) => MealBox.fromMap(id, data);

void main() {
  setUpAll(installFakeFieldValuePlatform);

  test(
    'the rules fixture is the writes the household boxes make today',
    () async {
      final pastAndNext = _stored(
        count: 5,
        takes: {'2026-01-05': 2, '2026-01-20': 1},
      );
      final planned = _stored(takes: {'2026-01-20': 1});
      final cases = <String, Map<String, Object?>>{
        'add': await _case(
          (app) => app.boxes.add(
            MealBox(
              id: '',
              recipeId: 'r2',
              recipeTitle: 'Linssoppa',
              location: MealBoxLocation.freezer,
              storedOn: DateTime.utc(2026, 1, 9),
              count: 3,
            ),
          ),
        ),
        'adjustCountUp': await _case(
          (app) => app.boxes.adjustCount('b1', 1),
          seed: {'b1': _stored()},
        ),
        'adjustCountDown': await _case(
          (app) => app.boxes.adjustCount('b1', -1),
          seed: {'b1': _stored()},
        ),
        'setCount': await _case(
          (app) => app.boxes.setCount('b1', 2),
          seed: {'b1': _stored()},
        ),
        'setStoredOn': await _case(
          (app) => app.boxes.setStoredOn('b1', DateTime.utc(2026, 1, 3)),
          seed: {'b1': _stored()},
        ),
        // BUT-2488: a box of swapped food, as `firestore.rules` must take it.
        'addWithSwaps': await _case(
          (app) => app.boxes.add(
            MealBox(
              id: '',
              recipeId: 'r3',
              recipeTitle: 'Sås',
              location: MealBoxLocation.fridge,
              storedOn: DateTime.utc(2026, 1, 9),
              count: 2,
              swaps: const [
                EntryVariant(
                  kind: EntryVariantKind.swap,
                  ingredientIndex: 0,
                  lineHash: '0123456789abcdef',
                  chosen: '2 dl havregrädde',
                ),
              ],
            ),
          ),
        ),
        'delete': await _case(
          (app) => app.boxes.delete('b1'),
          seed: {'b1': _stored()},
        ),
        'foldTakes': await _case(
          (app) => app.boxes.foldTakes(_box('b1', pastAndNext), ['2026-01-05']),
          seed: {'b1': pastAndNext},
        ),
        'tidyFold': await _case(
          (app) => app.boxes.tidy(
            _box('b1', pastAndNext),
            today: _now,
            emptyGrace: _grace,
          ),
          seed: {'b1': pastAndNext},
        ),
        'tidyDelete': await _case(
          (app) => app.boxes.tidy(
            _box('b1', _stored(count: 0)),
            today: _now,
            emptyGrace: _grace,
          ),
          seed: {'b1': _stored(count: 0)},
        ),
        'moveKeepingSource': await _case(
          (app) => app.boxes.move(
            _box('b1', planned),
            MealBoxLocation.freezer,
            DateTime.utc(2026, 1, 10),
          ),
          seed: {'b1': planned},
        ),
        'moveWholeBox': await _case(
          (app) => app.boxes.move(
            _box('b1', _stored()),
            MealBoxLocation.freezer,
            DateTime.utc(2026, 1, 10),
          ),
          seed: {'b1': _stored()},
        ),
        'deleteThenRestore': await _case((app) async {
          await app.boxes.delete('b1');
          await app.boxes.restore(_box('b1', planned));
        }, seed: {'b1': planned}),
        'restoreOverOwn': await _case(
          (app) => app.boxes.restore(_box('b1', _stored(by: _a))),
          seed: {'b1': _stored(by: _a)},
        ),
        'moveThenUndo': await _case((app) async {
          final original = _box('b1', planned);
          final moved = await app.boxes.move(
            original,
            MealBoxLocation.freezer,
            DateTime.utc(2026, 1, 10),
          );
          await app.boxes.undoMove(original, moved);
        }, seed: {'b1': planned}),
        'moveWholeBoxThenUndo': await _case((app) async {
          final original = _box('b1', _stored());
          final moved = await app.boxes.move(
            original,
            MealBoxLocation.freezer,
            DateTime.utc(2026, 1, 10),
          );
          await app.boxes.undoMove(original, moved);
        }, seed: {'b1': _stored()}),
        'weekTake': await _case((app) {
          final week = _week(_box('b1', _stored()), revId: 'rev-mb-1');
          return app.weeks.saveWithMealBoxTakes(
            week,
            MealBoxTake.between(null, week),
          );
        }, seed: {'b1': _stored()}),
        'weekTakeThenUntake': await _case((app) async {
          final taken = _week(_box('b1', _stored()), revId: 'rev-mb-1');
          await app.weeks.saveWithMealBoxTakes(
            taken,
            MealBoxTake.between(null, taken),
          );
          final untaken = _week(null, revId: 'rev-mb-2', baseRevId: 'rev-mb-1');
          await app.weeks.saveWithMealBoxTakes(
            untaken,
            MealBoxTake.between(taken, untaken),
          );
        }, seed: {'b1': _stored()}),
      };

      for (final e in cases.entries) {
        expect(
          e.value['commits'],
          isNotEmpty,
          reason:
              '${e.key} wrote nothing, so the rules suite would prove '
              'nothing about it',
        );
      }
      final weekTake = (cases['weekTake']!['commits']! as List).single as Map;
      expect(weekTake['kind'], 'batch');
      expect(
        (weekTake['ops']! as List).map((op) => (op as Map)['path']),
        [startsWith('households/$_hid/weeks/'), _boxPath('b1')],
        reason: 'the take rides in the week save, in one batch',
      );

      final actual = const JsonEncoder.withIndent('  ').convert({
        'householdId': _hid,
        'writers': [_a, _b],
        'cases': cases,
      });
      final file = File(_fixturePath);
      if (Platform.environment['UPDATE_HOUSEHOLD_MEAL_BOX_FIXTURE'] == '1') {
        file.writeAsStringSync('$actual\n');
      }
      expect(
        file.existsSync(),
        isTrue,
        reason:
            'Run with UPDATE_HOUSEHOLD_MEAL_BOX_FIXTURE=1 to write $_fixturePath',
      );
      expect(actual, file.readAsStringSync().trim());
    },
  );
}
