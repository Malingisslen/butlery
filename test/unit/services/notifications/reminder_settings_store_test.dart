import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';

void main() {
  const store = ReminderSettingsStore();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'nothing saved reads the defaults: off, Sunday 18:00, no offer shown',
    () async {
      final settings = await store.read('u1');

      expect(settings.planningEnabled, isFalse);
      expect(settings.weekday, DateTime.sunday);
      expect(settings.hour, 18);
      expect(settings.minute, 0);
      expect(settings.offerShown, isFalse);
    },
  );

  test('a saved choice reads back', () async {
    const saved = ReminderSettings(
      planningEnabled: true,
      weekday: DateTime.friday,
      hour: 7,
      minute: 45,
      offerShown: true,
    );

    await store.write('u1', saved);

    expect(await store.read('u1'), saved);
  });

  test('another account reads nothing', () async {
    await store.write('u1', const ReminderSettings(planningEnabled: true));

    expect(await store.read('u2'), const ReminderSettings());
  });

  test(
    'a damaged record reads the defaults and an impossible time is mended',
    () async {
      SharedPreferences.setMockInitialValues({
        '${ReminderSettingsStore.settingsKeyPrefix}u1': 'not json',
        '${ReminderSettingsStore.settingsKeyPrefix}u2':
            '{"planningEnabled":true,"weekday":9,"hour":31,"minute":-4}',
      });

      expect(await store.read('u1'), const ReminderSettings());
      final mended = await store.read('u2');
      expect(mended.planningEnabled, isTrue);
      expect(mended.weekday, DateTime.sunday);
      expect(mended.hour, 18);
      expect(mended.minute, 0);
    },
  );

  test('planned weeks and the checked week are kept per account', () async {
    await store.writePlannedWeeks('u1', {'2026-12-28', '2026-12-21'});
    await store.writeCheckedWeek('u1', '2026-12-21');

    expect(await store.readPlannedWeeks('u1'), {'2026-12-21', '2026-12-28'});
    expect(await store.readCheckedWeek('u1'), '2026-12-21');
    expect(await store.readPlannedWeeks('u2'), isEmpty);
    expect(await store.readCheckedWeek('u2'), isNull);
  });

  test('clearAll removes every account and leaves other keys alone', () async {
    SharedPreferences.setMockInitialValues({'unrelated': 'keep'});
    await store.write('u1', const ReminderSettings(planningEnabled: true));
    await store.write('u2', const ReminderSettings(offerShown: true));
    await store.writePlannedWeeks('u1', {'2026-12-21'});
    await store.writeCheckedWeek('u2', '2026-12-21');

    await ReminderSettingsStore.clearAll();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'unrelated'});
  });
}
