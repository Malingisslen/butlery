/// Unit tests for FCMTokenManager
///
/// Tests FCM token lifecycle: registration, refresh, topic subscriptions,
/// multi-device support, error handling, and cleanup.
library;

import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:firebase_messaging/firebase_messaging.dart';

import 'package:butlery/services/notifications/modules/fcm_token_manager.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/repositories/interfaces/device_repository.dart';
import 'package:butlery/models/notification_preferences.dart';

import '../../../../test_support/base_unit_test.dart';
import '../../../../infrastructure/mocks/production_mocks.dart';
import '../../../../test_support/push_messaging_fake.dart';

class _MockDeviceRepo extends Mock implements DeviceRepository {}

/// MockFirebaseMessaging variant that returns null token
class _NullTokenMessaging extends PushMessagingFake {
  @override
  Future<String?> getToken({
    String? serviceWorkerScriptPath,
    String? vapidKey,
  }) async => null;
}

/// Counts every SDK call that asks the OS for permission, mints, deletes or
/// subscribes a token, so the web branch can be shown to make none of them.
class _CountingMessaging extends MockFirebaseMessaging {
  int requestPermissionCalls = 0;
  int getTokenCalls = 0;
  int deleteTokenCalls = 0;
  int topicCalls = 0;

  @override
  Future<NotificationSettings> requestPermission({
    bool alert = true,
    bool announcement = false,
    bool badge = true,
    bool carPlay = false,
    bool criticalAlert = false,
    bool provisional = false,
    bool sound = true,
    bool providesAppNotificationSettings = false,
  }) async {
    requestPermissionCalls++;
    return super.requestPermission();
  }

  @override
  Future<String?> getToken({
    String? serviceWorkerScriptPath,
    String? vapidKey,
  }) async {
    getTokenCalls++;
    return super.getToken(
      serviceWorkerScriptPath: serviceWorkerScriptPath,
      vapidKey: vapidKey,
    );
  }

  @override
  Future<void> deleteToken() async {
    deleteTokenCalls++;
  }

  @override
  Future<void> subscribeToTopic(String topic) async {
    topicCalls++;
  }

  @override
  Future<void> unsubscribeFromTopic(String topic) async {
    topicCalls++;
  }
}

PushTokenOwnership _ownershipFor(
  FirebaseMessaging messaging, {
  bool? serverPushSupported,
}) => PushTokenOwnership(
  messaging: () => messaging,
  serverPushSupported: serverPushSupported ?? true,
);

