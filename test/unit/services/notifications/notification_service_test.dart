/// Unit tests for NotificationService coordinator
///
/// Tests the facade that delegates to its specialized managers:
/// content, preferences, offline, FCM token, analytics.
library;

import 'dart:async';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/notifications/modules/fcm_token_manager.dart';

import 'package:butlery/services/notifications/fcm_service.dart';
import 'package:butlery/services/notifications/notification_service.dart';
import 'package:butlery/services/notifications/notification_types.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/repositories/interfaces/notifications_repository.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:butlery/repositories/interfaces/notification_history_repository.dart';
import 'package:butlery/repositories/interfaces/device_repository.dart';
import 'package:butlery/repositories/interfaces/notification_analytics_repository.dart';

import 'package:butlery/core/di/di_container.dart';
import 'package:butlery/core/utils/logger.dart';
import 'package:butlery/core/providers/application_provider.dart' as production;

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';

class _MockAuthRepo extends Mock implements AuthRepository {
  @override
  String? get currentUserId => 'test-user-123';
}

class _MockFcm extends Mock implements FCMService {}

class _MockOwnership extends Mock implements PushTokenOwnership {}

class _MockHistoryRepo extends Mock implements NotificationHistoryRepository {}

class _MockDeviceRepo extends Mock implements DeviceRepository {}

class _MockAnalyticsRepo extends Mock
    implements NotificationAnalyticsRepository {}

class _MockFunctions extends Mock implements FirebaseFunctions {}

class _MockCallable extends Mock implements HttpsCallable {}

class _MockResult extends Mock
    implements HttpsCallableResult<Map<String, dynamic>> {}

class _MockTokenManager extends Mock implements FCMTokenManager {}

/// Captures the listener NotificationService registers so a test can
/// replay a consent change.
class _FakeConsent extends Mock implements ConsentService {
  _FakeConsent(this.pushGranted);

  bool pushGranted;
  final List<VoidCallback> listeners = <VoidCallback>[];

  @override
  Future<bool> hasConsent(ConsentPurpose purpose) async =>
      purpose == ConsentPurpose.pushNotifications && pushGranted;

  @override
  void addListener(VoidCallback listener) => listeners.add(listener);

  @override
  void removeListener(VoidCallback listener) => listeners.remove(listener);

  Future<void> fire() async {
    for (final listener in List.of(listeners)) {
      listener();
    }
    await pumpEventQueue();
  }
}

