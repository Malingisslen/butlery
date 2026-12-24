import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_notification_tap_handler.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/reminder_schedule.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _FakeInitializationSettings extends Fake
    implements InitializationSettings {}

class _FakeNotificationDetails extends Fake implements NotificationDetails {}

class _FakeTZDateTime extends Fake implements tz.TZDateTime {}

class _Scheduled {
  _Scheduled(this.id, this.at, this.payload, this.mode);
  final int id;
  final tz.TZDateTime at;
  final String? payload;
  final AndroidScheduleMode mode;
}

void main() {
  const sunday18 = ReminderSettings(planningEnabled: true);
  // Wednesday 2026-12-16 09:00 in Stockholm.
  final wednesday = DateTime.utc(2026, 12, 16, 8);
  // Friday 2026-12-18 20:00 in Stockholm: Sunday 18:00 is 46 hours away.
  final fridayEvening = DateTime.utc(2026, 12, 18, 19);

  late _MockPlugin plugin;
  late List<_Scheduled> scheduled;
  late List<int> cancelled;
  late List<PendingNotificationRequest> pending;

  setUpAll(() {
    registerFallbackValue(_FakeInitializationSettings());
    registerFallbackValue(_FakeNotificationDetails());
    registerFallbackValue(_FakeTZDateTime());
    registerFallbackValue(AndroidScheduleMode.inexactAllowWhileIdle);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    plugin = _MockPlugin();
    scheduled = [];
    cancelled = [];
    pending = [];
    when(
      () => plugin.initialize(
        settings: any(named: 'settings'),
        onDidReceiveNotificationResponse: any(
          named: 'onDidReceiveNotificationResponse',
        ),
        onDidReceiveBackgroundNotificationResponse: any(
          named: 'onDidReceiveBackgroundNotificationResponse',
        ),
      ),
    ).thenAnswer((_) async => true);
    when(
      () => plugin.zonedSchedule(
        id: any(named: 'id'),
        scheduledDate: any(named: 'scheduledDate'),
        notificationDetails: any(named: 'notificationDetails'),
        androidScheduleMode: any(named: 'androidScheduleMode'),
        title: any(named: 'title'),
        body: any(named: 'body'),
        payload: any(named: 'payload'),
        matchDateTimeComponents: any(named: 'matchDateTimeComponents'),
      ),
    ).thenAnswer((inv) async {
      scheduled.add(
        _Scheduled(
          inv.namedArguments[#id] as int,
          inv.namedArguments[#scheduledDate] as tz.TZDateTime,
          inv.namedArguments[#payload] as String?,
          inv.namedArguments[#androidScheduleMode] as AndroidScheduleMode,
        ),
      );
    });
    when(
      () => plugin.cancel(
        id: any(named: 'id'),
        tag: any(named: 'tag'),
      ),
    ).thenAnswer((inv) async => cancelled.add(inv.namedArguments[#id] as int));
    when(
      () => plugin.pendingNotificationRequests(),
    ).thenAnswer((_) async => pending);
  });

  LocalReminderService build({
    bool mobile = true,
    Future<String> Function()? timezone,
    Future<bool> Function()? permission,
  }) => LocalReminderService(
    plugin: plugin,
    isMobileOverride: () => mobile,
    timezoneResolver: timezone ?? () async => 'Europe/Stockholm',
    permissionRequester: permission,
  );

  Future<T> at<T>(DateTime now, Future<T> Function() body) =>
      withClock(Clock.fixed(now), body);

  group('reschedule', () {
    test(
      'queues the next four Sundays with one id and payload per week',
      () async {
        final service = build();

        await at(wednesday, () => service.reschedule('u1', sunday18));

        expect(scheduled, hasLength(4));
        expect(scheduled.map((s) => s.payload), [
          'local:planning:2026-12-21|u1',
          'local:planning:2026-12-28|u1',
          'local:planning:2027-01-04|u1',
          'local:planning:2027-01-11|u1',
        ]);
        expect(scheduled.map((s) => s.id).toSet(), hasLength(4));
        expect(
          scheduled.every(
            (s) => s.mode == AndroidScheduleMode.inexactAllowWhileIdle,
          ),
          isTrue,
        );
        // 18:00 in Stockholm in December is 17:00 UTC: the phone's zone was set.
        expect(scheduled.first.at.toUtc(), DateTime.utc(2026, 12, 20, 17));
        expect(scheduled.first.at.location.name, 'Europe/Stockholm');
      },
    );

    test(
      'cancels earlier planning reminders but not other notifications',
      () async {
        pending = [
          const PendingNotificationRequest(
            5,
            't',
            'b',
            'local:planning:2026-12-14',
          ),
          const PendingNotificationRequest(6, 't', 'b', 'recipe:abc'),
          const PendingNotificationRequest(7, 't', 'b', null),
        ];
        final service = build();

        await at(wednesday, () => service.reschedule('u1', sunday18));

        expect(cancelled, [5]);
      },
    );

    test('with the reminder off it cancels and schedules nothing', () async {
      pending = [
        const PendingNotificationRequest(
          5,
          't',
          'b',
          'local:planning:2026-12-14',
        ),
      ];
      final service = build();

      await at(
        wednesday,
        () => service.reschedule('u1', const ReminderSettings()),
      );

      expect(cancelled, [5]);
      expect(scheduled, isEmpty);
    });

    test('leaves out a week this device already planned', () async {
      final service = build();
      await at(
        wednesday,
        () => service.cancelWeek('u1', DateTime(2026, 12, 28)),
      );
      scheduled.clear();

      await at(wednesday, () => service.reschedule('u1', sunday18));

      expect(scheduled.map((s) => s.payload), [
        'local:planning:2026-12-21|u1',
        'local:planning:2027-01-04|u1',
        'local:planning:2027-01-11|u1',
      ]);
    });

    test('saveSettings stores the choice and schedules it', () async {
      final service = build();

      await at(
        wednesday,
        () => service.saveSettings(
          'u1',
          sunday18.copyWith(weekday: DateTime.friday, hour: 7),
        ),
      );

      expect(
        await const ReminderSettingsStore().read('u1'),
        sunday18.copyWith(weekday: DateTime.friday, hour: 7),
      );
      expect(scheduled.first.payload, 'local:planning:2026-12-21|u1');
      expect(scheduled.first.at.weekday, DateTime.friday);
      expect(scheduled.first.at.hour, 7);
    });
  });

  group('cancelWeek and cancelAll', () {
    test('cancelWeek cancels that week\'s id and remembers it', () async {
      final service = build();

      await at(
        wednesday,
        () => service.cancelWeek('u1', DateTime(2026, 12, 21)),
      );

      expect(cancelled, [
        PlanningReminderSchedule.idFor(DateTime(2026, 12, 21)),
      ]);
      expect(
        await const ReminderSettingsStore().readPlannedWeeks('u1'),
        {'2026-12-21'},
      );
    });

    test('a week that has passed is forgotten the next time', () async {
      await const ReminderSettingsStore().writePlannedWeeks('u1', {
        '2026-11-02',
      });
      final service = build();

      await at(
        wednesday,
        () => service.cancelWeek('u1', DateTime(2026, 12, 21)),
      );

      expect(
        await const ReminderSettingsStore().readPlannedWeeks('u1'),
        {'2026-12-21'},
      );
    });

    test('cancelAll removes every planning reminder', () async {
      pending = [
        const PendingNotificationRequest(
          1,
          't',
          'b',
          'local:planning:2026-12-21',
        ),
        const PendingNotificationRequest(
          2,
          't',
          'b',
          'local:planning:2026-12-28',
        ),
      ];

      await build().cancelAll();

      expect(cancelled, [1, 2]);
    });

    test(
      'a saved week announced by the menu service drops its reminder',
      () async {
        final service = build();
        final weeks = StreamController<DateTime>.broadcast();
        addTearDown(weeks.close);

        await at(wednesday, () async {
          service.followPlannedWeeks(weeks.stream, userId: () => 'u1');
          weeks.add(DateTime(2026, 12, 21));
          await pumpEventQueue();
        });

        expect(cancelled, [
          PlanningReminderSchedule.idFor(DateTime(2026, 12, 21)),
        ]);
        await service.dispose();
      },
    );
  });

  group('syncOnStart', () {
    Future<void> save() => const ReminderSettingsStore().write('u1', sunday18);

    test(
      'reads the coming week once when the reminder is within 48 hours',
      () async {
        await save();
        final asked = <DateTime>[];
        final service = build();

        Future<bool?> weekHasMenu(DateTime week) async {
          asked.add(week);
          return false;
        }

        await at(
          fridayEvening,
          () => service.syncOnStart(
            'u1',
            enabled: true,
            weekHasMenu: weekHasMenu,
          ),
        );
        await at(
          fridayEvening,
          () => service.syncOnStart(
            'u1',
            enabled: true,
            weekHasMenu: weekHasMenu,
          ),
        );

        expect(asked.map(PlanningReminderSchedule.dateKey), ['2026-12-21']);
        expect(scheduled, hasLength(8));
      },
    );

    test('a week that already has a menu loses its reminder', () async {
      await save();
      final service = build();

      await at(
        fridayEvening,
        () => service.syncOnStart(
          'u1',
          enabled: true,
          weekHasMenu: (_) async => true,
        ),
      );

      expect(scheduled.map((s) => s.payload), [
        'local:planning:2026-12-28|u1',
        'local:planning:2027-01-04|u1',
        'local:planning:2027-01-11|u1',
      ]);
    });

    test(
      'does not read when the reminder is further than 48 hours away',
      () async {
        await save();
        var asked = 0;
        final service = build();

        await at(
          wednesday,
          () => service.syncOnStart(
            'u1',
            enabled: true,
            weekHasMenu: (_) async {
              asked++;
              return false;
            },
          ),
        );

        expect(asked, 0);
        expect(scheduled, hasLength(4));
      },
    );

    test(
      'a read that failed is not remembered and the reminder stays',
      () async {
        await save();
        var asked = 0;
        final service = build();
        Future<bool?> failing(DateTime _) async {
          asked++;
          return null;
        }

        await at(
          fridayEvening,
          () => service.syncOnStart('u1', enabled: true, weekHasMenu: failing),
        );
        await at(
          fridayEvening,
          () => service.syncOnStart('u1', enabled: true, weekHasMenu: failing),
        );

        expect(asked, 2);
        expect(scheduled.first.payload, 'local:planning:2026-12-21|u1');
      },
    );

    test('the switch off cancels everything and never reads', () async {
      await save();
      pending = [
        const PendingNotificationRequest(
          1,
          't',
          'b',
          'local:planning:2026-12-21',
        ),
      ];
      var asked = 0;

      await at(
        fridayEvening,
        () => build().syncOnStart(
          'u1',
          enabled: false,
          weekHasMenu: (_) async {
            asked++;
            return false;
          },
        ),
      );

      expect(cancelled, [1]);
      expect(scheduled, isEmpty);
      expect(asked, 0);
    });

    test('an account that never turned it on gets nothing scheduled', () async {
      await at(
        wednesday,
        () => build().syncOnStart(
          'u1',
          enabled: true,
          weekHasMenu: (_) async => false,
        ),
      );

      expect(scheduled, isEmpty);
    });

    test('never goes past four weeks, however many starts', () async {
      await save();
      final service = build();

      for (var i = 0; i < 3; i++) {
        await at(
          wednesday,
          () => service.syncOnStart(
            'u1',
            enabled: true,
            weekHasMenu: (_) async => false,
          ),
        );
      }

      expect(scheduled, hasLength(12));
      expect(
        scheduled.map((s) => s.id).toSet(),
        hasLength(4),
        reason: 'the same four ids every time, so each start replaces them',
      );
    });
  });

  group('platform', () {
    test('on web and desktop nothing touches the plugin', () async {
      final service = build(mobile: false);

      await service.reschedule('u1', sunday18);
      await service.cancelAll();
      await service.cancelWeek('u1', DateTime(2026, 12, 21));
      await service.syncOnStart(
        'u1',
        enabled: true,
        weekHasMenu: (_) async => false,
      );

      expect(await service.requestPermission(), isFalse);
      expect(await service.launchPayload(), isNull);
      expect(service.isSupported, isFalse);
      verifyZeroInteractions(plugin);
    });

    test(
      'the plugin is initialised once with the shared tap handler',
      () async {
        final service = build();

        await service.ensureReady();
        await service.ensureReady();
        await service.reschedule('u1', sunday18);

        final captured = verify(
          () => plugin.initialize(
            settings: any(named: 'settings'),
            onDidReceiveNotificationResponse: captureAny(
              named: 'onDidReceiveNotificationResponse',
            ),
            onDidReceiveBackgroundNotificationResponse: any(
              named: 'onDidReceiveBackgroundNotificationResponse',
            ),
          ),
        ).captured;
        expect(captured, hasLength(1));
        expect(captured.single, same(handleLocalNotificationTap));
      },
    );

    test('falls back to UTC when the phone\'s zone cannot be read', () async {
      final service = build(timezone: () async => throw StateError('no zone'));

      await service.ensureReady();

      expect(tz.local, same(tz.UTC));
    });

    test('falls back to UTC for a zone the database does not know', () async {
      final service = build(timezone: () async => 'Mars/Olympus');

      await service.ensureReady();

      expect(tz.local, same(tz.UTC));
    });

    test('uses the phone\'s zone when it is known', () async {
      final service = build(timezone: () async => 'Europe/Stockholm');

      await service.ensureReady();

      expect(tz.local.name, 'Europe/Stockholm');
    });

    test(
      'a plugin that fails to initialise does not stop scheduling',
      () async {
        when(
          () => plugin.initialize(
            settings: any(named: 'settings'),
            onDidReceiveNotificationResponse: any(
              named: 'onDidReceiveNotificationResponse',
            ),
            onDidReceiveBackgroundNotificationResponse: any(
              named: 'onDidReceiveBackgroundNotificationResponse',
            ),
          ),
        ).thenThrow(Exception('boom'));

        await at(wednesday, () => build().reschedule('u1', sunday18));

        expect(scheduled, hasLength(4));
      },
    );

    test(
      'a refused schedule call is swallowed and the next week still goes',
      () async {
        var calls = 0;
        when(
          () => plugin.zonedSchedule(
            id: any(named: 'id'),
            scheduledDate: any(named: 'scheduledDate'),
            notificationDetails: any(named: 'notificationDetails'),
            androidScheduleMode: any(named: 'androidScheduleMode'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            payload: any(named: 'payload'),
            matchDateTimeComponents: any(named: 'matchDateTimeComponents'),
          ),
        ).thenAnswer((_) async {
          if (calls++ == 0) throw Exception('refused');
        });

        await at(wednesday, () => build().reschedule('u1', sunday18));

        expect(calls, 4);
      },
    );

    test('permission answers come from the platform seam', () async {
      expect(
        await build(permission: () async => true).requestPermission(),
        isTrue,
      );
      expect(
        await build(permission: () async => false).requestPermission(),
        isFalse,
      );
    });

    test('a tap that started the app hands back its payload', () async {
      when(() => plugin.getNotificationAppLaunchDetails()).thenAnswer(
        (_) async => const NotificationAppLaunchDetails(
          true,
          notificationResponse: NotificationResponse(
            notificationResponseType:
                NotificationResponseType.selectedNotification,
            payload: 'local:planning:2026-12-21',
          ),
        ),
      );

      expect(await build().launchPayload(), 'local:planning:2026-12-21');
    });

    test('a normal start has no launch payload', () async {
      when(() => plugin.getNotificationAppLaunchDetails()).thenAnswer(
        (_) async => const NotificationAppLaunchDetails(false),
      );

      expect(await build().launchPayload(), isNull);
    });
  });
}
