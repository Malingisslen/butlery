/// Unit tests for FCMService - Firebase Cloud Messaging integration.
///
/// BUT-782: FCMService is now instance-based with constructor-injected
/// [FirebaseMessaging]. Tests build it through `_newFcm(mock)`
/// directly — the legacy `setMessagingForTest` seam is gone.
///
/// Tests cover:
/// - Token management (getToken, refresh)
/// - Topic subscriptions
/// - Permission management
/// - Foreground notification handling (no Firebase calls)
/// - Navigation handling (no Firebase calls)
/// - Edge cases (null data, empty topics, special characters)
library;

import 'dart:async';
import 'dart:ui' show Locale;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/material.dart'
    show MaterialApp, MaterialPageRoute, RouteSettings, SizedBox;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:butlery/core/constants/routes.dart';
import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/l10n/app_localizations.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/services/account/consent_service.dart';
import 'package:butlery/services/notifications/fcm_service.dart';
import 'package:butlery/services/notifications/push_token_ownership.dart';
import 'package:butlery/services/permission_service.dart';
import 'package:butlery/services/user_service.dart';
import 'package:butlery/services/user_service/user_service_roles.dart';
import 'package:butlery/widgets/common/feedback_fab.dart' show appNavigatorKey;

import '../../../test_support/base_unit_test.dart';
import '../../../infrastructure/di/test_service_locator.dart';
import '../../../infrastructure/mocks/production_mocks.dart';
import '../../../test_support/push_messaging_fake.dart';

/// MockFirebaseMessaging variant that records subscribe/unsubscribe/getToken
/// calls — used to verify the injected mock receives the production calls.
///
/// Per BUT-1008, behaviour failure flags (null token, throwing topic /
/// settings) now live on `MockFirebaseMessaging.setFirebaseMessagingState`
/// — see the call sites below. This subclass remains because *recording*
/// is orthogonal to *throwing*: mocktail's `verify()` can record but only
/// works against methods that aren't concretely overridden. Until the
/// production mock drops its overrides entirely, a recording subclass is
/// still the easiest path for "I want to assert exactly which topics the
/// service subscribed to".
class _RecordingMessaging extends MockFirebaseMessaging {
  final List<String> subscribedTopics = <String>[];
  final List<String> unsubscribedTopics = <String>[];
  int getTokenCalls = 0;
  int requestPermissionCalls = 0;
  int deleteTokenCalls = 0;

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
  Future<void> subscribeToTopic(String topic) async {
    subscribedTopics.add(topic);
  }

  @override
  Future<void> unsubscribeFromTopic(String topic) async {
    unsubscribedTopics.add(topic);
  }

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
  Future<void> deleteToken() async {
    deleteTokenCalls++;
  }
}

/// BUT-1035: ConsentService test double that captures the listener
/// registered via [addListener] and exposes [fire] to synchronously
/// invoke it. mocktail's bare `Mock implements ConsentService` can't
/// fire its captured callback — this records + replays.
///
/// BUT-1054: [holdNextConsent] / [completeHeldConsent] add a one-shot
/// gate so tests can park the in-flight `_onConsentChanged` mid-await
/// and probe the mutex's re-entry behaviour deterministically.
class _RecordingConsent extends Mock implements ConsentService {
  VoidCallback? _listener;
  bool _hasConsent = false;
  Completer<bool>? _heldConsent;

  /// Toggles what subsequent `hasConsent()` calls return.
  void setConsent(bool value) => _hasConsent = value;

  /// Makes the NEXT `hasConsent()` call return a Future that doesn't
  /// resolve until [completeHeldConsent] is called. Subsequent calls
  /// resume the synchronous path. Used to keep the production handler
  /// parked mid-await for mutex testing.
  void holdNextConsent(bool valueOnComplete) {
    _heldConsent = Completer<bool>();
    _hasConsent = valueOnComplete;
  }

  void completeHeldConsent() {
    final c = _heldConsent;
    if (c == null || c.isCompleted) {
      throw StateError('No held consent to complete');
    }
    _heldConsent = null;
    c.complete(_hasConsent);
  }

