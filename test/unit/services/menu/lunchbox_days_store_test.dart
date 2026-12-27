// The weekdays a person wants lunchboxes on are kept per account on this
// device only.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/menu/weekly_menu_plan.dart';
import 'package:butlery/services/menu/lunchbox_days_store.dart';

void main() {
  const store = LunchboxDaysStore();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'what was written for an account reads back, whatever the order',
    () async {
      await store.write('u-1', {DayOfWeek.fri, DayOfWeek.mon, DayOfWeek.wed});

      expect(await store.read('u-1'), {
        DayOfWeek.mon,
        DayOfWeek.wed,
        DayOfWeek.fri,
      });
    },
  );

  test('another account on the same phone reads nothing', () async {
    await store.write('u-1', {DayOfWeek.mon});

    expect(await store.read('u-2'), isEmpty);
    expect(await store.read('u-1'), {DayOfWeek.mon});
  });

  test('writing an empty choice replaces an earlier one', () async {
    await store.write('u-1', {DayOfWeek.mon});
    await store.write('u-1', {});

    expect(await store.read('u-1'), isEmpty);
  });

  test(
    'an unknown day name in storage is ignored, the known ones kept',
    () async {
      SharedPreferences.setMockInitialValues({
        '${LunchboxDaysStore.keyPrefix}u-1': ['tue', 'someday'],
      });

      expect(await store.read('u-1'), {DayOfWeek.tue});
    },
  );

  test('clearAll removes every account but leaves other keys alone', () async {
    await store.write('u-1', {DayOfWeek.mon});
    await store.write('u-2', {DayOfWeek.tue});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('unrelated', 'kept');

    await LunchboxDaysStore.clearAll();

    expect(await store.read('u-1'), isEmpty);
    expect(await store.read('u-2'), isEmpty);
    expect(prefs.getString('unrelated'), 'kept');
  });

  group('evenings of leftovers (BUT-2540)', () {
    test('wanted until the account turns them off', () async {
      expect(await store.readLeftoverDinners('u-1'), isTrue);

      await store.writeLeftoverDinners('u-1', false);

      expect(await store.readLeftoverDinners('u-1'), isFalse);
      expect(await store.readLeftoverDinners('u-2'), isTrue);
    });

    test('clearAll forgets the choice', () async {
      await store.writeLeftoverDinners('u-1', false);

      await LunchboxDaysStore.clearAll();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });

  group('middag days (meny-inkop 3d)', () {
    test('nothing saved means every day', () async {
      expect(await store.readDinnerDays('u-1'), DayOfWeek.values.toSet());
    });

    test(
      'a saved empty choice stays empty, apart from nothing saved',
      () async {
        await store.writeDinnerDays('u-1', {});

        expect(await store.readDinnerDays('u-1'), isEmpty);
        expect(await store.readDinnerDays('u-2'), DayOfWeek.values.toSet());
      },
    );

    test('kept apart from the lunchbox days of the same account', () async {
      await store.writeDinnerDays('u-1', {DayOfWeek.mon, DayOfWeek.tue});
      await store.write('u-1', {DayOfWeek.fri});

      expect(await store.readDinnerDays('u-1'), {
        DayOfWeek.mon,
        DayOfWeek.tue,
      });
      expect(await store.read('u-1'), {DayOfWeek.fri});
    });

    test('clearAll removes them too', () async {
      await store.writeDinnerDays('u-1', {DayOfWeek.mon});

      await LunchboxDaysStore.clearAll();

      expect(await store.readDinnerDays('u-1'), DayOfWeek.values.toSet());
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
    });
  });
}
