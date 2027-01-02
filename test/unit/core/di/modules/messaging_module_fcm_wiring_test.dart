/// BUT-1508: FCMService and NotificationService get the services they use by
/// constructor, and `MessagingModule` is where they are bound.
library;

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/di/modules/messaging_module.dart';
import 'package:butlery/core/providers/application_provider.dart' as prod;
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/device_repository.dart';
import 'package:butlery/repositories/interfaces/messaging_repository.dart';
import 'package:butlery/repositories/interfaces/notification_analytics_repository.dart';
import 'package:butlery/repositories/interfaces/notification_history_repository.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart'
    show NotificationPreferences, NotificationsRepository;
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/messaging/message_reactions_service.dart';
import 'package:butlery/services/notifications/fcm_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';

import '../../../../infrastructure/di/test_service_locator.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/base_unit_test.dart';

class _MockUserService extends Mock implements UserService {}

class _MockPermission extends Mock implements PermissionService {}

class _MockNotificationService extends Mock implements NotificationService {}

class _MockMessagingRepo extends Mock implements MessagingRepository {}

class _MockReactions extends Mock implements MessageReactionsService {}

class _MockHistoryRepo extends Mock implements NotificationHistoryRepository {}

class _MockDeviceRepo extends Mock implements DeviceRepository {}

class _MockAnalyticsRepo extends Mock
    implements NotificationAnalyticsRepository {}

class _MockAuth extends Mock implements AuthRepository {}

/// Captures the listener FCMService registers, so a test can fire a consent
/// change.
class _Consent extends Mock implements ConsentService {
  VoidCallback? listener;
  bool granted = true;

  @override
  void addListener(VoidCallback l) => listener = l;

  @override
  void removeListener(VoidCallback l) {
    if (identical(listener, l)) listener = null;
  }

  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async => granted;
}

/// What NotificationService hands FCMService, recorded.
class _SpyFcm extends Fake implements FCMService {
  ConsentService? initializedWith;
  Function(RemoteMessage)? onForeground;
  final List<RemoteMessage> shown = [];

  @override
  Future<void> initialize({
    Function(RemoteMessage)? onMessageReceived,
    Function(RemoteMessage)? onMessageOpenedApp,
    ConsentService? consentService,
  }) async {
    initializedWith = consentService;
    onForeground = onMessageReceived;
  }

  @override
  Future<void> bindUserContext({
    Function(RemoteMessage)? onMessageReceived,
    Function(RemoteMessage)? onMessageOpenedApp,
    ConsentService? consentService,
  }) async {}

  @override
  void showForegroundNotification(RemoteMessage message) => shown.add(message);

  @override
  Future<void> dispose() async {}
}

final _getIt = GetIt.instance;

void put<T extends Object>(T instance) {
  if (_getIt.isRegistered<T>()) _getIt.unregister<T>();
  _getIt.registerSingleton<T>(instance);
}

class _Fcm {
  _Fcm({
    required this.userService,
    required this.permission,
  });

  final _MockUserService userService;
  final _MockPermission permission;
}

