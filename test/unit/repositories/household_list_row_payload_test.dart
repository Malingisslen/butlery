/// The documents the household's shared shopping list is written as (del 4).
library;

import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:butlery/models/unified/shopping_item_origin.dart';
import 'package:butlery/models/unified/shopping_weeks.dart';
import 'package:butlery/models/unified/unified_shopping_item.dart';
import 'package:butlery/repositories/firebase/modules/household_list_row_payload.dart';

import '../../test_support/fake_field_value_platform.dart';

const _a = 'adult-a';
const _b = 'adult-b';
final _now = DateTime.utc(2026, 12, 16, 12);

UnifiedShoppingItem _item({
  String id = 'row-1',
  bool bought = false,
  String? addedBy,
  String? purchasedBy,
  String? assignedTo,
  ShoppingItemOrigins? origins,
}) => UnifiedShoppingItem(
  id: id,
  name: 'Mjölk',
  amount: 1,
  unit: 'l',
  bought: bought,
  addedByUserId: addedBy,
  addedByDisplayName: addedBy == null ? null : 'Namn $addedBy',
  addedAt: addedBy == null ? null : DateTime.utc(2026, 12, 15, 8),
  purchasedByUserId: purchasedBy,
  purchasedByDisplayName: purchasedBy == null ? null : 'Namn $purchasedBy',
  assignedToUserId: assignedTo,
  assignedToDisplayName: assignedTo == null ? null : 'Tilldelad',
  assignedAt: assignedTo == null ? null : DateTime.utc(2026, 12, 15, 9),
  origins: origins,
);

Object? _jsonSafe(Object? value) {
  if (value is Timestamp) {
    return {'__timestamp': value.toDate().toUtc().toIso8601String()};
  }
  if (value is FieldValue) return {'__serverTimestamp': true};
  if (value is List) return value.map(_jsonSafe).toList();
  if (value is Map) {
    return {
      for (final e in value.entries) e.key.toString(): _jsonSafe(e.value),
    };
  }
  return value;
}

