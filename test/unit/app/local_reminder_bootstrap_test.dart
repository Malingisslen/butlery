import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:butlery/app/local_reminder_bootstrap.dart';
import 'package:butlery/models/notifications/reminder_settings.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/reminder_settings_store.dart';

class _MockPlugin extends Mock implements FlutterLocalNotificationsPlugin {}

class _FakeInitializationSettings extends Fake
    implements InitializationSettings {}

class _FakeNotificationDetails extends Fake implements NotificationDetails {}

class _FakeTZDateTime extends Fake implements tz.TZDateTime {}

class _Auth extends ChangeNotifier {
  String? uid;
  void signIn(String id) {
    uid = id;
    notifyListeners();
  }

  void signOut() {
    uid = null;
    notifyListeners();
  }
}

class _OrderedService extends LocalReminderService {
  _OrderedService(this.log) : super(isMobileOverride: () => false);

  final List<String> log;

  @override
  Future<void> cancelAll() async {
    log.add('cancel start');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    log.add('cancel end');
  }

  @override
  Future<void> syncOnStart(
    String userId, {
    required bool enabled,
    required WeekHasMenu weekHasMenu,
  }) async {
    log.add('sync $userId');
  }
}

void main() {
  late _MockPlugin plugin;
  late _Auth auth;
  late List<String> opened;
  late List<VoidCallback> frames;
  late int pendingCalls;
  var cancelCalls = 0;
  NotificationAppLaunchDetails? launch;

  setUpAll(() {
    registerFallbackValue(_FakeInitializationSettings());
    registerFallbackValue(_FakeNotificationDetails());
    registerFallbackValue(_FakeTZDateTime());
    registerFallbackValue(AndroidScheduleMode.inexactAllowWhileIdle);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    plugin = _MockPlugin();
    auth = _Auth();
    opened = [];
    frames = [];
    pendingCalls = 0;
    cancelCalls = 0;
    launch = null;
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
    when(() => plugin.pendingNotificationRequests()).thenAnswer((_) async {
      pendingCalls++;
      return const [
        PendingNotificationRequest(1, 't', 'b', 'local:planning:2026-12-21'),
      ];
    });
    when(
      () => plugin.cancel(
        id: any(named: 'id'),
        tag: any(named: 'tag'),
      ),
    ).thenAnswer((_) async => cancelCalls++);
    when(
      () => plugin.getNotificationAppLaunchDetails(),
    ).thenAnswer((_) async => launch);
  });

  LocalReminderBootstrap build({bool flag = true}) => LocalReminderBootstrap(
    authChanges: auth,
    currentUserId: () => auth.uid,
    reminders: LocalReminderService(
      plugin: plugin,
      isMobileOverride: () => true,
      timezoneResolver: () async => 'Europe/Stockholm',
    ),
    flagOn: () => flag,
    weekHasMenu: (_) async => false,
    openPayload: opened.add,
    afterFrame: (callback) => frames.add(callback),
  );

  test('signing out cancels the planning reminders', () async {
    final bootstrap = build()..start();
    addTearDown(bootstrap.dispose);
    auth.signIn('u1');
    await pumpEventQueue();
    cancelCalls = 0;

    auth.signOut();
    await pumpEventQueue();

    expect(cancelCalls, 1);
  });

  test('switching account re-syncs for the new account', () async {
    await const ReminderSettingsStore().write(
      'u2',
      const ReminderSettings(planningEnabled: true),
    );
    final bootstrap = build()..start();
    addTearDown(bootstrap.dispose);
    auth.signIn('u1');
    await pumpEventQueue();
    pendingCalls = 0;

    auth.signIn('u2');
    await pumpEventQueue();

    expect(pendingCalls, greaterThan(0));
    verify(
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
    ).called(greaterThan(0));
  });

  test(
    'a notification change that is not a user change does nothing',
    () async {
      final bootstrap = build()..start();
      addTearDown(bootstrap.dispose);
      auth.signIn('u1');
      await pumpEventQueue();
      pendingCalls = 0;

      auth.notifyListeners();
      await pumpEventQueue();

      expect(pendingCalls, 0);
    },
  );

  test(
    'a cold start from a planning reminder opens it once signed in',
    () async {
      launch = const NotificationAppLaunchDetails(
        true,
        notificationResponse: NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'local:planning:2026-12-21',
        ),
      );
      final bootstrap = build()..start();
      addTearDown(bootstrap.dispose);
      await pumpEventQueue();
      expect(frames, isEmpty, reason: 'nobody is signed in yet');

      auth.signIn('u1');
      await pumpEventQueue();
      expect(opened, isEmpty, reason: 'the router is handed it after a frame');
      for (final frame in frames) {
        frame();
      }

      expect(opened, ['local:planning:2026-12-21']);
    },
  );

  test(
    'a cold start tap is held back for as long as nobody is signed in',
    () async {
      launch = const NotificationAppLaunchDetails(
        true,
        notificationResponse: NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          payload: 'local:planning:2026-12-21',
        ),
      );
      final bootstrap = build()..start();
      addTearDown(bootstrap.dispose);
      await pumpEventQueue();

      expect(frames, isEmpty);
      expect(opened, isEmpty);
    },
  );

  test('a start that is not from a local notification opens nothing', () async {
    final bootstrap = build()..start();
    addTearDown(bootstrap.dispose);
    auth.signIn('u1');
    await pumpEventQueue();

    expect(opened, isEmpty);
  });

  test('with the switch off the launch details are never read', () async {
    final bootstrap = build(flag: false)..start();
    addTearDown(bootstrap.dispose);
    auth.signIn('u1');
    await pumpEventQueue();

    verifyNever(() => plugin.getNotificationAppLaunchDetails());
  });

  test('a sign-out followed at once by another account finishes the cancel '
      'before the next sync starts', () async {
    final log = <String>[];
    final bootstrap = LocalReminderBootstrap(
      authChanges: auth,
      currentUserId: () => auth.uid,
      reminders: _OrderedService(log),
      flagOn: () => true,
      weekHasMenu: (_) async => false,
      openPayload: (_) {},
    )..start();
    addTearDown(bootstrap.dispose);
    auth.signIn('u1');
    await pumpEventQueue();
    log.clear();

    auth.signOut();
    auth.signIn('u2');
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(log, ['cancel start', 'cancel end', 'sync u2']);
  });
}