  /// Invokes the captured listener (the production `_onConsentChanged`).
  Future<void> fire() async {
    final cb = _listener;
    if (cb == null) {
      throw StateError('No listener captured — call addListener first');
    }
    cb();
    // _onConsentChanged is async; yield to let microtasks resolve before
    // the test asserts on side effects.
    await Future<void>.delayed(Duration.zero);
  }

  @override
  void addListener(VoidCallback listener) {
    _listener = listener;
  }

  @override
  void removeListener(VoidCallback listener) {
    if (identical(_listener, listener)) _listener = null;
  }

  @override
  Future<bool> hasConsent(ConsentPurpose purpose) {
    final held = _heldConsent;
    if (held != null) return held.future;
    return Future.value(_hasConsent);
  }
}

class _MockUserService extends Mock implements UserService {}

class _MockPermission extends Mock implements PermissionService {}

class _MockLocalNotifications extends Mock
    implements FlutterLocalNotificationsPlugin {}

PermissionService _permissionFor(String? userId) {
  final permission = _MockPermission();
  when(() => permission.currentUserId).thenReturn(userId);
  return permission;
}

PushTokenOwnership _ownershipFor(FirebaseMessaging messaging) =>
    PushTokenOwnership(
      messaging: () => messaging,
      serverPushSupported: true,
    );

/// The lookups are inert here: this file tests FCMService's own behaviour.
/// Which service each lookup reaches is pinned by
/// messaging_module_fcm_wiring_test.dart.
FCMService _newFcm(
  FirebaseMessaging messaging, {
  bool? serverPushSupported,
  OwnProfileEditor? Function()? getUserService,
  String? userId = 'user-a',
  String? Function()? currentUser,
  FlutterLocalNotificationsPlugin? localNotifications,
}) => FCMService(
  messaging: messaging,
  tokenOwnership: _ownershipFor(messaging),
  localNotifications: localNotifications,
  getUserService: getUserService ?? () => null,
  getRecipeRepository: () => throw StateError('not wired in this test'),
  getSharedMenuRepository: () => throw StateError('not wired in this test'),
  getRecipeService: () => throw StateError('not wired in this test'),
  getPermissionService: () =>
      _permissionFor(currentUser == null ? userId : currentUser()),
  serverPushSupported: serverPushSupported,
);