void main() {
  setUpAll(installFakeFieldValuePlatform);

  group('added', () {
    test('a new row names the writer as its creator', () {
      final payload = HouseholdListRowPayload.added(
        _item(addedBy: _a),
        writer: _b,
        writerName: 'Namn $_b',
        exists: false,
        now: _now,
      );

      expect(payload['addedByUserId'], _b);
      expect(payload['addedByDisplayName'], 'Namn $_b');
    });

    test('a row the server holds keeps its stored creator', () {
      final payload = HouseholdListRowPayload.added(
        _item(addedBy: _a),
        writer: _b,
        writerName: 'Namn $_b',
        exists: true,
        now: _now,
      );

      expect(payload['addedByUserId'], _a);
    });

    test('every payload is server-stamped and carries no claim, even when '
        'the item had one', () {
      final claimed = _item(addedBy: _a, assignedTo: _a);
      final payloads = [
        HouseholdListRowPayload.added(
          claimed,
          writer: _b,
          writerName: null,
          exists: false,
          now: _now,
        ),
        HouseholdListRowPayload.added(
          claimed,
          writer: _b,
          writerName: null,
          exists: true,
          now: _now,
        ),
        HouseholdListRowPayload.row(claimed, writer: _b, exists: true),
        HouseholdListRowPayload.changed(
          claimed,
          writer: _b,
          writerName: null,
          stored: claimed,
          now: _now,
        ).payload,
      ];

      for (final payload in payloads) {
        expect(payload['updatedAt'], FieldValue.serverTimestamp());
        expect(payload['assignedToUserId'], isNull);
        expect(payload['assignedToDisplayName'], isNull);
        expect(payload['assignedAt'], isNull);
        expect(payload.containsKey('assignedToUserId'), isTrue);
      }
    });
  });

  group('changed', () {
    test('ticking a stored unticked row names the writer as the buyer', () {
      final stored = _item(addedBy: _a);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(bought: true),
        writer: _b,
        writerName: 'Namn $_b',
        stored: stored,
        now: _now,
      );

      expect(result.ticking, isTrue);
      expect(result.payload['bought'], isTrue);
      expect(result.payload['purchasedByUserId'], _b);
      expect(result.payload['purchasedByDisplayName'], 'Namn $_b');
      expect(result.payload['addedByUserId'], _a);
    });

    test('unticking clears the buyer and is not a tick', () {
      final stored = _item(addedBy: _a, bought: true, purchasedBy: _b);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(bought: false),
        writer: _a,
        writerName: 'Namn $_a',
        stored: stored,
        now: _now,
      );

      expect(result.ticking, isFalse);
      expect(result.payload['bought'], isFalse);
      expect(result.payload['purchasedByUserId'], isNull);
      expect(result.payload['purchasedByDisplayName'], isNull);
      expect(result.payload['purchasedAt'], isNull);
    });

    test('a plain edit keeps the stored buyer and names the editor', () {
      final stored = _item(addedBy: _a, bought: true, purchasedBy: _a);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(note: 'ekologisk'),
        writer: _b,
        writerName: 'Namn $_b',
        stored: stored,
        now: _now,
      );

      expect(result.ticking, isFalse);
      expect(result.payload['purchasedByUserId'], _a);
      expect(result.payload['lastModifiedByUserId'], _b);
      expect(result.payload['note'], 'ekologisk');
    });

    test('a content edit against `before` keeps that earlier version as '
        '`previous`', () {
      final stored = _item(addedBy: _a);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(name: 'Havremjölk'),
        writer: _b,
        writerName: 'Namn $_b',
        stored: stored,
        before: stored,
        now: _now,
      );

      final previous = result.payload['previous']! as Map;
      expect(previous['name'], 'Mjölk');
      expect(previous['at'], Timestamp.fromDate(_now));
      expect(result.payload['name'], 'Havremjölk');
    });

    test('a content edit by B of a row A ticked keeps A as the buyer and '
        'still keeps `previous`', () {
      final stored = _item(addedBy: _a, bought: true, purchasedBy: _a);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(note: 'ekologisk'),
        writer: _b,
        writerName: 'Namn $_b',
        stored: stored,
        before: stored,
        now: _now,
      );

      expect(result.ticking, isFalse);
      expect(result.payload['purchasedByUserId'], _a);
      expect(result.payload['purchasedByDisplayName'], 'Namn $_a');
      expect(result.payload['lastModifiedByUserId'], _b);
      expect(result.payload['previous'], isA<Map>());
    });

    test('a tick against `before` leaves `previous` out', () {
      final stored = _item(addedBy: _a);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(bought: true),
        writer: _b,
        writerName: 'Namn $_b',
        stored: stored,
        before: stored,
        now: _now,
      );

      expect(result.ticking, isTrue);
      expect(result.payload.containsKey('previous'), isFalse);
    });

    test('an untick against `before` leaves `previous` out', () {
      final stored = _item(addedBy: _a, bought: true, purchasedBy: _b);
      final result = HouseholdListRowPayload.changed(
        stored.copyWith(bought: false),
        writer: _a,
        writerName: 'Namn $_a',
        stored: stored,
        before: stored,
        now: _now,
      );

      expect(result.payload.containsKey('previous'), isFalse);
    });

    test('`before` with no stored row is an add: writer as creator, no '
        '`previous`, not a tick', () {
      final before = _item(addedBy: _a);
      final result = HouseholdListRowPayload.changed(
        before.copyWith(name: 'Havremjölk', bought: true),
        writer: _b,
        writerName: 'Namn $_b',
        stored: null,
        before: before,
        now: _now,
      );

      expect(result.ticking, isFalse);
      expect(result.payload['addedByUserId'], _b);
      expect(result.payload.containsKey('previous'), isFalse);
    });

    test('a write against a row the server shows none of is an add by the '
        'writer, and not a tick', () {
      final result = HouseholdListRowPayload.changed(
        _item(addedBy: _a, bought: true),
        writer: _b,
        writerName: 'Namn $_b',
        stored: null,
        now: _now,
      );

      expect(result.payload['addedByUserId'], _b);
      expect(result.ticking, isFalse);
    });
  });

  group('generated', () {
    test('never touches what a person decides: bought, buyer or creator', () {
      final payload = HouseholdListRowPayload.generated(
        _item(
          addedBy: _a,
          bought: true,
          purchasedBy: _b,
          origins: ShoppingItemOrigins.of(const []).withWeek('2026-W51'),
        ),
      );

      expect(payload.keys, isNot(contains('bought')));
      expect(payload.keys, isNot(contains('addedByUserId')));
      expect(
        payload.keys.where((k) => k.startsWith('purchasedBy')),
        isEmpty,
      );
      expect((payload['origins']! as Map)['week'], '2026-W51');
      expect(payload['updatedAt'], FieldValue.serverTimestamp());
    });
  });

  test('a last week that comes off is written as null, since the write is '
      'merged into the stored row (BUT-2548)', () {
    Map<Object?, Object?> originsOf({String? lastWeek, bool alone = false}) =>
        HouseholdListRowPayload.generated(
              _item(
                origins: ShoppingItemOrigins.of(const []).withWeeks(
                  week: '2026-W53',
                  lastWeek: lastWeek,
                  sent: alone ? null : ShoppingWeeks.of('2026-W53', '2027-W01'),
                ),
              ),
            )['origins']!
            as Map;

    expect(originsOf(lastWeek: '2027-W01')['lastWeek'], '2027-W01');
    expect(originsOf(), containsPair('lastWeek', null));
    expect(originsOf(alone: true).keys, isNot(contains('lastWeek')));
  });

  group('generatedId', () {
    test('is the same on every call and differs by week, source and key', () {
      final id = HouseholdListRowPayload.generatedId(
        '2026-W51',
        'plan',
        'mjölk',
      );

      expect(id, startsWith('hh-'));
      expect(
        HouseholdListRowPayload.generatedId('2026-W51', 'plan', 'mjölk'),
        id,
      );
      expect(
        HouseholdListRowPayload.generatedId('2026-W52', 'plan', 'mjölk'),
        isNot(id),
      );
      expect(
        HouseholdListRowPayload.generatedId('2026-W51', 'recipe', 'mjölk'),
        isNot(id),
      );
      expect(
        HouseholdListRowPayload.generatedId('2026-W51', 'plan', 'smör'),
        isNot(id),
      );
    });
  });

  // The rules test (`functions/src/__tests__/household-list-rules.test.ts`
  // style) sends these payloads to the emulator. Pinned here so the two
  // cannot drift: run with UPDATE_HOUSEHOLD_LIST_FIXTURE=1 to rewrite it
  // after a payload change.
  test('the rules fixture is the payloads the household list writes today', () {
    final cases = withClock(Clock.fixed(_now), () {
      final stored = _item(addedBy: _a);
      final weekRow = _item(
        id: 'hh-fixture',
        origins: ShoppingItemOrigins.of(const []).withWeek('2026-W51'),
      );
      return <String, ({Map<String, dynamic> payload, bool merge})>{
        'addByAdultA': (
          payload: HouseholdListRowPayload.added(
            _item(),
            writer: _a,
            writerName: 'Namn $_a',
            exists: false,
            now: _now,
          ),
          merge: false,
        ),
        'editByAdultBOfAdultAsRow': (
          payload: HouseholdListRowPayload.changed(
            stored.copyWith(note: 'ekologisk'),
            writer: _b,
            writerName: 'Namn $_b',
            stored: stored,
            now: _now,
          ).payload,
          merge: false,
        ),
        'tickByAdultBOfAdultAsRow': (
          payload: HouseholdListRowPayload.changed(
            stored.copyWith(bought: true),
            writer: _b,
            writerName: 'Namn $_b',
            stored: stored,
            now: _now,
          ).payload,
          merge: false,
        ),
        'untickByAdultAOfRowAdultBTicked': (
          payload: HouseholdListRowPayload.changed(
            _item(
              addedBy: _a,
              bought: true,
              purchasedBy: _b,
            ).copyWith(bought: false),
            writer: _a,
            writerName: 'Namn $_a',
            stored: _item(addedBy: _a, bought: true, purchasedBy: _b),
            now: _now,
          ).payload,
          merge: false,
        ),
        'syncCreatesWeekRow': (
          payload: HouseholdListRowPayload.added(
            weekRow,
            writer: _a,
            writerName: 'Namn $_a',
            exists: false,
            now: _now,
          ),
          merge: false,
        ),
        'syncUpdatesWeekRow': (
          payload: HouseholdListRowPayload.generated(weekRow),
          merge: true,
        ),
      };
    });
    final expected = const JsonEncoder.withIndent('  ').convert({
      for (final e in cases.entries)
        e.key: {'payload': _jsonSafe(e.value.payload), 'merge': e.value.merge},
    });
    final file = File(
      'functions/src/__tests__/fixtures/household-list-writes.json',
    );
    if (Platform.environment['UPDATE_HOUSEHOLD_LIST_FIXTURE'] == '1') {
      file.writeAsStringSync('$expected\n');
    }

    expect(file.readAsStringSync(), '$expected\n');
  });
}
