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

  Future<List<String>> storedFoods(String user, [DateTime? week]) =>
      const WeekWishStore().readFoods(user, week ?? _week);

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

  test('words for two weeks are read as the menu read them', () async {
    WeekWishes reading({required bool weeks}) => WeekWishes(
      currentUserId: () => uid,
      loadLexicon: () async => null,
      readsWeeks: () => weeks,
    );
    await onMonday(
      () => wishes().record(_week, 'två veckor utan nötter', adds: false),
    );

    for (final (:weeks, :read) in [
      (weeks: true, read: 2),
      (weeks: false, read: 1),
    ]) {
      final w = reading(weeks: weeks);
      expect((await w.of(_week)).requests.single.weeks, read);
      expect(await offersCashew(w), isFalse, reason: 'the nuts stay out');
    }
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

  group('a food taken away from the week (BUT-2674)', () {
    final salmon = wishRecipe('salmon', ingredients: const ['400 g lax']);

    Future<void> takeAway(
      WeekWishes w,
      Set<String> foods, [
      String wish = '',
    ]) => onMonday(
      () => w.record(
        _week,
        wish,
        adds: true,
        undoable: false,
        foods: foods,
      ),
    );

    Future<bool> offersSalmon(WeekWishes w, [DateTime? week]) async =>
        (await w.of(week ?? _week)).fits(salmon, MealSlot.middag);

    test('is read back in a week that had no wish', () async {
      final w = wishes();
      expect(await offersSalmon(w), isTrue, reason: 'premise');

      await takeAway(w, {'laxen'});

      expect((await w.of(_week)).foods, {'laxen'});
      expect(await offersSalmon(w), isFalse);
      expect(await offersSalmon(w, _next), isTrue, reason: 'another week');
      uid = 'bob';
      expect(await offersSalmon(w), isTrue, reason: 'another account');
    });

    test('stays when the rest is filled with no wish, goes with a '
        'replan', () async {
      final w = wishes();
      await takeAway(w, {'laxen'});

      await onMonday(() => w.record(_week, '', adds: true));
      expect(await offersSalmon(w), isFalse);

      await onMonday(() => w.record(_week, '', adds: false));
      expect(await offersSalmon(w), isTrue);
    });

    test('Ångra on a replan puts it back, though the week had no '
        'wish', () async {
      final w = wishes();
      await takeAway(w, {'laxen'});
      await onMonday(() => w.record(_week, 'vegetariskt', adds: false));
      expect(await storedFoods('alice'), isEmpty);

      await onMonday(() => w.undo(_week));

      expect(await stored('alice'), isEmpty);
      expect(await storedFoods('alice'), ['laxen']);
      expect(await offersSalmon(w), isFalse);
    });

    test('taken away after a placement it stays through its Ångra', () async {
      final w = wishes();
      await onMonday(() => w.record(_week, 'vegetariskt', adds: false));
      await takeAway(w, {'laxen'});

      await onMonday(() => w.undo(_week));

      expect(await stored('alice'), isEmpty);
      expect(await storedFoods('alice'), ['laxen']);
    });

    test('Ångra with nothing to take back leaves it', () async {
      final w = wishes();
      await takeAway(w, {'laxen'});

      await onMonday(() => w.undo(_week));

      expect(await offersSalmon(w), isFalse);
    });

    test('ten foods leave "utan nötter" in place', () async {
      final w = wishes();
      await takeAway(w, const {}, 'utan nötter');
      for (final food in const [
        'laxen', 'ansjovisen', 'tahinin', 'hummusen', 'brödet', //
        'nudlarna', 'korven', 'peston', 'tofun', 'ansjovisen', 'glassen',
      ]) {
        await takeAway(w, {food});
      }

      expect(await stored('alice'), ['utan nötter']);
      expect(await storedFoods('alice'), hasLength(10), reason: 'one per food');
      expect(await offersCashew(w), isFalse);
    });

    test('a lexicon that cannot be loaded still keeps it out', () async {
      final w = wishes(lexicon: () async => throw StateError('offline'));
      await takeAway(w, {'laxen'});

      expect(await offersSalmon(w), isFalse);
    });

    test('last week\'s are dropped also when a food is all that is written, '
        'not other accounts\' or later ones', () async {
      final past = DateTime(2026, 12, 14);
      SharedPreferences.setMockInitialValues({
        '${WeekWishStore.keyPrefix}alice_2026-12-14_foods': ['laxen'],
        '${WeekWishStore.keyPrefix}alice_2026-12-14': ['utan nötter'],
        '${WeekWishStore.keyPrefix}bob_2026-12-14_foods': ['laxen'],
        '${WeekWishStore.keyPrefix}alice_2026-12-28_foods': ['korven'],
      });

      await onMonday(
        () => const WeekWishStore().writeFoods('alice', _week, [
          'tahinin',
        ], now: _week),
      );

      expect(await storedFoods('alice', past), isEmpty);
      expect(await stored('alice', past), isEmpty);
      expect(await storedFoods('bob', past), ['laxen']);
      expect(await storedFoods('alice', _next), ['korven']);
      expect(await storedFoods('alice'), ['tahinin']);
    });
  });

  test('a week that has passed keeps its wish when its food is '
      'written', () async {
    final w = wishes();
    await withClock(
      Clock.fixed(DateTime(2026, 12, 29)),
      () => w.record(_week, 'utan nötter', adds: false, foods: {'laxen'}),
    );

    expect(await stored('alice'), ['utan nötter']);
    expect(await storedFoods('alice'), ['laxen']);
  });

  test('clearAll removes every account and nothing else', () async {
    SharedPreferences.setMockInitialValues({
      '${WeekWishStore.keyPrefix}alice_2026-12-21': ['utan nötter'],
      '${WeekWishStore.keyPrefix}alice_2026-12-21_foods': ['laxen'],
      '${WeekWishStore.keyPrefix}bob_2026-12-21': ['vegetariskt'],
      'unrelated': 'kept',
    });

    await WeekWishStore.clearAll();

    expect((await SharedPreferences.getInstance()).getKeys(), {'unrelated'});
  });
}
