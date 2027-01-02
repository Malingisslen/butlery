/// The same start-up order as the app's, through calls that do not name the
/// held tap, so it fails when the tap is lost (BUT-2667).
library;

import 'dart:async';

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
  });

  tearDown(() {
    NotificationService.onNotificationTapped = null;
  });

  /// [settled] holds the start-up before it reads the tap.
  Future<NotificationService> startServices({Future<bool>? settled}) async {
    const tapped = {
      'route': '/recipe',
      'targetId': 'recipe-1',
      'notificationType': 'recipe_comment',
    };
    final ownership = _Ownership();
    when(() => ownership.settleFor(any())).thenAnswer(
      (_) => settled ?? Future.value(true),
    );
    final service = NotificationService(
      notificationsRepository: MockNotificationsRepository(),
      authRepository: _AuthRepo(),
      historyRepository: _History(),
      deviceRepository: _Device(),
      analyticsRepository: _Analytics(),
      fcmService: FCMService(
        messaging: _Messaging(const RemoteMessage(data: tapped)),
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

  test('a tap read before the router is wired still opens its page', () async {
    await startServices();
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();
    drawFrame();

    expect(opened.single.$1, '/recipe');
  });

  // The app no longer waits out a slow notification start (BUT-2840).
  test('a tap read after the app is up opens its page once', () async {
    final settled = Completer<bool>();
    final starting = startServices(settled: settled.future);
    wireRouter();
    auth.uid = 'user-a';
    startBootstrap();
    drawFrame();
    await pumpEventQueue();
    expect(opened, isEmpty);

    settled.complete(true);
    await starting;
    auth.become('user-a');
    drawFrame();

    expect(opened.single.$1, '/recipe');
  });
}
