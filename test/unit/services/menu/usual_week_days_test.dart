// meny-inkop 3d: one in-memory copy of the usual week, per signed-in account.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';
import 'package:butlery/services/menu/usual_week_days.dart';

void main() {
  const store = LunchboxDaysStore();
  String? uid;
  late UsualWeekDays days;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    uid = 'a';
    days = UsualWeekDays(currentUserId: () => uid);
  });

  tearDown(() => days.dispose());

  test('before the read: every middag day and no lunchbox day', () {
    expect(days.dinnerDays, DayOfWeek.values.toSet());
    expect(days.lunchboxDays, isEmpty);
    expect(days.isLoaded, isFalse);
  });

  test('ensureLoaded reads both choices and announces them', () async {
    await store.writeDinnerDays('a', {DayOfWeek.mon, DayOfWeek.tue});
    await store.write('a', {DayOfWeek.wed});
    var calls = 0;
    days.addListener(() => calls++);

    await days.ensureLoaded();

    expect(days.dinnerDays, {DayOfWeek.mon, DayOfWeek.tue});
    expect(days.lunchboxDays, {DayOfWeek.wed});
    expect(days.isLoaded, isTrue);
    expect(calls, 1);
  });

  test('a toggle is saved for the account and shown at once', () async {
    await days.ensureLoaded();

    days.toggleDinnerDay(DayOfWeek.fri);
    days.toggleLunchboxDay(DayOfWeek.thu);
    await pumpEventQueue();

    expect(days.dinnerDays, DayOfWeek.values.toSet()..remove(DayOfWeek.fri));
    expect(await store.readDinnerDays('a'), days.dinnerDays);
    expect(await store.read('a'), {DayOfWeek.thu});
  });

  group('evenings of leftovers (BUT-2540)', () {
    test('turned off is saved, shown at once and read back', () async {
      expect(days.leftoverDinners, isTrue);
      await days.ensureLoaded();
      var calls = 0;
      days.addListener(() => calls++);

      days.setLeftoverDinners(false);
      await pumpEventQueue();

      expect(days.leftoverDinners, isFalse);
      expect(calls, 1);
      expect(await store.readLeftoverDinners('a'), isFalse);
      final next = UsualWeekDays(currentUserId: () => uid);
      addTearDown(next.dispose);
      await next.ensureLoaded();
      expect(next.leftoverDinners, isFalse);
    });

    test('a tap while the read is out wins over the stored choice', () async {
      final load = days.ensureLoaded();

      days.setLeftoverDinners(false);
      await load;

      expect(days.leftoverDinners, isFalse);
    });

    test('the next account starts with them on', () async {
      await days.ensureLoaded();
      days.setLeftoverDinners(false);
      await pumpEventQueue();

      uid = 'b';

      expect(days.leftoverDinners, isTrue);
      await days.ensureLoaded();
      expect(days.leftoverDinners, isTrue);
    });
  });

  test('a tap while the read is out wins over the stored choice', () async {
    await store.write('a', {DayOfWeek.tue});
    final load = days.ensureLoaded();

    days.toggleLunchboxDay(DayOfWeek.sun);
    await load;

    expect(days.lunchboxDays, {DayOfWeek.sun});
    expect(await store.read('a'), {DayOfWeek.sun});
  });

  test('after an account switch the next account never sees the first '
      'account\'s days', () async {
    await days.ensureLoaded();
    days.toggleDinnerDay(DayOfWeek.mon);
    days.toggleLunchboxDay(DayOfWeek.tue);
    await pumpEventQueue();

    uid = 'b';

    expect(days.dinnerDays, DayOfWeek.values.toSet());
    expect(days.lunchboxDays, isEmpty);
    await days.ensureLoaded();
    expect(days.dinnerDays, DayOfWeek.values.toSet());
    expect(days.lunchboxDays, isEmpty);
    expect(await store.read('b'), isEmpty);
  });

  test(
    'a read still out for the first account is dropped after a switch',
    () async {
      await store.write('a', {DayOfWeek.wed});
      await store.write('b', {DayOfWeek.fri});
      var calls = 0;
      days.addListener(() => calls++);
      final firstRead = days.ensureLoaded();

      uid = 'b';
      await firstRead;

      expect(calls, 0, reason: "a's read must not announce anything");
      expect(days.lunchboxDays, isEmpty, reason: "a's days must not show");
      await days.ensureLoaded();
      expect(days.lunchboxDays, {DayOfWeek.fri});
    },
  );

  test(
    "a's late read never lands in b's days once b's read has started",
    () async {
      await store.write('a', {DayOfWeek.wed});
      await store.write('b', {DayOfWeek.fri});
      final seen = <Set<DayOfWeek>>[];
      days.addListener(() => seen.add(days.lunchboxDays));
      final firstRead = days.ensureLoaded();

      uid = 'b';
      final secondRead = days.ensureLoaded();
      await Future.wait([firstRead, secondRead]);

      expect(seen, [
        {DayOfWeek.fri},
      ]);
    },
  );

  test('signed out, a toggle shows but is written nowhere', () async {
    uid = null;
    await days.ensureLoaded();

    days.toggleLunchboxDay(DayOfWeek.wed);
    await pumpEventQueue();

    expect(days.lunchboxDays, {DayOfWeek.wed});
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), isEmpty);
  });
}
