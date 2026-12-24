/// A tap on a push that starts the app reaches the notification router
/// (BUT-2667).
library;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/app/local_reminder_bootstrap.dart';
import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/device_repository.dart';
import 'package:butlery/repositories/interfaces/notification_analytics_repository.dart';
import 'package:butlery/repositories/interfaces/notification_history_repository.dart';
import 'package:butlery/services/notifications/fcm_service.dart';
import 'package:butlery/services/notifications/local_reminder_service.dart';
import 'package:butlery/services/notifications/modules/fcm_token_manager.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/services/permission_service.dart';

import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/base_unit_test.dart';

class _AuthRepo extends Mock implements AuthRepository {
  @override
  String? get currentUserId => 'user-a';
}

class _Permission extends Mock implements PermissionService {}

class _Ownership extends Mock implements PushTokenOwnership {}

class _History extends Mock implements NotificationHistoryRepository {}

class _Device extends Mock implements DeviceRepository {}

class _Analytics extends Mock implements NotificationAnalyticsRepository {}

class _TokenManager extends Mock implements FCMTokenManager {}

/// Hands the launch message out once, as Firebase does.
class _Messaging extends MockFirebaseMessaging {
  _Messaging(this._launch);

  RemoteMessage? _launch;

  @override
  Future<RemoteMessage?> getInitialMessage() async {
    final message = _launch;
    _launch = null;
    return message;
  }
}

/// The app's sign-in state, null until the auth stream has answered.
class _Auth extends ChangeNotifier {
  String? uid;

  void become(String? id) {
    uid = id;
    notifyListeners();
  }
}

void main() {
  late List<(String, Map<String, String?>)> opened;
  late List<VoidCallback> frames;
  late _Auth auth;
  late _History history;

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    await TestServiceLocator.initialize();
    production.ServiceLocator.initialize(DIContainer());
  });

  tearDownAll(() async {
    await TestServiceLocator.reset();
    await BaseUnitTest.teardownUnit();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    opened = [];
    frames = [];
    auth = _Auth();
    history = _History();
    when(
      () => history.markNotificationOpened(any()),
    ).thenAnswer((_) async {});
  });

  tearDown(() {
    NotificationService.onNotificationTapped = null;
    NotificationService.dropHeldTap();
  });

  Future<NotificationService> startServices({
    Map<String, dynamic>? tapped = const {
      'route': '/recipe',
      'targetId': 'recipe-1',
      'notificationType': 'recipe_comment',
    },
  }) async {
    final ownership = _Ownership();
    when(() => ownership.settleFor(any())).thenAnswer((_) async => true);
    final service = NotificationService(
      notificationsRepository: MockNotificationsRepository(),
      authRepository: _AuthRepo(),
      historyRepository: history,
      deviceRepository: _Device(),
      analyticsRepository: _Analytics(),
      fcmService: FCMService(
        messaging: _Messaging(
          tapped == null ? null : RemoteMessage(data: tapped),
        ),
        tokenOwnership: ownership,
        getUserService: () => null,
        getPermissionService: _Permission.new,
        serverPushSupported: false,
      ),
      tokenOwnership: ownership,
      getConsentService: () => null,
      createTokenManager: (_) => _TokenManager(),
    );
    await service.initialize();
    return service;
  }

  void wireRouter() =>
      NotificationService.onNotificationTapped = (route, data) =>
          opened.add((route, data));

  void startBootstrap() {
    final bootstrap = LocalReminderBootstrap(
      authChanges: auth,
      currentUserId: () => auth.uid,
      reminders: LocalReminderService(isMobileOverride: () => false),
      flagOn: () => false,
      weekHasMenu: (_) async => null,
      afterFrame: frames.add,
      thawSync: (_) async {},
      settlePushToken: () async {},
    )..start();
    addTearDown(bootstrap.dispose);
  }

  void drawFrame() {
    final due = List.of(frames);
    frames.clear();
    for (final callback in due) {
      callback();
    }
  }

  test('the tap waits for the router and a signed-in user, then opens its '
      'page once', () async {
    await startServices();
    expect(NotificationService.hasHeldTap, isTrue);

    wireRouter();
    startBootstrap();
    drawFrame();
    expect(opened, isEmpty, reason: 'the auth stream has not answered');

    auth.become('user-a');
    expect(opened, isEmpty, reason: 'the page is opened after a frame');
    drawFrame();

    final (route, data) = opened.single;
    expect(route, '/recipe');
    expect(data, {
      'id': 'recipe-1',
      'notificationType': 'recipe_comment',
      'notificationId': null,
    });

    auth
      ..become(null)
      ..become('user-a');
    drawFrame();
    expect(opened, hasLength(1));
  });

  test('a user already signed in when the app is ready gets the tap', () async {
    await startServices();
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();
    drawFrame();

    expect(opened, hasLength(1));
  });

  test('a push without a route still reaches the router', () async {
    await startServices(tapped: const {});
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();
    drawFrame();

    expect(opened.single.$1, isEmpty);
  });

  test('a start without a tap opens nothing', () async {
    await startServices(tapped: null);
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();

    expect(NotificationService.hasHeldTap, isFalse);
    expect(frames, isEmpty);
  });

  test('another account never gets the tap, and it is gone after', () async {
    await startServices();
    wireRouter();
    auth.uid = 'user-b';
    startBootstrap();
    drawFrame();

    expect(opened, isEmpty);
    expect(NotificationService.hasHeldTap, isFalse);
  });

  test('a push sent to another account is never held, opened or marked '
      'as read', () async {
    const tapped = {
      'route': '/recipe',
      'targetId': 'recipe-1',
      'notificationId': 'row-1',
      'recipientUid': 'user-b',
    };
    await startServices(tapped: tapped);
    expect(NotificationService.hasHeldTap, isFalse);

    // The same with the router already in place.
    wireRouter();
    await startServices(tapped: tapped);
    expect(opened, isEmpty);
    verifyNever(() => history.markNotificationOpened(any()));
  });

  test('a push sent to the account that is signed in opens its page and is '
      'marked as read', () async {
    wireRouter();
    await startServices(
      tapped: const {
        'route': '/recipe',
        'targetId': 'recipe-1',
        'notificationId': 'row-1',
        'recipientUid': 'user-a',
      },
    );

    expect(opened.single.$1, '/recipe');
    verify(() => history.markNotificationOpened('row-1')).called(1);
  });

  test('an account change before the frame does not open the tap for the '
      'new account', () async {
    await startServices();
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();
    auth.become('user-b');
    drawFrame();

    expect(opened, isEmpty);
  });

  test('a sign-out before the frame drops the tap, also for the same '
      'account signing in again', () async {
    await startServices();
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();
    auth
      ..become(null)
      ..become('user-a');
    drawFrame();

    expect(opened, isEmpty);
  });

  test('the sign-out reset drops the tap before anything is awaited', () async {
    final service = await startServices();

    final reset = service.resetForLogout();

    expect(NotificationService.hasHeldTap, isFalse);
    await reset;
  });

  test('with the router wired the tap goes straight to it', () async {
    wireRouter();
    await startServices();

    expect(opened, hasLength(1));
    expect(NotificationService.hasHeldTap, isFalse);
  });
}
