/// The reminder, step-timer and FCM services share one plugin: it is
/// initialised once, whoever asks first, and a failed attempt is retried.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/services/notifications/local_notification_tap_handler.dart';
import 'package:butlery/services/notifications/local_notifications_init.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/local_timer_notification_service.dart';

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _FakeSettings extends Fake implements InitializationSettings {}

void main() {
  late _MockPlugin plugin;
  var calls = 0;
  var failures = 0;

  setUpAll(() => registerFallbackValue(_FakeSettings()));

  setUp(() {
    plugin = _MockPlugin();
    calls = 0;
    failures = 0;
    when(
      () => plugin.initialize(
        settings: any(named: 'settings'),
        onDidReceiveNotificationResponse: any(
          named: 'onDidReceiveNotificationResponse',
        ),
      ),
    ).thenAnswer((_) async {
      calls++;
      if (failures > 0) {
        failures--;
        throw Exception('init failed');
      }
      return true;
    });
  });

  test('initialises once, for both platforms, with the shared tap handler and '
      'no permission question', () async {
    await initializeLocalNotifications(plugin);
    await initializeLocalNotifications(plugin);

    expect(calls, 1);
    final captured = verify(
      () => plugin.initialize(
        settings: captureAny(named: 'settings'),
        onDidReceiveNotificationResponse: captureAny(
          named: 'onDidReceiveNotificationResponse',
        ),
      ),
    ).captured;
    final settings = captured.first as InitializationSettings;
    expect(settings.android, isNotNull);
    expect(settings.iOS!.requestAlertPermission, isFalse);
    expect(captured.last, handleLocalNotificationTap);
  });

  test(
    'the reminder and timer services initialise it once between them',
    () async {
      final reminders = LocalReminderService(
        plugin: plugin,
        isMobileOverride: () => true,
        timezoneResolver: () async => 'Europe/Stockholm',
      );
      final timers = LocalTimerNotificationService(
        plugin: plugin,
        isMobileOverride: () => true,
      );

      await reminders.ensureReady();
      await timers.schedule(timerId: 't', duration: const Duration(minutes: 1));

      expect(calls, 1);
    },
  );

  test('a failed attempt is tried again by the next caller', () async {
    failures = 1;

    await expectLater(initializeLocalNotifications(plugin), throwsException);
    await initializeLocalNotifications(plugin);

    expect(calls, 2);
  });
}
