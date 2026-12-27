/// BUT-2548: the two weeks one wish filled, kept on the device until they
/// are sent to the shopping list.
library;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/services/shopping/two_week_pair_store.dart';

final _monday53 = DateTime(2026, 12, 28);
final _monday01 = DateTime(2027, 1, 4);
final _monday02 = DateTime(2027, 1, 11);
final _pair = (first: _monday53, householdId: null);

void main() {
  late SharedPreferences preferences;
  late TwoWeekPairStore store;
  String? user;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    user = 'erik';
    store = TwoWeekPairStore(preferences, () => user);
  });

  void run(String name, Future<void> Function() body, {DateTime? now}) => test(
    name,
    () => withClock(Clock.fixed(now ?? DateTime(2026, 12, 30)), body),
  );

  run('each week names the other, over the new year too', () async {
    await store.write(_pair);
    expect(store.weekBeside(_monday53, householdId: null), _monday01);
    expect(store.weekBeside(_monday01, householdId: null), _monday53);
    expect(
      store.weekBeside(DateTime(2027, 1, 7, 18), householdId: null),
      _monday53,
      reason: 'any time in the week',
    );
    expect(store.weekBeside(_monday02, householdId: null), isNull);
  });

  run('a household\'s weeks are not the person\'s own, nor another '
      'household\'s', () async {
    await store.write((first: _monday53, householdId: 'h1'));
    expect(store.weekBeside(_monday53, householdId: 'h1'), _monday01);
    expect(store.weekBeside(_monday53, householdId: null), isNull);
    expect(store.weekBeside(_monday53, householdId: 'h2'), isNull);
    expect(store.forget(_monday53, householdId: 'h2'), isNull);
    expect(store.read(), (first: _monday53, householdId: 'h1'));
  });

  run('either week forgets the pair and hands it back', () async {
    for (final week in [_monday53, _monday01]) {
      await store.write(_pair);
      expect(store.forget(_monday02, householdId: null), isNull);
      expect(store.read(), _pair, reason: 'week 2 is in no pair');
      expect(store.forget(week, householdId: null), _pair);
      expect(store.read(), isNull, reason: 'at once');
      expect(preferences.getKeys(), isEmpty);
    }
  });

  run('a newer pair takes the place of the one before', () async {
    await store.write(_pair);
    await store.write((first: _monday01, householdId: null));
    expect(store.weekBeside(_monday53, householdId: null), isNull);
    expect(store.weekBeside(_monday01, householdId: null), _monday02);
  });

  test('the first week is not sent once it has ended, and the pair is gone '
      'when the second has', () async {
    await store.write(_pair);
    DateTime? beside(DateTime now) => withClock(
      Clock.fixed(now),
      () => store.weekBeside(_monday01, householdId: null),
    );
    expect(beside(DateTime(2027, 1, 3, 23, 59)), _monday53);
    expect(beside(_monday01), isNull);
    expect(withClock(Clock.fixed(_monday01), store.read), isNotNull);
    expect(
      withClock(Clock.fixed(DateTime(2027, 1, 10, 23, 59)), store.read),
      isNotNull,
    );
    expect(withClock(Clock.fixed(_monday02), store.read), isNull);
    await pumpEventQueue();
    expect(preferences.getKeys(), isEmpty);
  });

  run('one account\'s pair is not the next one\'s, and nobody signed in has '
      'none', () async {
    await store.write(_pair);
    user = 'malin';
    expect(store.read(), isNull);
    user = null;
    expect(store.read(), isNull);
    await store.write(_pair);
    user = 'erik';
    expect(store.read(), _pair);
    expect(preferences.getKeys(), hasLength(1));
  });

  run('without device storage nothing is kept, and what cannot be read is no '
      'pair', () async {
    final none = TwoWeekPairStore(null, () => 'erik');
    await none.write(_pair);
    expect(none.read(), isNull);
    expect(none.forget(_monday53, householdId: null), isNull);

    await store.write(_pair);
    for (final broken in ['', '2026-W53', '2026-W60|', 'x|h1']) {
      await preferences.setString(preferences.getKeys().single, broken);
      expect(store.read(), isNull, reason: broken);
      await pumpEventQueue();
      await store.write(_pair);
    }
  });
}