void main() {
  group('FCMService', () {
    late MockRemoteMessage mockMessage;
    late MockRemoteNotification mockNotification;
    late MockFirebaseMessaging mockMessaging;
    late FCMService service;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
      await TestServiceLocator.initialize();
      registerFallbackValue(MockRemoteMessage());
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      mockMessage = MockRemoteMessage();
      mockNotification = MockRemoteNotification();
      mockMessaging = MockFirebaseMessaging();

      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();

      service = _newFcm(mockMessaging);
    });

    tearDown(() async {
      await service.dispose();
      await TestServiceLocator.reset();
      BaseUnitTest.resetMocks();
    });

    tearDownAll(() async {
      await BaseUnitTest.teardownUnit();
    });

    group('Token Management', () {
      test('should return the injected mock token', () async {
        mockMessaging.setFirebaseMessagingState(token: 'mock-token-001');

        final token = await service.getToken();

        expect(token, equals('mock-token-001'));
      });

      test('should cache the token across repeated calls', () async {
        final recording = _RecordingMessaging()
          ..setFirebaseMessagingState(token: 'cached-token');
        service = _newFcm(recording);

        final first = await service.getToken();
        final second = await service.getToken();

        expect(first, equals('cached-token'));
        expect(second, equals('cached-token'));
        // Cached after first call: only one underlying SDK call.
        expect(recording.getTokenCalls, equals(1));
      });

      test('should return null when SDK returns null', () async {
        // BUT-1008: composable flag, no subclass needed.
        final m = MockFirebaseMessaging()
          ..setFirebaseMessagingState(clearToken: true);
        service = _newFcm(m);

        final token = await service.getToken();

        expect(token, isNull);
      });
    });

    group('Topic Management', () {
      test('subscribeToTopic forwards to the injected messaging', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording);

        await service.subscribeToTopic('recipes_updates');

        expect(recording.subscribedTopics, equals(['recipes_updates']));
      });

      test('unsubscribeFromTopic forwards to the injected messaging', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording);

        await service.unsubscribeFromTopic('social_updates');

        expect(recording.unsubscribedTopics, equals(['social_updates']));
      });

      test(
        'subscribeToTopic catches errors (proves safeExecute swallowed)',
        () async {
          // BUT-1008: composable throw flags replace _ThrowingTopicMessaging.
          final m = MockFirebaseMessaging()
            ..setFirebaseMessagingState(
              throwOnSubscribe: true,
              throwOnUnsubscribe: true,
            );
          service = _newFcm(m);

          // safeExecute swallowed the throw. Stronger than 'completes': after
          // the error, a follow-up call must still resolve normally — proving
          // the service didn't enter a broken state.
          await service.subscribeToTopic('invalid_topic');
          await service.subscribeToTopic('another_topic');
        },
      );

      test(
        'unsubscribeFromTopic catches errors (parity with subscribe)',
        () async {
          final m = MockFirebaseMessaging()
            ..setFirebaseMessagingState(
              throwOnSubscribe: true,
              throwOnUnsubscribe: true,
            );
          service = _newFcm(m);

          await service.unsubscribeFromTopic('topic_a');
          await service.unsubscribeFromTopic('topic_b');
        },
      );

      test('should accept various topic names without throwing', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording);

        const topics = ['', 'topic with spaces', 'topic/with/slashes'];
        for (final topic in topics) {
          await expectLater(service.subscribeToTopic(topic), completes);
        }
      });
    });

    group('Message Handling', () {
      test('showForegroundNotification logs without throwing', () {
        when(() => mockMessage.notification).thenReturn(mockNotification);
        when(() => mockNotification.title).thenReturn('Test Title');
        when(() => mockNotification.body).thenReturn('Test Body');
        when(() => mockMessage.data).thenReturn({'key': 'value'});

        expect(
          () => service.showForegroundNotification(mockMessage),
          returnsNormally,
        );
      });

      test('handles Swedish notification content', () {
        when(() => mockMessage.notification).thenReturn(mockNotification);
        when(() => mockNotification.title).thenReturn('Nytt recept delat');
        when(
          () => mockNotification.body,
        ).thenReturn('Anna har delat Köttbullar med dig');
        when(() => mockMessage.data).thenReturn({'type': 'recipe_share'});

        expect(
          () => service.showForegroundNotification(mockMessage),
          returnsNormally,
        );
      });

      test('handles notification without title or body', () {
        when(() => mockMessage.notification).thenReturn(null);
        when(() => mockMessage.data).thenReturn({'silent': 'true'});

        expect(
          () => service.showForegroundNotification(mockMessage),
          returnsNormally,
        );
      });
    });

    group('Navigation Handling', () {
      // BUT-1744: a nameless sender's push carries no name, and the banner
      // must say "unknown user" in the RECIPIENT's language.
      test('a share request without a sender name gets the reader label', () {
        AppLocale.updateLocale(const Locale('en'));
        addTearDown(() => AppLocale.updateLocale(const Locale('sv')));
        final en = lookupAppLocalizations(const Locale('en'));
        final sv = lookupAppLocalizations(const Locale('sv'));
        expect(en.displayUnknownUser, isNot(sv.displayUnknownUser));

        expect(FCMService.shareRequestSenderName({}), en.displayUnknownUser);
        expect(
          FCMService.shareRequestSenderName({'fromUserName': ''}),
          en.displayUnknownUser,
        );
        expect(
          FCMService.shareRequestSenderName({'fromUserName': 'Malin'}),
          'Malin',
        );
      });

      test(
        'completes for each notification type without a navigator',
        () async {
          final testCases = [
            {'type': 'friend_request'},
            {'type': 'recipe_share'},
            {'type': 'collaboration'},
            {'type': 'recipe_comment'},
          ];

          for (final testCase in testCases) {
            when(() => mockMessage.data).thenReturn(testCase);

            // No navigator key registered in unit tests → routine bails early.
            await expectLater(
              service.handleNotificationNavigation(mockMessage),
              completes,
            );
          }
        },
      );

      testWidgets('a friend_request push opens the friend requests page once, '
          'with no arguments', (tester) async {
        final pushed = <RouteSettings>[];
        await tester.pumpWidget(
          MaterialApp(
            navigatorKey: appNavigatorKey,
            home: const SizedBox(),
            onGenerateRoute: (settings) {
              pushed.add(settings);
              return MaterialPageRoute<void>(
                settings: settings,
                builder: (_) => const SizedBox(),
              );
            },
          ),
        );
        when(() => mockMessage.data).thenReturn({'type': 'friend_request'});

        await service.handleNotificationNavigation(mockMessage);
        await tester.pumpAndSettle();

        expect(pushed.map((r) => r.name), [Routes.friendRequests]);
        expect(pushed.single.arguments, isNull);
      });

      test('completes for unknown notification types', () async {
        when(() => mockMessage.data).thenReturn({'type': 'unknown_type'});

        await expectLater(
          service.handleNotificationNavigation(mockMessage),
          completes,
        );
      });
    });

    group('Permission Management', () {
      test(
        'getNotificationSettings reflects the configured authorization',
        () async {
          mockMessaging.setFirebaseMessagingState(
            authorizationStatus: AuthorizationStatus.denied,
          );

          final result = await service.getNotificationSettings();

          expect(result.authorizationStatus, AuthorizationStatus.denied);
        },
      );

      test(
        'areNotificationsEnabled returns true for authorized status',
        () async {
          mockMessaging.setFirebaseMessagingState(
            authorizationStatus: AuthorizationStatus.authorized,
          );

          final enabled = await service.areNotificationsEnabled();

          expect(enabled, isTrue);
        },
      );

      test(
        'areNotificationsEnabled returns true for provisional status',
        () async {
          mockMessaging.setFirebaseMessagingState(
            authorizationStatus: AuthorizationStatus.provisional,
          );

          final enabled = await service.areNotificationsEnabled();

          expect(enabled, isTrue);
        },
      );

      test('areNotificationsEnabled returns false for denied status', () async {
        mockMessaging.setFirebaseMessagingState(
          authorizationStatus: AuthorizationStatus.denied,
        );

        final enabled = await service.areNotificationsEnabled();

        expect(enabled, isFalse);
      });

      test('areNotificationsEnabled returns false on error', () async {
        // BUT-1008: composable throw flag replaces _ThrowingSettingsMessaging.
        final m = MockFirebaseMessaging()
          ..setFirebaseMessagingState(throwOnSettings: true);
        service = _newFcm(m);

        final enabled = await service.areNotificationsEnabled();

        expect(enabled, isFalse);
      });

      // BUT-1007: areNotificationsEnabled swallows errors, but
      // getNotificationSettings itself must surface them so callers that need
      // to distinguish "denied" from "settings query failed" can do so. The
      // existing `areNotificationsEnabled returns false on error` covers the
      // wrapping behaviour; this one pins the underlying contract directly.
      test('getNotificationSettings rethrows on error', () async {
        final m = MockFirebaseMessaging()
          ..setFirebaseMessagingState(throwOnSettings: true);
        service = _newFcm(m);

        await expectLater(
          service.getNotificationSettings(),
          throwsA(isA<Exception>()),
        );
      });
    });

    group('initialize', () {
      // The background handler registration talks to the native plugin.
      const channel = MethodChannel('plugins.flutter.io/firebase_messaging');
      setUp(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async => null);
      });
      tearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      // A successful run used to throw "Failed to initialize FCM service",
      // which made NotificationService skip the rest of its start-up.
      test('a successful run completes without throwing', () async {
        final consent = _RecordingConsent()..setConsent(false);

        await service.initialize(consentService: consent);
      });

      test('without push consent it asks for no permission', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording);
        final consent = _RecordingConsent()..setConsent(false);

        await service.initialize(consentService: consent);

        expect(recording.requestPermissionCalls, 0);
        expect(recording.getTokenCalls, 0);
      });

      // S-91: server push is mobile only. The consented control above
      // the web case is what shows the counters can see these calls.
      test('with push consent on mobile it asks and fetches a token', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording, serverPushSupported: true);
        final consent = _RecordingConsent()..setConsent(true);

        await service.initialize(consentService: consent);

        expect(recording.requestPermissionCalls, 1);
        expect(recording.getTokenCalls, 1);
      });

      test('on web it asks for no permission even with consent', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording, serverPushSupported: false);
        final consent = _RecordingConsent()..setConsent(true);

        await service.initialize(consentService: consent);

        expect(recording.requestPermissionCalls, 0);
        expect(recording.getTokenCalls, 0);
      });
    });

    group('Web build (serverPushSupported: false)', () {
      late _RecordingMessaging recording;
      late _MockUserService userService;

      setUp(() {
        recording = _RecordingMessaging()
          ..setFirebaseMessagingState(token: 'web-token');
        userService = _MockUserService();
        when(() => userService.updateFCMToken(any())).thenAnswer((_) async {});
        service = _newFcm(
          recording,
          serverPushSupported: false,
          getUserService: () => userService,
        );
      });

      test('a consent grant mid-session asks for nothing', () async {
        final consent = _RecordingConsent()..setConsent(false);
        await service.bindUserContext(consentService: consent);

        consent.setConsent(true);
        await consent.fire();

        expect(recording.requestPermissionCalls, 0);
        expect(recording.getTokenCalls, 0);
        verifyNever(() => userService.updateFCMToken(any()));
      });

      test('getToken returns null without calling the SDK', () async {
        expect(await service.getToken(), isNull);
        expect(recording.getTokenCalls, 0);
      });

      test('a refreshed token is not saved even with consent', () async {
        await service.bindUserContext(
          consentService: _RecordingConsent()..setConsent(true),
        );

        await service.handleTokenRefreshForTest('rotated-token');

        verifyNever(() => userService.updateFCMToken(any()));
      });
    });

    group('Lifecycle', () {
      test('dispose is idempotent — second call no-ops cleanly', () async {
        await service.dispose();
        // Second call must not throw, must not double-log catastrophically.
        await service.dispose();
      });
    });

    // BUT-1006: re-binding user-scoped state across logout → login.
    group('bindUserContext (BUT-1006)', () {
      test(
        'detaches listener from prior consent and attaches to new',
        () async {
          final consentA = MockConsentService();
          final consentB = MockConsentService();
          when(() => consentA.addListener(any())).thenReturn(null);
          when(() => consentA.removeListener(any())).thenReturn(null);
          when(() => consentB.addListener(any())).thenReturn(null);
          when(() => consentB.removeListener(any())).thenReturn(null);

          await service.bindUserContext(
            consentService: consentA,
            onMessageReceived: (_) {},
            onMessageOpenedApp: (_) {},
          );
          verify(() => consentA.addListener(any())).called(1);
          verifyNever(() => consentA.removeListener(any()));

          await service.bindUserContext(
            consentService: consentB,
            onMessageReceived: (_) {},
            onMessageOpenedApp: (_) {},
          );
          // Previous user's listener must be torn down before swap.
          verify(() => consentA.removeListener(any())).called(1);
          verify(() => consentB.addListener(any())).called(1);
        },
      );

      test('identical args are a no-op (no add/remove churn)', () async {
        final consent = MockConsentService();
        when(() => consent.addListener(any())).thenReturn(null);
        when(() => consent.removeListener(any())).thenReturn(null);

        void onMsg(_) {}
        void onOpen(_) {}

        await service.bindUserContext(
          consentService: consent,
          onMessageReceived: onMsg,
          onMessageOpenedApp: onOpen,
        );
        await service.bindUserContext(
          consentService: consent,
          onMessageReceived: onMsg,
          onMessageOpenedApp: onOpen,
        );

        // Only the first bind attaches; second is a short-circuit.
        verify(() => consent.addListener(any())).called(1);
        verifyNever(() => consent.removeListener(any()));
      });

      test('post-dispose bind is a silent no-op', () async {
        final consent = MockConsentService();
        when(() => consent.addListener(any())).thenReturn(null);
        when(() => consent.removeListener(any())).thenReturn(null);

        await service.dispose();

        await service.bindUserContext(
          consentService: consent,
          onMessageReceived: (_) {},
          onMessageOpenedApp: (_) {},
        );

        verifyNever(() => consent.addListener(any()));
        verifyNever(() => consent.removeListener(any()));
      });

      test('null consent is allowed (no add invoked)', () async {
        await service.bindUserContext(
          consentService: null,
          onMessageReceived: (_) {},
          onMessageOpenedApp: (_) {},
        );
        // Nothing to verify on a null consent; the assertion is "no throw."
      });
    });

    group('Consent change handler (BUT-1035)', () {
      test('grant path requests permissions + refreshes token', () async {
        final recording = _RecordingMessaging()
          ..setFirebaseMessagingState(token: 'fresh-token');
        service = _newFcm(recording);
        final consent = _RecordingConsent()..setConsent(false);

        await service.bindUserContext(consentService: consent);
        // Pre-fire: no work done.
        expect(recording.requestPermissionCalls, 0);

        // Flip to granted and fire.
        consent.setConsent(true);
        await consent.fire();

        // Permission requested once, token retrieved.
        expect(recording.requestPermissionCalls, 1);
        expect(await service.getToken(), 'fresh-token');
      });

      test('revoke path deletes SDK token + clears cached value', () async {
        final recording = _RecordingMessaging()
          ..setFirebaseMessagingState(token: 'live-token');
        service = _newFcm(recording);
        final consent = _RecordingConsent()..setConsent(true);

        // Seed: grant first so revoke has a state to undo.
        await service.bindUserContext(consentService: consent);
        await consent.fire();
        expect(recording.requestPermissionCalls, 1);
        // Pre-revoke: token cached.
        expect(await service.getToken(), 'live-token');

        // Now revoke.
        consent.setConsent(false);
        await consent.fire();

        expect(recording.deleteTokenCalls, 1);
        // After revoke, _currentToken is null. Next getToken triggers a
        // fresh SDK call — the cache is empty, not stale.
        await service.getToken();
        expect(recording.getTokenCalls, greaterThan(0));
      });

      test('revoking deletes the token of someone who had already agreed when '
          'they signed in', () async {
        final recording = _RecordingMessaging()
          ..setFirebaseMessagingState(token: 'live-token');
        service = _newFcm(recording);
        final consent = _RecordingConsent()..setConsent(true);
        await service.bindUserContext(consentService: consent);
        expect(await service.getToken(), 'live-token');

        consent.setConsent(false);
        await consent.fire();
        await pumpEventQueue();

        expect(recording.deleteTokenCalls, 1);
      });

      test(
        'a consent change by someone without push deletes nothing',
        () async {
          final recording = _RecordingMessaging();
          service = _newFcm(recording);
          final consent = _RecordingConsent()..setConsent(false);
          await service.bindUserContext(consentService: consent);

          await consent.fire();
          await pumpEventQueue();

          expect(recording.deleteTokenCalls, 0);
        },
      );

      test(
        're-entry while handler in-flight is debounced (BUT-1054)',
        () async {
          final recording = _RecordingMessaging()
            ..setFirebaseMessagingState(token: 'tok');
          service = _newFcm(recording);
          final consent = _RecordingConsent();

          await service.bindUserContext(consentService: consent);

          // First fire: park hasConsent() mid-await so _consentChangeInProgress
          // is true when the second fire arrives.
          consent.holdNextConsent(true);
          final firstFire = consent.fire();

          // Second fire while the first is parked. The mutex must
          // short-circuit this one — no second requestPermission call.
          await consent.fire();
          expect(
            recording.requestPermissionCalls,
            0,
            reason: 'first fire still parked; second must short-circuit',
          );

          // Release the parked Future. First fire resumes, does its work.
          consent.completeHeldConsent();
          await firstFire;

          // Only the first fire's work ran. Second fire was debounced.
          expect(recording.requestPermissionCalls, 1);
        },
      );

      test('token-refresh handler bypasses cache (test seam)', () async {
        final recording = _RecordingMessaging()
          ..setFirebaseMessagingState(token: 'stale-token');
        service = _newFcm(recording);
        await service.bindUserContext(
          consentService: _RecordingConsent()..setConsent(true),
        );

        // Seed: cache the initial token.
        await service.getToken();
        final initialCalls = recording.getTokenCalls;

        // Token-refresh stream fires — production code assigns
        // _currentToken = token directly without going through getToken.
        await service.handleTokenRefreshForTest('rotated-token');

        // Subsequent getToken returns the rotated value without SDK call.
        expect(await service.getToken(), 'rotated-token');
        expect(
          recording.getTokenCalls,
          initialCalls,
          reason: 'token-refresh path must not re-query the SDK',
        );
      });
    });

    group('Token refresh and consent', () {
      late _MockUserService userService;

      setUp(() {
        userService = _MockUserService();
        when(() => userService.updateFCMToken(any())).thenAnswer((_) async {});
        service = FCMService(
          messaging: mockMessaging,
          tokenOwnership: _ownershipFor(mockMessaging),
          getUserService: () => userService,
          getRecipeRepository: () => throw StateError('not wired'),
          getSharedMenuRepository: () => throw StateError('not wired'),
          getRecipeService: () => throw StateError('not wired'),
          getPermissionService: () => _permissionFor('user-a'),
        );
      });

      test('without push consent a refreshed token is not saved', () async {
        await service.bindUserContext(
          consentService: _RecordingConsent()..setConsent(false),
        );

        await service.handleTokenRefreshForTest('rotated-token');

        verifyNever(() => userService.updateFCMToken(any()));
      });

      test('with push consent a refreshed token is saved', () async {
        await service.bindUserContext(
          consentService: _RecordingConsent()..setConsent(true),
        );

        await service.handleTokenRefreshForTest('rotated-token');

        verify(() => userService.updateFCMToken('rotated-token')).called(1);
      });
    });

    group('Sign-out', () {
      late _MockUserService userService;

      setUp(() {
        userService = _MockUserService();
        when(() => userService.updateFCMToken(any())).thenAnswer((_) async {});
      });

      test(
        'a refreshed token is not stored after the user is let go',
        () async {
          service = _newFcm(mockMessaging, getUserService: () => userService);
          await service.bindUserContext(
            consentService: _RecordingConsent()..setConsent(true),
          );

          await service.unbindUser();
          await service.handleTokenRefreshForTest('minted-by-the-deletion');

          verifyNever(() => userService.updateFCMToken(any()));
        },
      );

      test('with nobody signed in no token is asked for or stored', () async {
        final messaging = PushMessagingFake();
        service = _newFcm(
          messaging,
          userId: null,
          getUserService: () => userService,
        );
        await service.bindUserContext(
          consentService: _RecordingConsent()..setConsent(true),
        );

        expect(await service.getToken(), isNull);
        await service.handleTokenRefreshForTest('rotated');

        expect(messaging.getTokenCalls, 0);
        verifyNever(() => userService.updateFCMToken(any()));
      });

      // Signed out entirely, and replaced by the next account.
      for (final after in [null, 'user-b']) {
        test('a token Google answers with after the account became $after is '
            'neither saved nor cached', () async {
          final gate = Completer<void>();
          final messaging = PushMessagingFake()..holdGetToken = gate;
          String? signedIn = 'user-a';
          service = _newFcm(
            messaging,
            currentUser: () => signedIn,
            getUserService: () => userService,
          );
          final consent = _RecordingConsent()..setConsent(true);
          await service.bindUserContext(consentService: consent);

          await consent.fire();
          await pumpEventQueue();
          expect(messaging.getTokenCalls, 1, reason: 'the call is pending');

          signedIn = after;
          gate.complete();
          await pumpEventQueue();

          verifyNever(() => userService.updateFCMToken(any()));
          // A cached token would be answered without asking Google again.
          signedIn = 'user-a';
          await service.getToken();
          expect(messaging.getTokenCalls, 2);
        });
      }

      test(
        'a token Google answers with to the same account is saved',
        () async {
          final gate = Completer<void>();
          final messaging = PushMessagingFake()..holdGetToken = gate;
          service = _newFcm(messaging, getUserService: () => userService);
          final consent = _RecordingConsent()..setConsent(true);
          await service.bindUserContext(consentService: consent);

          await consent.fire();
          await pumpEventQueue();
          gate.complete();
          await pumpEventQueue();

          verify(() => userService.updateFCMToken(any())).called(1);
        },
      );

      test(
        'no token while the previous account\'s cannot be deleted',
        () async {
          SharedPreferences.setMockInitialValues({
            PushTokenOwnership.ownerKey: 'someone-else',
          });
          final messaging = PushMessagingFake()..failDeleteToken = true;
          service = _newFcm(messaging, getUserService: () => userService);
          await service.bindUserContext(
            consentService: _RecordingConsent()..setConsent(true),
          );

          expect(await service.getToken(), isNull);
          await service.handleTokenRefreshForTest('rotated');

          expect(messaging.getTokenCalls, 0);
          verifyNever(() => userService.updateFCMToken(any()));
        },
      );

      test('notifications on screen are removed one by one, so scheduled ones '
          'such as a cooking timer survive', () async {
        final plugin = _MockLocalNotifications();
        when(() => plugin.getActiveNotifications()).thenAnswer(
          (_) async => const [
            ActiveNotification(id: 1, tag: 'chat'),
            ActiveNotification(id: 2),
          ],
        );
        when(
          () => plugin.cancel(
            id: any(named: 'id'),
            tag: any(named: 'tag'),
          ),
        ).thenAnswer((_) async {});
        service = _newFcm(mockMessaging, localNotifications: plugin);

        await service.unbindUser();

        verify(() => plugin.cancel(id: 1, tag: 'chat')).called(1);
        verify(() => plugin.cancel(id: 2)).called(1);
        verifyNever(() => plugin.cancelAll());
      });
    });

    group('Edge Cases', () {
      test('null notification + empty data still logs cleanly', () {
        when(() => mockMessage.notification).thenReturn(null);
        when(() => mockMessage.data).thenReturn({});

        expect(
          () => service.showForegroundNotification(mockMessage),
          returnsNormally,
        );
      });

      test('empty topic name does not throw', () async {
        final recording = _RecordingMessaging();
        service = _newFcm(recording);

        await expectLater(service.subscribeToTopic(''), completes);
        expect(recording.subscribedTopics, equals(['']));
      });

      test('handles very long notification content', () {
        final longTitle = 'A' * 500;
        final longBody = 'B' * 1000;
        when(() => mockMessage.notification).thenReturn(mockNotification);
        when(() => mockNotification.title).thenReturn(longTitle);
        when(() => mockNotification.body).thenReturn(longBody);
        when(() => mockMessage.data).thenReturn({});

        expect(
          () => service.showForegroundNotification(mockMessage),
          returnsNormally,
        );
      });

      test('handles special characters in notification', () {
        when(() => mockMessage.notification).thenReturn(mockNotification);
        when(() => mockNotification.title).thenReturn('Test Recipe!');
        when(
          () => mockNotification.body,
        ).thenReturn('Koettbullar & graeddsaas');
        when(() => mockMessage.data).thenReturn({});

        expect(
          () => service.showForegroundNotification(mockMessage),
          returnsNormally,
        );
      });
    });
  });
}
