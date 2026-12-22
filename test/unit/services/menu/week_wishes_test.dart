/// BUT-2628: the wishes each week was built from, kept on this device per
/// account.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/parser/lexicon_provider.dart';
import 'package:butlery/services/menu/week_wish_store.dart';
import 'package:butlery/services/menu/week_wishes.dart';

import '../../../test_support/week_wish_fixtures.dart';

// Monday of the week the tests stand in.
final _week = DateTime(2026, 12, 21);
final _next = DateTime(2026, 12, 28);

void main() {
  String? uid;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    uid = 'alice';
  });

  WeekWishes wishes({Future<Lexicon?> Function()? lexicon}) => WeekWishes(
    currentUserId: () => uid,
    loadLexicon: lexicon ?? () async => null,
  );

  Future<List<String>> stored(String user, [DateTime? week]) =>
      const WeekWishStore().read(user, week ?? _week);

  Future<T> onMonday<T>(Future<T> Function() body) =>
      withClock(Clock.fixed(DateTime(2026, 12, 21, 9)), body);

  Future<bool> offersCashew(WeekWishes w, [DateTime? week]) async =>
      (await w.of(week ?? _week)).fits(cashewWok(), MealSlot.middag);

  test('a recorded wish is read back and keeps the nuts out', () async {
    final w = wishes();
    await onMonday(() => w.record(_week, 'utan nötter', adds: false));

    expect(await offersCashew(w), isFalse);
    expect(await offersCashew(w, _next), isTrue, reason: 'another week');
  });

  test('any day of the week reads the same wish', () async {
    final w = wishes();
    await onMonday(() => w.record(_week, 'utan nötter', adds: false));

    expect(await offersCashew(w, DateTime(2026, 12, 27, 23)), isFalse);
  });

  test('a replan replaces and a filled rest adds', () async {
    final w = wishes();
    await onMonday(() async {
      await w.record(_week, 'utan nötter', adds: false);
      await w.record(_week, 'vegetariskt', adds: true);
      expect(await stored('alice'), ['utan nötter', 'vegetariskt']);

      await w.record(_week, 'snabbt', adds: false);
      expect(await stored('alice'), ['snabbt']);
    });
  });

  test('a replan with no wish forgets the old one, filling with none keeps '
      'it', () async {
    final w = wishes();
    await onMonday(() async {
      await w.record(_week, 'utan nötter', adds: false);
      await w.record(_week, '  ', adds: true);
      expect(await stored('alice'), ['utan nötter']);
      await w.record(_week, '', adds: false);
      expect(await stored('alice'), isEmpty);
    });
  });

  test('Ångra puts back what the week held before', () async {
    final w = wishes();
    await onMonday(() async {
      await w.record(_week, 'utan nötter', adds: false);
      await w.record(_week, 'vegetariskt', adds: false);
      await w.undo(_week);
      expect(await stored('alice'), ['utan nötter']);
    });
  });

  test('a wish typed after the placement stays through its Ångra', () async {
    final w = wishes();
    await onMonday(() => w.record(_week, 'vegetariskt', adds: false));
    await onMonday(
      () => w.record(_week, 'utan nötter', adds: true, undoable: false),
    );

    await onMonday(() => w.undo(_week));

    expect(await stored('alice'), ['utan nötter']);
  });

  test('Ångra with nothing recorded here leaves the wish', () async {
    await onMonday(() => wishes().record(_week, 'utan nötter', adds: false));

    await wishes().undo(_week);

    expect(await stored('alice'), ['utan nötter']);
  });

  test('another account reads nothing and records beside it', () async {
    final w = wishes();
    await onMonday(() => w.record(_week, 'utan nötter', adds: false));

    uid = 'bob';
    expect(await offersCashew(w), isTrue);
    await onMonday(() => w.record(_week, 'vegetariskt', adds: false));
    await w.undo(_week);

    expect(await stored('alice'), ['utan nötter']);
    expect(await stored('bob'), isEmpty);
  });

  test(
    'an account that signs out before its turn comes writes nothing',
    () async {
      final w = wishes();
      await onMonday(() {
        final waiting = w.record(_week, 'utan nötter', adds: false);
        uid = 'bob';
        return waiting;
      });

      expect(await stored('alice'), isEmpty);
      expect(await stored('bob'), isEmpty);
    },
  );

  test('signed out records nothing and reads no wish', () async {
    uid = null;
    final w = wishes();
    await onMonday(() => w.record(_week, 'utan nötter', adds: false));

    expect(await offersCashew(w), isTrue);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test('a write drops the account\'s earlier weeks, not other accounts\' or '
      'later ones', () async {
    final past = DateTime(2026, 12, 14);
    SharedPreferences.setMockInitialValues({
      '${WeekWishStore.keyPrefix}alice_2026-12-14': ['utan nötter'],
      '${WeekWishStore.keyPrefix}bob_2026-12-14': ['utan nötter'],
      '${WeekWishStore.keyPrefix}alice_2026-12-28': ['vegetariskt'],
    });

    await onMonday(() => wishes().record(_week, 'snabbt', adds: false));

    expect(await stored('alice', past), isEmpty);
    expect(await stored('bob', past), ['utan nötter']);
    expect(await stored('alice', _next), ['vegetariskt']);
  });

  test('at most seven wishes per week, the oldest dropped first', () async {
    final w = wishes();
    await onMonday(() async {
      for (var i = 1; i <= 9; i++) {
        await w.record(_week, '$i middagar', adds: true);
      }
    });

    expect(await stored('alice'), [
      for (var i = 3; i <= 9; i++) '$i middagar',
    ]);
  });

  test('a lexicon that cannot be loaded still keeps the nuts out', () async {
    final w = wishes(lexicon: () async => throw StateError('offline'));
    await onMonday(() => w.record(_week, 'utan nötter', adds: false));

    expect(await offersCashew(w), isFalse);
  });

  test('a read right after an unawaited record sees it', () async {
    final w = wishes();
    await onMonday(() async {
      final recording = w.record(_week, 'utan nötter', adds: false);
      expect(await offersCashew(w), isFalse);
      await recording;
    });
  });

  test('clearAll removes every account and nothing else', () async {
    SharedPreferences.setMockInitialValues({
      '${WeekWishStore.keyPrefix}alice_2026-12-21': ['utan nötter'],
      '${WeekWishStore.keyPrefix}bob_2026-12-21': ['vegetariskt'],
      'unrelated': 'kept',
    });

    await WeekWishStore.clearAll();

    expect((await SharedPreferences.getInstance()).getKeys(), {'unrelated'});
  });
}