void main() {
  // Shared SecureStorage simulation map — wired into the platform-channel
  // handler in setUpAll, cleared per-test in setUp.
  final Map<String, String?> secureStore = <String, String?>{};
  var failDeviceIdRead = false;

  group('FCMTokenManager', () {
    late FCMTokenManager tokenManager;
    late _MockDeviceRepo mockRepo;
    late MockFirebaseMessaging mockMessaging;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();

      // Mock FlutterSecureStorage platform channel (used by _getDeviceId
      // and _saveTokenLocally in production code). The handler is keyed
      // by `arguments.options.key` so the per-test secureStore map can
      // simulate the migration sentinel correctly.
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            final args = (call.arguments as Map?) ?? const {};
            final key = args['key'] as String?;
            switch (call.method) {
              case 'read':
                if (key == null) return null;
                if (failDeviceIdRead && key == 'butlery_fallback_device_id') {
                  throw PlatformException(code: 'keystore');
                }
                if (secureStore.containsKey(key)) return secureStore[key];
                return null;
              case 'write':
                if (key != null) {
                  secureStore[key] = args['value'] as String?;
                }
                return true;
              case 'delete':
                if (key != null) secureStore.remove(key);
                return true;
              default:
                return null;
            }
          });

      await BaseUnitTest.setupUnit();
      registerFallbackValue(DateTime.now());
    });

    setUp(() {
      // Reset SecureStorage simulation between tests.
      secureStore.clear();
      failDeviceIdRead = false;
      // A phone that already has its id; "Phone id" tests remove it.
      secureStore['butlery_fallback_device_id'] = 'test-device-id';
      // Default SharedPreferences mock — empty store unless a test seeds it.
      SharedPreferences.setMockInitialValues(<String, Object>{});

      mockRepo = _MockDeviceRepo();
      mockMessaging = PushMessagingFake();

      // Configure device repository stubs
      when(
        () => mockRepo.saveTokenToFirestore(any(), any()),
      ).thenAnswer((_) async {});
      when(
        () => mockRepo.updateDeviceInfo(any(), any()),
      ).thenAnswer((_) async {});
      when(() => mockRepo.updateTokenTimestamp(any())).thenAnswer((_) async {});
      when(
        () => mockRepo.removeOldToken(any(), any()),
      ).thenAnswer((_) async {});
      when(
        () => mockRepo.cleanupOldDevices(any(), any()),
      ).thenAnswer((_) async {});
      when(() => mockRepo.getAllUserTokens(any())).thenAnswer((_) async => []);
      when(
        () => mockRepo.retireOtherRowsOfToken(
          any(),
          any(),
          keepDocId: any(named: 'keepDocId'),
        ),
      ).thenAnswer((_) async {});

      // MockFirebaseMessaging has concrete overrides for getToken(),
      // requestPermission(), subscribeToTopic(), etc. - use
      // setFirebaseMessagingState() to configure, not when() stubs.
      mockMessaging.setFirebaseMessagingState(
        token: 'test-token-001',
        authorizationStatus: AuthorizationStatus.authorized,
      );

      tokenManager = FCMTokenManager(
        userId: 'test-user-123',
        repository: mockRepo,
        messaging: mockMessaging,
        ownership: _ownershipFor(mockMessaging),
      );
    });

    tearDown(() {
      tokenManager.dispose();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Token Lifecycle', () {
      test('should initialize and register initial token', () async {
        await tokenManager.initialize();

        expect(tokenManager.isInitialized, isTrue);
        verify(
          () => mockRepo.saveTokenToFirestore(any(), any()),
        ).called(greaterThanOrEqualTo(1));
        verify(() => mockRepo.updateDeviceInfo(any(), any())).called(1);
        verify(() => mockRepo.cleanupOldDevices(any(), any())).called(1);
      });

      test('should handle token refresh from FCM', () async {
        final controller = StreamController<String>();
        mockMessaging.setFirebaseMessagingState(
          tokenRefreshStream: controller.stream,
        );

        // Recreate with the new stream config
        tokenManager = FCMTokenManager(
          userId: 'test-user-123',
          repository: mockRepo,
          messaging: mockMessaging,
          ownership: _ownershipFor(mockMessaging),
        );

        await tokenManager.initialize();
        controller.add('refreshed-token');
        await Future.delayed(const Duration(milliseconds: 50));

        // Initial + refresh = 2+ saves
        verify(
          () => mockRepo.saveTokenToFirestore(any(), any()),
        ).called(greaterThanOrEqualTo(2));
        // The device has one document: switching the old token off would
        // switch off the one just saved.
        verifyNever(() => mockRepo.removeOldToken(any(), any()));

        await controller.close();
      });

      test('should cache token on subsequent getCurrentToken calls', () async {
        await tokenManager.initialize();

        final t1 = await tokenManager.getCurrentToken();
        final t2 = await tokenManager.getCurrentToken();

        expect(t1, equals('test-token-001'));
        expect(t2, equals('test-token-001'));
      });

      test('should handle null token from Firebase', () async {
        final nullMessaging = _NullTokenMessaging();
        tokenManager = FCMTokenManager(
          userId: 'test-user-123',
          repository: mockRepo,
          messaging: nullMessaging,
          ownership: _ownershipFor(nullMessaging),
        );

        await tokenManager.initialize();

        expect(tokenManager.isInitialized, isFalse);
        verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
      });

      test('should force refresh token', () async {
        await tokenManager.initialize();

        // Verify save was called for initial registration
        verify(
          () => mockRepo.saveTokenToFirestore(any(), any()),
        ).called(greaterThanOrEqualTo(1));

        // Force refresh - token unchanged so only timestamp update
        await tokenManager.refreshToken();

        verify(
          () => mockRepo.updateTokenTimestamp(any()),
        ).called(greaterThanOrEqualTo(1));
      });
    });

    test('a changed token found by a refresh stays active', () async {
      await tokenManager.initialize();
      mockMessaging.setFirebaseMessagingState(token: 'test-token-002');

      await tokenManager.refreshToken();

      final saved = verify(
        () => mockRepo.saveTokenToFirestore(any(), captureAny()),
      ).captured.last;
      expect(saved, containsPair('token', 'test-token-002'));
      verifyNever(() => mockRepo.removeOldToken(any(), any()));
    });

    group('Error Handling', () {
      test('should handle permission denied', () async {
        mockMessaging.setFirebaseMessagingState(
          authorizationStatus: AuthorizationStatus.denied,
        );
        tokenManager = FCMTokenManager(
          userId: 'test-user-123',
          repository: mockRepo,
          messaging: mockMessaging,
          ownership: _ownershipFor(mockMessaging),
        );

        // Should complete without throwing
        await tokenManager.initialize();

        expect(tokenManager.isInitialized, isFalse);
        verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
      });

      test('should handle repository save failure', () async {
        when(
          () => mockRepo.saveTokenToFirestore(any(), any()),
        ).thenThrow(Exception('Firestore error'));

        await expectLater(
          tokenManager.initialize(),
          throwsA(isA<Exception>()),
        );
      });
    });

    group('Device Management', () {
      test('should update device info on init', () async {
        await tokenManager.initialize();
        verify(() => mockRepo.updateDeviceInfo(any(), any())).called(1);
      });

      test('should cleanup old devices on init', () async {
        await tokenManager.initialize();
        verify(() => mockRepo.cleanupOldDevices(any(), any())).called(1);
      });

      test('should get all user tokens', () async {
        when(
          () => mockRepo.getAllUserTokens(any()),
        ).thenAnswer((_) async => ['t1', 't2']);

        final tokens = await tokenManager.getAllUserTokens();
        expect(tokens, equals(['t1', 't2']));
      });

      test(
        'cleanup removes this device\'s row and deletes the token',
        () async {
          final messaging = mockMessaging as PushMessagingFake;
          await tokenManager.initialize();

          await tokenManager.cleanup();

          verify(
            () => mockRepo.removeOldToken('test-user-123', any()),
          ).called(1);
          expect(messaging.deleteTokenCalls, 1);
        },
      );
    });

    // The iOS vendor id is not reached here: the VM is not iOS.
    group('Phone id', () {
      const idKey = 'butlery_fallback_device_id';

      /// The row ids `initialize` wrote: token row, then device-info row.
      List<String> writtenRowIds() => [
        verify(
              () => mockRepo.saveTokenToFirestore(captureAny(), any()),
            ).captured.single
            as String,
        verify(
              () => mockRepo.updateDeviceInfo(captureAny(), any()),
            ).captured.single
            as String,
      ];

      void verifyNothingRetired() => verifyNever(
        () => mockRepo.retireOtherRowsOfToken(
          any(),
          any(),
          keepDocId: any(named: 'keepDocId'),
        ),
      );

      test('a stored id is reused and retires nothing', () async {
        await tokenManager.initialize();

        expect(writtenRowIds(), [
          'test-user-123_test-device-id',
          'test-user-123_test-device-id',
        ]);
        expect(secureStore[idKey], 'test-device-id');
        verifyNothingRetired();
      });

      test('the first run makes one id for both rows, stores it and retires '
          'the token\'s other rows once', () async {
        secureStore.remove(idKey);

        await tokenManager.initialize();

        final id = secureStore[idKey]!;
        expect(writtenRowIds(), ['test-user-123_$id', 'test-user-123_$id']);
        verify(
          () => mockRepo.retireOtherRowsOfToken(
            'test-user-123',
            'test-token-001',
            keepDocId: 'test-user-123_$id',
          ),
        ).called(1);

        mockMessaging.setFirebaseMessagingState(token: 'test-token-002');
        await tokenManager.refreshToken();

        verifyNothingRetired();
      });

      test('two phones with their own storage get different ids', () async {
        secureStore.remove(idKey);
        await tokenManager.initialize();
        final first = writtenRowIds().first;

        secureStore.clear();
        final other = FCMTokenManager(
          userId: 'test-user-123',
          repository: mockRepo,
          messaging: mockMessaging,
          ownership: _ownershipFor(mockMessaging),
        );
        addTearDown(other.dispose);
        await other.initialize();

        expect(writtenRowIds().first, isNot(first));
      });

      test('a failing retire does not fail the save', () async {
        secureStore.remove(idKey);
        when(
          () => mockRepo.retireOtherRowsOfToken(
            any(),
            any(),
            keepDocId: any(named: 'keepDocId'),
          ),
        ).thenThrow(Exception('offline'));

        await tokenManager.initialize();

        expect(tokenManager.isInitialized, isTrue);
        verify(
          () => mockRepo.retireOtherRowsOfToken(
            any(),
            any(),
            keepDocId: any(named: 'keepDocId'),
          ),
        ).called(1);
        verify(() => mockRepo.cleanupOldDevices(any(), any())).called(1);
      });
      group('on Android', () {
        var buildIdReads = 0;

        setUp(() => buildIdReads = 0);

        FCMTokenManager androidPhone() {
          final manager = FCMTokenManager(
            userId: 'test-user-123',
            repository: mockRepo,
            messaging: mockMessaging,
            ownership: _ownershipFor(mockMessaging),
            isAndroid: true,
            readBuildId: () async {
              buildIdReads++;
              return 'BUILD';
            },
          );
          addTearDown(manager.dispose);
          return manager;
        }

        test('the rows get the stored random id, never the build id', () async {
          secureStore.remove(idKey);

          await androidPhone().initialize();

          final id = secureStore[idKey]!;
          expect(writtenRowIds(), ['test-user-123_$id', 'test-user-123_$id']);
          expect(buildIdReads, 0);
        });

        test('two phones of one model get different rows', () async {
          secureStore.remove(idKey);
          await androidPhone().initialize();
          final first = writtenRowIds().first;

          secureStore.clear();
          await androidPhone().initialize();

          expect(writtenRowIds().first, isNot(first));
        });

        test('with secure storage unreadable the rows get the build id and '
            'nothing is retired', () async {
          failDeviceIdRead = true;

          await androidPhone().initialize();

          expect(writtenRowIds(), [
            'test-user-123_BUILD',
            'test-user-123_BUILD',
          ]);
          verifyNothingRetired();
        });
      });
    });

    group('Token State', () {
      test('should start uninitialized', () {
        expect(tokenManager.isInitialized, isFalse);
        expect(tokenManager.tokenAgeMinutes, isNull);
      });

      test('should become initialized after successful init', () async {
        await tokenManager.initialize();
        expect(tokenManager.isInitialized, isTrue);
      });

      test('should track token age after init', () async {
        await tokenManager.initialize();
        final age = tokenManager.tokenAgeMinutes;
        expect(age, isNotNull);
        expect(age, greaterThanOrEqualTo(0));
      });

      test('BUT-457: should migrate legacy token from SharedPreferences and '
          'scrub the legacy keys on first init', () async {
        // Seed a legacy SharedPreferences token (simulates a user upgrading
        // from a build that wrote the FCM token in plaintext).
        SharedPreferences.setMockInitialValues(<String, Object>{
          'fcm_token': 'legacy-token-xyz',
          'fcm_token_timestamp': '2024-01-01T00:00:00.000',
        });

        await tokenManager.initialize();

        // SharedPreferences must be scrubbed.
        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('fcm_token'),
          isNull,
          reason: 'legacy SP token must be removed',
        );
        expect(
          prefs.getString('fcm_token_timestamp'),
          isNull,
          reason: 'legacy SP timestamp must be removed',
        );

        // SecureStorage now holds the migrated token (until _refreshToken
        // overwrites it with the freshly-fetched value), or at minimum the
        // migration sentinel.
        expect(
          secureStore['fcm_token_sp_migration_done'],
          equals('true'),
          reason: 'migration sentinel must be set',
        );
      });

      test('BUT-457: migration must run only once — sentinel keeps subsequent '
          'inits a no-op against SharedPreferences', () async {
        // Seed legacy token + run init once to set the sentinel.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'fcm_token': 'legacy-token-xyz',
        });
        await tokenManager.initialize();

        // Now reset SharedPreferences with a NEW value and a fresh manager.
        // A second init would re-scrub if the sentinel didn't gate it; we
        // assert that the new SP value SURVIVES because the sentinel skips.
        SharedPreferences.setMockInitialValues(<String, Object>{
          'fcm_token': 'someone-elses-key-please-leave-alone',
        });

        final secondManager = FCMTokenManager(
          userId: 'test-user-456',
          repository: mockRepo,
          messaging: mockMessaging,
          ownership: _ownershipFor(mockMessaging),
        );
        await secondManager.initialize();
        secondManager.dispose();

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('fcm_token'),
          equals('someone-elses-key-please-leave-alone'),
          reason: 'sentinel must stop a second migration sweep',
        );
      });

      test('BUT-457: on Firestore save failure, no plaintext write to '
          'SharedPreferences happens (token never falls back)', () async {
        // Make every Firestore save fail.
        when(
          () => mockRepo.saveTokenToFirestore(any(), any()),
        ).thenThrow(Exception('simulated Firestore outage'));

        // initialize() rethrows the wrapped exception — that's fine; the
        // assertion is that no plaintext SP write smuggles the token to
        // disk on the failure path.
        try {
          await tokenManager.initialize();
        } catch (_) {
          // expected — Firestore save failed
        }

        final prefs = await SharedPreferences.getInstance();
        expect(
          prefs.getString('fcm_token'),
          isNull,
          reason:
              'token MUST NOT be mirrored to SharedPreferences on '
              'Firestore failure (security regression guard)',
        );
        expect(
          prefs.getString('fcm_token_timestamp'),
          isNull,
          reason: 'timestamp MUST NOT be mirrored either',
        );
      });

      test('should clear state on dispose', () async {
        await tokenManager.initialize();
        tokenManager.dispose();
        expect(tokenManager.isInitialized, isFalse);
      });
    });

    group('Consent revoke (BUT-754)', () {
      test(
        'clearLocalToken removes both SecureStorage keys + nulls memory',
        () async {
          // Arrange — initialize so the token + timestamp land in secure store.
          await tokenManager.initialize();
          expect(
            secureStore['fcm_token'],
            equals('test-token-001'),
            reason: 'precondition: token landed in SecureStorage',
          );
          expect(secureStore['fcm_token_timestamp'], isNotNull);
          expect(tokenManager.isInitialized, isTrue);

          // Act — simulate consent revoke (NotificationService calls this).
          await tokenManager.clearLocalToken();

          // Assert — both keys gone, in-memory cache nulled, but the manager
          // is NOT torn down.
          expect(
            secureStore.containsKey('fcm_token'),
            isFalse,
            reason: 'token MUST be deleted from SecureStorage',
          );
          expect(
            secureStore.containsKey('fcm_token_timestamp'),
            isFalse,
            reason: 'timestamp MUST be deleted from SecureStorage',
          );
          expect(
            tokenManager.isInitialized,
            isFalse,
            reason: '_currentToken nulled → isInitialized flips false',
          );
          expect(
            tokenManager.tokenAgeMinutes,
            isNull,
            reason: '_lastTokenRefresh nulled → tokenAgeMinutes is null',
          );
        },
      );

      test(
        'clearLocalToken is idempotent — safe to call when nothing stored',
        () async {
          // No initialize(). secureStore is empty.
          await expectLater(tokenManager.clearLocalToken(), completes);
          expect(secureStore.containsKey('fcm_token'), isFalse);
          expect(tokenManager.isInitialized, isFalse);
        },
      );
    });

    group('Sign-out', () {
      late PushMessagingFake messaging;
      late StreamController<String> refreshes;

      setUp(() {
        refreshes = StreamController<String>.broadcast();
        messaging = PushMessagingFake()
          ..setFirebaseMessagingState(
            token: 'test-token-001',
            tokenRefreshStream: refreshes.stream,
          );
        tokenManager = FCMTokenManager(
          userId: 'test-user-123',
          repository: mockRepo,
          messaging: messaging,
          ownership: _ownershipFor(messaging),
        );
      });

      tearDown(() => refreshes.close());

      test('with no token registered the device row is left alone', () async {
        await tokenManager.cleanup();

        verifyNever(() => mockRepo.removeOldToken(any(), any()));
      });

      testWidgets('finishes when the row update never reaches the server', (
        tester,
      ) async {
        when(
          () => mockRepo.removeOldToken(any(), any()),
        ).thenAnswer((_) => Completer<void>().future);
        // Registers without the refresh listener, whose cancel never
        // completes inside a widget test's fake clock.
        await tokenManager.refreshToken();
        var done = false;

        unawaited(tokenManager.cleanup().then((_) => done = true));
        // First pump starts the timer, the second runs past it.
        await tester.pump();
        await tester.pump(const Duration(seconds: 3));

        expect(done, isTrue);
      });

      testWidgets('finishes when Google never answers the deletion', (
        tester,
      ) async {
        await tokenManager.refreshToken();
        messaging.holdDeleteToken = Completer<void>();
        var done = false;

        unawaited(tokenManager.cleanup().then((_) => done = true));
        // First pump starts the timer, the second runs past it.
        await tester.pump();
        await tester.pump(const Duration(seconds: 6));

        expect(done, isTrue);
      });

      test('a token refresh after sign-out writes nothing', () async {
        await tokenManager.initialize();
        await tokenManager.cleanup();
        clearInteractions(mockRepo);

        refreshes.add('token-after-sign-out');
        await pumpEventQueue();

        verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
        expect(secureStore['fcm_token'], isNot('token-after-sign-out'));
      });

      test('a sign-out while the token is still on its way leaves no row '
          'written', () async {
        messaging.holdGetToken = Completer<void>();
        final starting = tokenManager.initialize();
        await pumpEventQueue();
        expect(messaging.getTokenCalls, 1);

        await tokenManager.cleanup();
        messaging.holdGetToken!.complete();
        await starting;

        verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
        verifyNever(() => mockRepo.updateDeviceInfo(any(), any()));
        expect(refreshes.hasListener, isFalse);
      });

      test('no token is asked for while the previous account\'s cannot be '
          'deleted', () async {
        SharedPreferences.setMockInitialValues({
          PushTokenOwnership.ownerKey: 'someone-else',
        });
        messaging.failDeleteToken = true;

        await tokenManager.initialize();

        expect(messaging.getTokenCalls, 0);
        verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
      });
    });

    // S-91: server push is mobile only, so the web build must never prompt,
    // mint a token or write a device row.
    group('Web build (serverPushSupported: false)', () {
      late _CountingMessaging counting;

      FCMTokenManager build({required bool serverPushSupported}) {
        counting = _CountingMessaging()
          ..setFirebaseMessagingState(
            token: 'test-token-001',
            authorizationStatus: AuthorizationStatus.authorized,
          );
        return FCMTokenManager(
          userId: 'test-user-123',
          repository: mockRepo,
          messaging: counting,
          ownership: _ownershipFor(
            counting,
            serverPushSupported: serverPushSupported,
          ),
          serverPushSupported: serverPushSupported,
        );
      }

      test('the same calls with push supported do reach the SDK', () async {
        // Control: proves the counters below can see these calls at all.
        tokenManager = build(serverPushSupported: true);

        await tokenManager.initialize();
        await tokenManager.updateTopicSubscriptions(
          NotificationPreferences.defaults(),
        );

        expect(counting.requestPermissionCalls, 1);
        expect(counting.getTokenCalls, greaterThanOrEqualTo(1));
        expect(counting.topicCalls, greaterThan(0));
        verify(
          () => mockRepo.saveTokenToFirestore(any(), any()),
        ).called(greaterThanOrEqualTo(1));
      });

      test(
        'initialize asks for no permission, mints no token, writes nothing',
        () async {
          tokenManager = build(serverPushSupported: false);

          await tokenManager.initialize();

          expect(counting.requestPermissionCalls, 0);
          expect(counting.getTokenCalls, 0);
          expect(tokenManager.isInitialized, isFalse);
          expect(secureStore.containsKey('fcm_token'), isFalse);
          verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
          verifyNever(() => mockRepo.updateDeviceInfo(any(), any()));
          verifyNever(() => mockRepo.cleanupOldDevices(any(), any()));
        },
      );

      test('getCurrentToken and refreshToken do not mint a token', () async {
        tokenManager = build(serverPushSupported: false);

        expect(await tokenManager.getCurrentToken(), isNull);
        await tokenManager.refreshToken();

        expect(counting.getTokenCalls, 0);
        verifyNever(() => mockRepo.saveTokenToFirestore(any(), any()));
        verifyNever(() => mockRepo.updateTokenTimestamp(any()));
      });

      test('topics and logout cleanup make no SDK call or write', () async {
        tokenManager = build(serverPushSupported: false);

        await tokenManager.updateTopicSubscriptions(
          NotificationPreferences.defaults(),
        );
        await tokenManager.cleanup();

        expect(counting.topicCalls, 0);
        expect(counting.deleteTokenCalls, 0);
        verifyNever(() => mockRepo.removeOldToken(any(), any()));
      });
    });
  });
}
