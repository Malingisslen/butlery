/// Hushållet del 8: the device-local record of which weeks this account has
/// settled or put away, and the last settling's Ångra record.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/repositories/interfaces/week_review_repository.dart';
import 'package:butlery/services/menu/week_review/week_review_store.dart';

void main() {
  const store = WeekReviewStore();
  final t0 = DateTime(2026, 12, 21, 9);

  WeekReviewUndo undo({
    String weekKey = '2026-W51',
    DateTime? takenAt,
    String? householdId = 'hh1',
  }) => WeekReviewUndo(
    weekKey: weekKey,
    weekStart: DateTime(2026, 12, 14),
    householdId: householdId,
    pantryHouseholdId: 'hh1',
    takenAt: takenAt ?? t0,
    takes: const [
      WeekReviewPantryTake(
        itemId: 'flour',
        amount: 2.5,
        emptiesRow: true,
        row: {'ingredientName': 'Mjöl', 'unit': 'dl', 'isStaple': true},
      ),
    ],
    cooks: const [
      {'eventId': 'wr1', 'recipeId': 'r1', 'bumped': true, 'prev': 1000},
    ],
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('undo record', () {
    test('survives a round trip with takes and cooks intact', () async {
      await withClock(Clock.fixed(t0), () async {
        await store.writeUndo('u1', undo());
        final read = await store.readUndo('u1');

        expect(read, isNotNull);
        expect(read!.weekKey, '2026-W51');
        expect(read.householdId, 'hh1');
        expect(read.pantryHouseholdId, 'hh1');
        expect(read.takenAt, t0);
        expect(read.weekStart, DateTime(2026, 12, 14));
        expect(read.takes.single.itemId, 'flour');
        expect(read.takes.single.amount, 2.5);
        expect(read.takes.single.emptiesRow, isTrue);
        expect(read.takes.single.row['ingredientName'], 'Mjöl');
        expect(read.cooks.single['eventId'], 'wr1');
        expect(read.cooks.single['bumped'], true);
        expect(read.cooks.single['prev'], 1000);
      });
    });

    test('a person\'s own week round-trips with a null household', () async {
      await withClock(Clock.fixed(t0), () async {
        await store.writeUndo('u1', undo(householdId: null));
        expect((await store.readUndo('u1'))!.householdId, isNull);
      });
    });

    test('holds no uid: the stored JSON carries no account id (K11)', () async {
      await store.writeUndo('secret-uid-123', undo());
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(
        '${WeekReviewStore.keyPrefix}undo_secret-uid-123',
      );

      expect(raw, isNotNull);
      expect(raw, isNot(contains('secret-uid-123')));
    });

    test('is readable just under three days and gone at three days, and the '
        'stale record is dropped from storage', () async {
      await store.writeUndo('u1', undo());

      final justUnder = t0
          .add(const Duration(days: 3))
          .subtract(
            const Duration(seconds: 1),
          );
      await withClock(Clock.fixed(justUnder), () async {
        expect(await store.readUndo('u1'), isNotNull);
      });

      await withClock(Clock.fixed(t0.add(const Duration(days: 3))), () async {
        expect(await store.readUndo('u1'), isNull);
      });
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('${WeekReviewStore.keyPrefix}undo_u1'),
        isNull,
      );
    });

    test('is kept per account', () async {
      await withClock(Clock.fixed(t0), () async {
        await store.writeUndo('u1', undo());
        expect(await store.readUndo('u2'), isNull);
      });
    });

    test('a corrupt record reads as none instead of throwing', () async {
      SharedPreferences.setMockInitialValues({
        '${WeekReviewStore.keyPrefix}undo_u1': '{not json',
      });
      expect(await store.readUndo('u1'), isNull);
    });

    test('clearUndo removes it', () async {
      await withClock(Clock.fixed(t0), () async {
        await store.writeUndo('u1', undo());
        await store.clearUndo('u1');
        expect(await store.readUndo('u1'), isNull);
      });
    });
  });

  group('done and hidden weeks', () {
    test('done and hidden are separate lists per account', () async {
      await store.markDone('u1', '2026-W50');
      await store.hide('u1', '2026-W51');

      expect(await store.isDone('u1', '2026-W50'), isTrue);
      expect(await store.isHidden('u1', '2026-W50'), isFalse);
      expect(await store.isHidden('u1', '2026-W51'), isTrue);
      expect(await store.isDone('u1', '2026-W51'), isFalse);
      expect(await store.isDone('u2', '2026-W50'), isFalse);
    });

    test('keeps the last four weeks, oldest dropped first', () async {
      for (var w = 44; w <= 49; w++) {
        await store.markDone('u1', '2026-W$w');
      }

      expect(await store.isDone('u1', '2026-W44'), isFalse);
      expect(await store.isDone('u1', '2026-W45'), isFalse);
      for (var w = 46; w <= 49; w++) {
        expect(await store.isDone('u1', '2026-W$w'), isTrue, reason: 'W$w');
      }
    });

    test(
      'marking the same week twice does not push another week out',
      () async {
        for (var w = 46; w <= 49; w++) {
          await store.markDone('u1', '2026-W$w');
        }
        await store.markDone('u1', '2026-W49');
        await store.markDone('u1', '2026-W49');

        expect(await store.isDone('u1', '2026-W46'), isTrue);
      },
    );

    test('hidden weeks are trimmed the same way', () async {
      for (var w = 44; w <= 49; w++) {
        await store.hide('u1', '2026-W$w');
      }
      expect(await store.isHidden('u1', '2026-W44'), isFalse);
      expect(await store.isHidden('u1', '2026-W49'), isTrue);
    });
  });

  group('forget (a settling the server refused late)', () {
    test('reopens the week and drops the undo record of THAT week', () async {
      await withClock(Clock.fixed(t0), () async {
        await store.markDone('u1', '2026-W51');
        await store.markDone('u1', '2026-W50');
        await store.writeUndo('u1', undo());

        await store.forget('u1', '2026-W51');

        expect(await store.isDone('u1', '2026-W51'), isFalse);
        expect(await store.isDone('u1', '2026-W50'), isTrue);
        expect(await store.readUndo('u1'), isNull);
      });
    });

    test('leaves an undo record of another week alone', () async {
      await withClock(Clock.fixed(t0), () async {
        await store.writeUndo('u1', undo(weekKey: '2026-W50'));

        await store.forget('u1', '2026-W51');

        expect((await store.readUndo('u1'))!.weekKey, '2026-W50');
      });
    });
  });

  group('band', () {
    test('is returned only for the week it was set for', () async {
      final until = t0.add(const Duration(days: 3));
      await store.setBand('u1', '2026-W51', until, groceriesTaken: true);

      expect(await store.band('u1', '2026-W51'), (
        until: until,
        groceriesTaken: true,
      ));
      expect(await store.band('u1', '2026-W50'), isNull);
      expect(await store.band('u2', '2026-W51'), isNull);
    });
  });

  group('clearAll (sign-out and account deletion)', () {
    test(
      'removes every account\'s week-review keys and nothing else',
      () async {
        await store.markDone('u1', '2026-W51');
        await store.hide('u2', '2026-W51');
        await store.writeUndo('u1', undo());
        await store.setBand('u2', '2026-W51', t0);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('unrelated', 'keep');

        await WeekReviewStore.clearAll();

        expect(
          prefs.getKeys().where((k) => k.startsWith(WeekReviewStore.keyPrefix)),
          isEmpty,
        );
        expect(prefs.getString('unrelated'), 'keep');
        expect(await store.isDone('u1', '2026-W51'), isFalse);
      },
    );
  });
}