void main() {
  group('NotificationService', () {
    late NotificationService service;
    late MockNotificationsRepository mockNotificationsRepo;
    late _MockAuthRepo mockAuthRepo;
    late _MockHistoryRepo mockHistoryRepo;
    late _MockDeviceRepo mockDeviceRepo;
    late _MockOwnership ownership;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();

      // Bridge production ServiceLocator to test GetIt instance
      production.ServiceLocator.initialize(DIContainer());

      registerFallbackValue(NotificationCategory.social);
      registerFallbackValue(NotificationType.immediate);
      registerFallbackValue(DateTime.now());
      registerFallbackValue(<Map<String, dynamic>>[]);
    });

    setUp(() {
      mockNotificationsRepo = MockNotificationsRepository();
      mockAuthRepo = _MockAuthRepo();
      mockHistoryRepo = _MockHistoryRepo();
      mockDeviceRepo = _MockDeviceRepo();
      ownership = _MockOwnership();
      when(() => ownership.settleFor(any())).thenAnswer((_) async => true);

      // Stub notifications repository
      when(
        () => mockNotificationsRepo.getNotificationPreferences(any()),
      ).thenAnswer((_) async => NotificationPreferences.defaults());
      when(
        () => mockNotificationsRepo.updateNotificationPreferences(
          any(),
          any(),
          previous: any(named: 'previous'),
        ),
      ).thenAnswer((_) async {});

      // Stub history repository
      when(
        () => mockHistoryRepo.markNotificationDelivered(any()),
      ).thenAnswer((_) async {});
      when(
        () => mockHistoryRepo.markNotificationOpened(any()),
      ).thenAnswer((_) async {});
      when(
        () => mockHistoryRepo.getHistory(
          any(),
          limit: any(named: 'limit'),
          before: any(named: 'before'),
        ),
      ).thenAnswer((_) async => []);

      // Register notifications repo override so internal modules can find it
      TestServiceLocator.registerMock<NotificationsRepository>(
        mockNotificationsRepo,
      );

      service = NotificationService(
        notificationsRepository: mockNotificationsRepo,
        authRepository: mockAuthRepo,
        historyRepository: mockHistoryRepo,
        deviceRepository: mockDeviceRepo,
        analyticsRepository: _MockAnalyticsRepo(),
        fcmService: _MockFcm(),
        tokenOwnership: ownership,
        getConsentService: () => null,
      );
    });

    tearDown(() {
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await TestServiceLocator.reset();
      await BaseUnitTest.teardownUnit();
    });

    group('Preferences', () {
      test('should get notification preferences', () async {
        final prefs = await service.getPreferences();
        expect(prefs, isA<NotificationPreferences>());
        expect(prefs.enabled, isTrue);
      });

      test('should update notification preferences', () async {
        final prefs = NotificationPreferences.defaults();
        await expectLater(service.updatePreferences(prefs), completes);

        // Without the copy the change was made from, the whole object is
        // stored over choices made on another device (BUT-2665).
        final shown = NotificationPreferences.defaults();
        await service.updatePreferences(prefs, previous: shown);
        verify(
          () => mockNotificationsRepo.updateNotificationPreferences(
            any(),
            prefs,
            previous: shown,
          ),
        ).called(1);
      });

      test('a failed read reaches the settings page as a failure', () async {
        when(
          () => mockNotificationsRepo.getNotificationPreferences(any()),
        ).thenThrow(Exception('DB error'));

        await expectLater(service.getPreferences(), throwsA(isA<Exception>()));
      });
    });

    group('Immediate Notifications', () {
      test('should complete for valid target users', () async {
        final strategy = NotificationStrategy(
          notificationType: 'test',
          destination: NotificationDestination(NotificationRoutes.home),
          type: NotificationType.immediate,
          priority: NotificationPriority.medium,
          category: NotificationCategory.social,
        );

        await expectLater(
          service.sendImmediateNotification(
            targetUserIds: ['user-1', 'user-2'],
            strategy: strategy,
            variables: {'title': 'Test', 'body': 'Hello'},
          ),
          completes,
        );
      });

      /// The server answers each call with the id of the row it wrote in the
      /// recipient's list, or without one.
      ({
        NotificationService service,
        List<Map<String, dynamic>> calls,
        List<Map<String, dynamic>> recorded,
      })
      buildSending({
        String? Function(String target)? rowId,
        Set<String> refused = const {},
        String refusalCode = 'permission-denied',
      }) {
        final callable = _MockCallable();
        final functions = _MockFunctions();
        when(
          () => functions.httpsCallable('sendNotification'),
        ).thenReturn(callable);
        final calls = <Map<String, dynamic>>[];
        when(() => callable.call<Map<String, dynamic>>(any())).thenAnswer((
          call,
        ) async {
          final request = Map<String, dynamic>.from(
            call.positionalArguments.single as Map,
          );
          calls.add(request);
          final target = request['targetUserId'] as String;
          if (refused.contains(target)) {
            throw FirebaseFunctionsException(
              code: refusalCode,
              message: 'refused',
            );
          }
          final result = _MockResult();
          final id = rowId?.call(target);
          when(
            () => result.data,
          ).thenReturn({'successCount': 1, 'notificationId': ?id});
          return result;
        });
        final recorded = <Map<String, dynamic>>[];
        final analytics = _MockAnalyticsRepo();
        when(() => analytics.addDeliveryEvents(any())).thenAnswer((call) async {
          recorded.addAll(
            call.positionalArguments.single as List<Map<String, dynamic>>,
          );
        });
        final fcm = _MockFcm();
        when(fcm.unbindUser).thenAnswer((_) async {});
        final sending = NotificationService(
          notificationsRepository: mockNotificationsRepo,
          authRepository: mockAuthRepo,
          historyRepository: mockHistoryRepo,
          deviceRepository: mockDeviceRepo,
          analyticsRepository: analytics,
          fcmService: fcm,
          tokenOwnership: ownership,
          getConsentService: () => null,
          functions: functions,
        );
        return (service: sending, calls: calls, recorded: recorded);
      }

      final strategy = NotificationStrategy(
        notificationType: 'test',
        destination: NotificationDestination(NotificationRoutes.home),
        type: NotificationType.immediate,
        priority: NotificationPriority.medium,
        category: NotificationCategory.messaging,
      );

      // Analytics events are buffered; a sign-out writes them.
      Future<void> send(
        NotificationService sending,
        List<String> targets,
      ) async {
        await sending.sendImmediateNotification(
          targetUserIds: targets,
          strategy: strategy,
          variables: {'title': 'Test', 'body': 'Hej'},
        );
        await sending.resetForLogout();
      }

      test('analytics uses the row id the server answered with', () async {
        final sut = buildSending(rowId: (target) => 'row-of-$target');

        await send(sut.service, ['friend-1', 'friend-2']);

        expect(sut.recorded.map((e) => e['notificationId']), [
          'row-of-friend-1',
          'row-of-friend-2',
        ]);
        // The app no longer picks an id of its own for the push.
        expect(
          sut.calls.map(
            (c) => (c['data'] as Map).containsKey('notificationId'),
          ),
          [false, false],
        );
      });

      test('no row written means no analytics event', () async {
        final sut = buildSending(
          rowId: (target) => target == 'friend-1' ? null : 'row-of-$target',
        );

        await send(sut.service, ['friend-1', 'friend-2']);

        expect(sut.calls, hasLength(2));
        expect(sut.recorded.map((e) => e['targetUserId']), ['friend-2']);
      });

      test(
        'one refused recipient does not stop the push to the rest',
        () async {
          final sut = buildSending(
            rowId: (target) => 'row-of-$target',
            refused: {'not-a-friend'},
          );

          await send(sut.service, ['friend-1', 'not-a-friend', 'friend-2']);

          expect(sut.calls.map((c) => c['targetUserId']), [
            'friend-1',
            'not-a-friend',
            'friend-2',
          ]);
          expect(sut.recorded.map((e) => e['targetUserId']), [
            'friend-1',
            'friend-2',
          ]);
        },
      );

      for (final (code, isError) in [
        ('permission-denied', false),
        ('internal', true),
      ]) {
        test('a send failing with $code is '
            '${isError ? '' : 'not '}logged as an error', () async {
          // `AppLogger.error` is observable through its analytics callback,
          // which has no reset, so it is left doing nothing.
          final errors = <String>[];
          AppLogger.configureAnalytics((_, _, message, _) async {
            errors.add(message);
          });
          addTearDown(
            () => AppLogger.configureAnalytics((_, _, _, _) async {}),
          );
          final sut = buildSending(
            refused: {'not-a-friend'},
            refusalCode: code,
          );

          await send(sut.service, ['not-a-friend']);
          await pumpEventQueue();

          expect(sut.calls, hasLength(1));
          expect(
            errors.where((m) => m.contains('Failed to send FCM notification')),
            isError ? isNotEmpty : isEmpty,
          );
          if (!isError) expect(errors, isEmpty);
        });
      }

      test(
        'a batchable notification calls the server once per recipient',
        () async {
          final sut = buildSending();

          await sut.service.sendBatchableNotification(
            targetUserIds: ['friend-1', 'friend-2', 'friend-3'],
            strategy: NotificationStrategy.recipeComment,
            variables: {'userName': 'Anna', 'recipeTitle': 'Soppa'},
          );

          expect(sut.calls.map((c) => c['targetUserId']), [
            'friend-1',
            'friend-2',
            'friend-3',
          ]);
        },
      );

      test('should complete for empty target list', () async {
        final strategy = NotificationStrategy(
          notificationType: 'test',
          destination: NotificationDestination(NotificationRoutes.home),
          type: NotificationType.immediate,
          priority: NotificationPriority.medium,
          category: NotificationCategory.social,
        );

        await expectLater(
          service.sendImmediateNotification(
            targetUserIds: [],
            strategy: strategy,
            variables: {},
          ),
          completes,
        );
      });
    });

    group('Silent Notifications', () {
      test('should send silent notification', () async {
        await expectLater(
          service.sendSilentNotification(
            targetUserIds: ['user-1'],
            data: {'type': 'sync', 'recipeId': 'r1'},
          ),
          completes,
        );
      });
    });

    group('Utility Methods', () {
      test('should get FCM token (null without real FCM)', () async {
        final token = await service.getCurrentToken();
        // FCMTokenManager creation fails in test (no real Firebase),
        // so _tokenManager is null, returning null
        expect(token, isNull);
      });

      test('should get analytics summary', () async {
        final summary = await service.getAnalyticsSummary();
        expect(summary, isA<Map<String, dynamic>>());
      });

      test('should get offline queue stats', () {
        final stats = service.getOfflineQueueStats();
        expect(stats, isA<Map<String, dynamic>>());
      });

      test('should get notification history', () async {
        final history = await service.getNotificationHistory();
        expect(history, isEmpty);
      });
    });

    group('Online Status', () {
      test('should set online status without error', () {
        expect(() => service.setOnlineStatus(true), returnsNormally);
        expect(() => service.setOnlineStatus(false), returnsNormally);
      });
    });

    group('Topic Subscriptions', () {
      test('should update topic subscriptions without error', () async {
        await expectLater(service.updateTopicSubscriptions(), completes);
      });
    });

    // The token manager asks the OS for notification permission and
    // registers the device, so it must wait for push consent.
    group('Push consent gate', () {
      late _MockTokenManager tokenManager;
      late _MockFcm fcm;

      NotificationService buildWith(ConsentService consent) =>
          NotificationService(
            notificationsRepository: mockNotificationsRepo,
            authRepository: mockAuthRepo,
            historyRepository: mockHistoryRepo,
            deviceRepository: mockDeviceRepo,
            analyticsRepository: _MockAnalyticsRepo(),
            fcmService: fcm,
            tokenOwnership: ownership,
            getConsentService: () => consent,
            createTokenManager: (_) => tokenManager,
          );

      setUp(() {
        tokenManager = _MockTokenManager();
        when(() => tokenManager.initialize()).thenAnswer((_) async {});
        when(
          () => tokenManager.updateTopicSubscriptions(any()),
        ).thenAnswer((_) async {});
        when(() => tokenManager.clearLocalToken()).thenAnswer((_) async {});

        fcm = _MockFcm();
        when(
          () => fcm.initialize(
            onMessageReceived: any(named: 'onMessageReceived'),
            onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
            consentService: any(named: 'consentService'),
          ),
        ).thenAnswer((_) async {});
        when(
          () => fcm.bindUserContext(
            onMessageReceived: any(named: 'onMessageReceived'),
            onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
            consentService: any(named: 'consentService'),
          ),
        ).thenAnswer((_) async {});
        when(() => fcm.unbindUser()).thenAnswer((_) async {});
        when(() => tokenManager.cleanup()).thenAnswer((_) async {});
      });

      test('the previous account\'s token is settled before FCM starts, also '
          'without push consent', () async {
        final service = buildWith(_FakeConsent(false));

        await service.initialize();

        verifyInOrder([
          () => ownership.settleFor('test-user-123'),
          () => fcm.initialize(
            onMessageReceived: any(named: 'onMessageReceived'),
            onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
            consentService: any(named: 'consentService'),
          ),
        ]);
      });

      group('while the first start waits for a connection', () {
        late Completer<void> answer;
        late NotificationService service;

        setUp(() {
          answer = Completer<void>();
          when(
            () => fcm.initialize(
              onMessageReceived: any(named: 'onMessageReceived'),
              onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
              consentService: any(named: 'consentService'),
            ),
          ).thenAnswer((_) => answer.future);
          service = buildWith(_FakeConsent(true));
        });

        void startedTimes(int times) => verify(
          () => fcm.initialize(
            onMessageReceived: any(named: 'onMessageReceived'),
            onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
            consentService: any(named: 'consentService'),
          ),
        ).called(times);

        test('a second start joins it', () async {
          final both = [service.initialize(), service.initialize()];
          await pumpEventQueue();
          answer.complete();
          await Future.wait(both);

          startedTimes(1);
          verify(() => tokenManager.initialize()).called(1);
        });

        test('a start after a sign-out is its own', () async {
          unawaited(service.initialize());
          await pumpEventQueue();
          await service.resetForLogout();
          unawaited(service.initialize());
          await pumpEventQueue();

          startedTimes(2);
        });
      });

      test('a push that arrives while the app is open is marked as delivered, '
          'unless it was sent to another account', () async {
        final service = buildWith(_FakeConsent(false));
        await service.initialize();
        final receive =
            verify(
                  () => fcm.bindUserContext(
                    onMessageReceived: captureAny(named: 'onMessageReceived'),
                    onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
                    consentService: any(named: 'consentService'),
                  ),
                ).captured.single
                as void Function(RemoteMessage);
        RemoteMessage push(String row, String? recipient) => RemoteMessage(
          data: {'notificationId': row, 'recipientUid': ?recipient},
        );

        receive(push('theirs', 'someone-else'));
        receive(push('mine', 'test-user-123'));
        receive(push('unnamed', null));

        verifyNever(() => mockHistoryRepo.markNotificationDelivered('theirs'));
        verify(
          () => mockHistoryRepo.markNotificationDelivered('mine'),
        ).called(1);
        verify(
          () => mockHistoryRepo.markNotificationDelivered('unnamed'),
        ).called(1);
      });

      test('sign-out unbinds FCM even when nothing was ever started', () async {
        final service = buildWith(_FakeConsent(false));

        await service.resetForLogout();

        verify(() => fcm.unbindUser()).called(1);
      });

      test('sign-out unbinds FCM before the token is given up', () async {
        final service = buildWith(_FakeConsent(true));
        await service.initialize();

        await service.resetForLogout();

        verifyInOrder([
          () => fcm.unbindUser(),
          () => tokenManager.cleanup(),
        ]);
      });

      test('without push consent the token manager never starts', () async {
        final service = buildWith(_FakeConsent(false));

        await service.initialize();
        await service.updateTopicSubscriptions();

        verifyNever(() => tokenManager.initialize());
        verifyNever(() => tokenManager.updateTopicSubscriptions(any()));
      });

      test('with push consent the token manager starts once', () async {
        final service = buildWith(_FakeConsent(true));

        await service.initialize();

        verify(() => tokenManager.initialize()).called(1);
        verify(() => tokenManager.updateTopicSubscriptions(any())).called(1);
      });

      test('a mid-session grant starts the token manager', () async {
        final consent = _FakeConsent(false);
        final service = buildWith(consent);
        await service.initialize();
        verifyNever(() => tokenManager.initialize());

        consent.pushGranted = true;
        await consent.fire();

        verify(() => tokenManager.initialize()).called(1);
      });

      test('a revoke stops the started token manager', () async {
        final consent = _FakeConsent(true);
        final service = buildWith(consent);
        await service.initialize();
        verify(() => tokenManager.updateTopicSubscriptions(any())).called(1);

        consent.pushGranted = false;
        await consent.fire();
        await service.updateTopicSubscriptions();

        verify(() => tokenManager.clearLocalToken()).called(1);
        verify(() => tokenManager.dispose()).called(1);
        verifyNever(() => tokenManager.updateTopicSubscriptions(any()));
      });

      test('a revoke during a grant still stops the token manager', () async {
        final starting = Completer<void>();
        when(
          () => tokenManager.initialize(),
        ).thenAnswer((_) => starting.future);
        final consent = _FakeConsent(false);
        final service = buildWith(consent);
        await service.initialize();

        consent.pushGranted = true;
        final grant = consent.fire();
        await Future<void>.delayed(Duration.zero);
        verify(() => tokenManager.initialize()).called(1);
        consent.pushGranted = false;
        final revoke = consent.fire();
        starting.complete();
        await Future.wait([grant, revoke]);
        await pumpEventQueue();

        verify(() => tokenManager.clearLocalToken()).called(1);
        verify(() => tokenManager.dispose()).called(1);
      });

      test('a grant after a revoke starts a fresh token manager', () async {
        final built = <_MockTokenManager>[];
        final consent = _FakeConsent(true);
        final service = NotificationService(
          notificationsRepository: mockNotificationsRepo,
          authRepository: mockAuthRepo,
          historyRepository: mockHistoryRepo,
          deviceRepository: mockDeviceRepo,
          analyticsRepository: _MockAnalyticsRepo(),
          fcmService: fcm,
          tokenOwnership: ownership,
          getConsentService: () => consent,
          createTokenManager: (_) {
            final manager = _MockTokenManager();
            when(() => manager.initialize()).thenAnswer((_) async {});
            when(
              () => manager.updateTopicSubscriptions(any()),
            ).thenAnswer((_) async {});
            when(() => manager.clearLocalToken()).thenAnswer((_) async {});
            built.add(manager);
            return manager;
          },
        );
        await service.initialize();

        consent.pushGranted = false;
        await consent.fire();
        consent.pushGranted = true;
        await consent.fire();

        expect(built, hasLength(2));
        verify(() => built.first.dispose()).called(1);
        verify(() => built.first.initialize()).called(1);
        verify(() => built.last.initialize()).called(1);
      });

      /// Proves: a start-up still waiting on FCM when the account signs out
      /// does not mark the service initialized afterwards, so the next
      /// account's start-up runs instead of being skipped as "already done".
      test(
        'a start-up in flight at sign-out does not block the next one',
        () async {
          when(() => tokenManager.cleanup()).thenAnswer((_) async {});
          final fcmGate = Completer<void>();
          var fcmStarts = 0;
          when(
            () => fcm.initialize(
              onMessageReceived: any(named: 'onMessageReceived'),
              onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
              consentService: any(named: 'consentService'),
            ),
          ).thenAnswer((_) {
            fcmStarts++;
            return fcmStarts == 1 ? fcmGate.future : Future<void>.value();
          });
          final service = buildWith(_FakeConsent(false));

          final stale = service.initialize();
          await Future<void>.delayed(Duration.zero);
          await service.resetForLogout();
          fcmGate.complete();
          await stale;

          await service.initialize();

          expect(fcmStarts, 2, reason: 'the next account must start its own');
        },
      );

      test('a failed start is retried on the next grant', () async {
        var attempts = 0;
        when(() => tokenManager.initialize()).thenAnswer((_) async {
          attempts++;
          if (attempts == 1) throw StateError('keystore unavailable');
        });
        final consent = _FakeConsent(true);
        final service = buildWith(consent);
        await service.initialize();
        // The failure must not stop the rest of start-up: a finished start
        // makes a second initialize a no-op that never reaches FCM again.
        await service.initialize();
        verify(
          () => fcm.initialize(
            onMessageReceived: any(named: 'onMessageReceived'),
            onMessageOpenedApp: any(named: 'onMessageOpenedApp'),
            consentService: any(named: 'consentService'),
          ),
        ).called(1);

        await consent.fire();

        expect(attempts, 2);
      });
    });

    group('Lifecycle', () {
      test('should dispose without initialization', () async {
        await expectLater(service.dispose(), completes);
      });

      test('should reset for logout', () async {
        // Trigger module creation via a method call
        await service.getPreferences();
        await expectLater(service.resetForLogout(), completes);
      });
    });
  });
}