_Fcm _newFcmMocks() {
  final userService = _MockUserService();
  when(() => userService.updateFCMToken(any())).thenAnswer((_) async {});
  when(() => userService.clearFCMToken()).thenAnswer((_) async {});
  final permission = _MockPermission();
  when(() => permission.currentUserId).thenReturn('me-uid');
  return _Fcm(
    userService: userService,
    permission: permission,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await BaseUnitTest.setupUnit();
    // The module builds FCMService with the platform FirebaseMessaging.
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
  });

  setUp(() => SharedPreferences.setMockInitialValues({}));

  tearDown(() async {
    BaseUnitTest.resetMocks();
    await TestServiceLocator.reset();
  });

  tearDownAll(() async {
    await BaseUnitTest.teardownUnit();
  });

  Future<void> resetLocator() async {
    await TestServiceLocator.initialize();
    await _getIt.reset();
    prod.ServiceLocator.initialize(DIContainer());
  }

  /// Other instances of everything the services look up, so a lookup that
  /// goes to the locator finds these and not the wired ones.
  void putDecoys() {
    final decoy = _newFcmMocks();
    put<UserService>(decoy.userService);
    final permission = _MockPermission();
    when(() => permission.currentUserId).thenReturn('decoy-uid');
    put<PermissionService>(permission);
  }

  void defineFcmSuite(
    String label,
    Future<FCMService> Function(_Fcm wired, FirebaseMessaging messaging) build,
  ) {
    group(label, () {
      late _Fcm wired;
      late MockFirebaseMessaging messaging;
      late FCMService fcm;

      setUp(() async {
        await resetLocator();
        wired = _newFcmMocks();
        messaging = MockFirebaseMessaging();
        // Cloud Functions send by FCM token; the FID API (register/onRegistered)
        // needs the server send path moved first (BUT-2508).
        // ignore: deprecated_member_use
        when(() => messaging.deleteToken()).thenAnswer((_) async {});
        fcm = await build(wired, messaging);
        putDecoys();
      });

      tearDown(() async {
        await fcm.dispose();
      });

      test('a token refresh is stored on the user service it was '
          'given', () async {
        // A refreshed token is only saved with push consent.
        await fcm.bindUserContext(consentService: _Consent());
        await fcm.handleTokenRefreshForTest('tok-1');

        verify(() => wired.userService.updateFCMToken('tok-1')).called(1);
      });

      test('a consent revoke clears the token on the user service it '
          'was given', () async {
        final consent = _Consent();
        await fcm.bindUserContext(consentService: consent);

        // Revoke only undoes a grant the service has seen.
        consent.listener!();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        consent.granted = false;
        consent.listener!();
        await Future<void>.delayed(const Duration(milliseconds: 100));

        verify(() => wired.userService.clearFCMToken()).called(1);
      });
    });
  }

  defineFcmSuite(
    'FCMService built directly',
    (wired, messaging) async => FCMService(
      messaging: messaging,
      tokenOwnership: PushTokenOwnership(messaging: () => messaging),
      getUserService: () => wired.userService,
      getPermissionService: () => wired.permission,
    ),
  );

  Future<void> consentFlowsToFcm({
    required NotificationService service,
    required _SpyFcm wiredFcm,
    required _Consent wiredConsent,
    required _SpyFcm decoyFcm,
  }) async {
    await service.initialize();

    expect(wiredFcm.initializedWith, same(wiredConsent));
    final message = MockRemoteMessage();
    when(() => message.notification).thenReturn(null);
    when(() => message.data).thenReturn(<String, dynamic>{});
    wiredFcm.onForeground!(message);
    expect(wiredFcm.shown, [message]);
    expect(decoyFcm.shown, isEmpty);
  }

  MockNotificationsRepository notificationRepo() {
    final repo = MockNotificationsRepository();
    when(
      () => repo.getNotificationPreferences(any()),
    ).thenAnswer((_) async => NotificationPreferences.defaults());
    return repo;
  }

  _MockAuth signedInAuth() {
    final auth = _MockAuth();
    when(() => auth.currentUserId).thenReturn('me-uid');
    return auth;
  }

  group('NotificationService built directly', () {
    test('it starts the FCM service it was given with the consent service '
        'it was given, and shows foreground pushes through it', () async {
      await resetLocator();
      final fcm = _SpyFcm();
      final consent = _Consent();
      final service = NotificationService(
        notificationsRepository: notificationRepo(),
        authRepository: signedInAuth(),
        historyRepository: _MockHistoryRepo(),
        deviceRepository: _MockDeviceRepo(),
        analyticsRepository: _MockAnalyticsRepo(),
        fcmService: fcm,
        tokenOwnership: PushTokenOwnership(),
        getConsentService: () => consent,
      );
      final decoyFcm = _SpyFcm();
      put<FCMService>(decoyFcm);
      put<ConsentService>(_Consent());

      await consentFlowsToFcm(
        service: service,
        wiredFcm: fcm,
        wiredConsent: consent,
        decoyFcm: decoyFcm,
      );
    });
  });

  group('NotificationService built by MessagingModule', () {
    test('it gets the FCM service and the user\'s consent service from the '
        'container', () async {
      await resetLocator();
      final fcm = _SpyFcm();
      final consent = _Consent();
      put<FCMService>(fcm);
      put<PushTokenOwnership>(PushTokenOwnership());
      put<ConsentService>(consent);
      put<AuthRepository>(signedInAuth());
      put<NotificationsRepository>(notificationRepo());
      put<NotificationHistoryRepository>(_MockHistoryRepo());
      put<DeviceRepository>(_MockDeviceRepo());
      put<NotificationAnalyticsRepository>(_MockAnalyticsRepo());
      await MessagingModule().configureUserScope(_getIt);
      final service = _getIt<NotificationService>();

      await consentFlowsToFcm(
        service: service,
        wiredFcm: fcm,
        wiredConsent: consent,
        decoyFcm: _SpyFcm(),
      );
    });
  });

  group('a cold start without a connection (BUT-2840)', () {
    test('goes on while the push token waits for the server', () async {
      await resetLocator();
      final notifications = _MockNotificationService();
      put<MessagingRepository>(_MockMessagingRepo());
      put<MessageReactionsService>(_MockReactions());
      put<NotificationService>(notifications);

      fakeAsync((async) {
        final waiting = Completer<void>();
        when(notifications.initialize).thenAnswer((_) => waiting.future);
        var started = false;
        unawaited(MessagingModule().initialize().then((_) => started = true));
        async.elapse(const Duration(milliseconds: 1900));
        expect(started, isFalse);
        async.elapse(const Duration(milliseconds: 200));
        expect(started, isTrue);

        // Connected again, and refused: nobody is left to take the error.
        waiting.completeError(StateError('refused'));
        async.flushMicrotasks();
      });
    });
  });

  group('FCMService built by MessagingModule', () {
    test('it reaches the container\'s user and permission '
        'services', () async {
      await resetLocator();
      final wired = _newFcmMocks();
      put<UserService>(wired.userService);
      put<PermissionService>(wired.permission);
      await MessagingModule().configure(_getIt);
      final fcm = _getIt<FCMService>();

      await fcm.bindUserContext(consentService: _Consent());
      await fcm.handleTokenRefreshForTest('tok-m');
      verify(() => wired.userService.updateFCMToken('tok-m')).called(1);
    });
  });
}
