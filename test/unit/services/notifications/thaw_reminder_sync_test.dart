import 'package:clock/clock.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';
import 'package:butlery/services/notifications/thaw_reminder_planner.dart';
import 'package:butlery/services/notifications/thaw_reminder_schedule.dart';
import 'package:butlery/services/notifications/thaw_reminder_sync.dart';

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _FakeInitializationSettings extends Fake
    implements InitializationSettings {}

class _FakeNotificationDetails extends Fake implements NotificationDetails {}

class _FakeTZDateTime extends Fake implements tz.TZDateTime {}

class _Scheduled {
  _Scheduled(this.id, this.body, this.payload);
  final int id;
  final String? body;
  final String? payload;
}

class _CountingPlanner extends ThawReminderPlanner {
  _CountingPlanner(this.result)
    : super(
        freezerItems: () async => const [],
        readWeek: (_) async => throw UnimplementedError(),
        ingredientNames: (_) => null,
      );

  ThawPlan? result;
  int calls = 0;

  @override
  Future<ThawPlan?> candidates({required DateTime now}) async {
    calls++;
    return result;
  }
}

void main() {
  const uid = 'u1';
  // Monday 2026-12-21 10:00 in Stockholm.
  final monday = DateTime.utc(2026, 12, 21, 9);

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
          inv.namedArguments[#body] as String?,
          inv.namedArguments[#payload] as String?,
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

  LocalReminderService build() => LocalReminderService(
    plugin: plugin,
    isMobileOverride: () => true,
    timezoneResolver: () async => 'Europe/Stockholm',
  );

  ThawCandidate dinner(int day, [String? item = 'köttfärs']) => ThawCandidate(
    day: DateTime(2026, 12, day),
    dishTitle: 'Köttfärssås',
    freezerItem: item,
  );

  Future<T> at<T>(DateTime now, Future<T> Function() body) =>
      withClock(Clock.fixed(now), body);

  Future<void> switchOn() => const ReminderSettingsStore().write(
    uid,
    const ReminderSettings(thawEnabled: true),
  );

  ThawReminderSync syncOver(
    LocalReminderService service,
    _CountingPlanner planner, {
    bool flag = true,
  }) => ThawReminderSync(
    reminders: service,
    planner: planner,
    flagOn: () => flag,
  );

  PendingNotificationRequest queued(int id, String payload) =>
      PendingNotificationRequest(id, null, null, payload);

  test('queues one notification per dinner, naming the freezer item', () async {
    await switchOn();
    final planner = _CountingPlanner(
      ThawPlan([dinner(23), dinner(24, null)], complete: true),
    );
    await at(monday, () => syncOver(build(), planner).sync(uid));
    expect(scheduled.map((s) => s.payload), [
      'local:thaw:2026-12-23|$uid',
      'local:thaw:2026-12-24|$uid',
    ]);
    expect(scheduled.first.body, contains('köttfärs'));
    expect(scheduled.first.body, contains('Köttfärssås'));
  });

  test(
    'replaces its own queued reminders and leaves the planning ones',
    () async {
      await switchOn();
      pending = [
        queued(1, 'local:thaw:2026-12-22'),
        queued(2, 'local:planning:2026-12-28'),
      ];
      final planner = _CountingPlanner(ThawPlan([dinner(23)], complete: true));
      await at(monday, () => syncOver(build(), planner).sync(uid));
      expect(cancelled, [1]);
    },
  );

  test('switched off: cancels the thaw reminders and never plans', () async {
    pending = [queued(1, 'local:thaw:2026-12-22')];
    final planner = _CountingPlanner(ThawPlan([dinner(23)], complete: true));
    await at(monday, () => syncOver(build(), planner).sync(uid));
    expect(planner.calls, 0);
    expect(cancelled, [1]);
    expect(scheduled, isEmpty);
  });

  test(
    'the Remote Config switch off does the same as the user switch',
    () async {
      await switchOn();
      final planner = _CountingPlanner(ThawPlan([dinner(23)], complete: true));
      await at(monday, () => syncOver(build(), planner, flag: false).sync(uid));
      expect(planner.calls, 0);
      expect(scheduled, isEmpty);
    },
  );

  test('runs once a day unless forced', () async {
    await switchOn();
    final planner = _CountingPlanner(ThawPlan([dinner(23)], complete: true));
    final sync = syncOver(build(), planner);
    await at(monday, () => sync.sync(uid));
    await at(monday.add(const Duration(hours: 5)), () => sync.sync(uid));
    expect(planner.calls, 1);
    await at(
      monday.add(const Duration(hours: 5)),
      () => sync.sync(uid, force: true),
    );
    expect(planner.calls, 2);
    await at(monday.add(const Duration(hours: 26)), () => sync.sync(uid));
    expect(planner.calls, 3);
  });

  test('a plan missing recipes waits retryGap, not every start', () async {
    await switchOn();
    final planner = _CountingPlanner(ThawPlan([dinner(23)], complete: false));
    final sync = syncOver(build(), planner);
    await at(monday, () => sync.sync(uid));
    await at(monday.add(const Duration(minutes: 5)), () => sync.sync(uid));
    expect(planner.calls, 1);
    await at(
      monday.add(ThawReminderSync.retryGap + const Duration(minutes: 1)),
      () => sync.sync(uid),
    );
    expect(planner.calls, 2);
  });

  test('unreadable data keeps what is queued', () async {
    await switchOn();
    pending = [queued(1, 'local:thaw:2026-12-22')];
    final planner = _CountingPlanner(null);
    await at(monday, () => syncOver(build(), planner).sync(uid));
    expect(cancelled, isEmpty);
    expect(scheduled, isEmpty);
  });

  test('stopping the planning reminder does not drop the thaw ones', () async {
    await switchOn();
    pending = [queued(1, 'local:thaw:2026-12-22')];
    await at(
      monday,
      () => build().syncOnStart(
        uid,
        enabled: true,
        weekHasMenu: (_) async => false,
      ),
    );
    expect(cancelled, isNot(contains(1)));
  });

  test('signing out cancels the thaw reminders too', () async {
    pending = [queued(1, 'local:thaw:2026-12-22')];
    await build().cancelAll();
    expect(cancelled, contains(1));
  });
}
