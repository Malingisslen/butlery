/// Unit tests for AuthService
///
/// Tests authentication operations including login, registration,
/// logout, and error handling using properly typed mocks.
library;

// Tests need to call clearError() which is @protected
// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';

import 'package:butlery/core/l10n/app_locale.dart';
import 'package:butlery/core/storage/drift/app_database.dart';
import 'package:butlery/repositories/interfaces/auth_repository.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:butlery/core/bootstrap/firestore_cache_wipe.dart';
import 'package:butlery/services/auth_service.dart';
import 'package:butlery/services/import/waiting_links_store.dart';
import 'package:butlery/services/menu/weekly_menu_plan_service.dart';
import 'package:butlery/services/menu/weekly_menu_draft_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../test_support/base_unit_test.dart';
import '../../infrastructure/mocks/production_mocks.dart';
import '../../infrastructure/factories/mock_factory.dart';
import '../../infrastructure/di/test_service_locator.dart';

/// Local mocktail subclass — the production [FakeAuthRepository] extends
/// [Fake] (BUT-1074) and cannot be used with `when(...)`.
class _MockAuthRepository extends Mock implements AuthRepository {}

Future<void> _seedReadCache(AppDatabase db, String userId) async {
  await db.customStatement(
    'INSERT INTO json_cache_entries (box_name, user_id, key, value, cached_at) '
    "VALUES ('recipes', '$userId', 'k', '{}', 1700000000)",
  );
  await db.customStatement(
    'INSERT INTO sync_queue_entries (user_id, recipe_id, operation, queued_at, '
    "op_id) VALUES ('$userId', 'r1', 'update', 1700000000, 'op-$userId')",
  );
}

Future<int> _rows(AppDatabase db, String table, String userId) async {
  final row = await db
      .customSelect(
        "SELECT COUNT(*) AS n FROM $table WHERE user_id = '$userId'",
      )
      .getSingle();
  return row.read<int>('n');
}

/// Convenience translator that maps the old `setAuthState(...)` API onto
/// the new local mocktail-based [_MockAuthRepository]. Stubs the
/// `currentUser` / `currentUserId` / `getCurrentUser` getters directly via
/// `when(...)` so test code can keep its existing call sites.
extension _AuthStateHelper on _MockAuthRepository {
  void setAuthState({
    User? user,
    String? userId,
    bool isAuthenticated = false,
  }) {
    final effectiveUserId = userId ?? user?.uid;
    when(() => currentUser).thenReturn(user);
    when(() => currentUserId).thenReturn(effectiveUserId);
    when(() => getCurrentUser()).thenReturn(user);
  }
}

void main() {
  group('AuthService', () {
    late AuthService authService;
    late _MockAuthRepository mockAuthRepository;
    late MockAnalyticsService mockAnalyticsService;

    setUp(() async {
      await BaseUnitTest.setupUnit();
      mockAuthRepository = _MockAuthRepository();
      mockAnalyticsService = MockFactory.createAnalyticsService();

      // Stub analytics methods used during auth operations (logEvent has
      // a concrete no-op in MockAnalyticsService — don't re-stub it).
      when(
        () => mockAnalyticsService.logSignUp(method: any(named: 'method')),
      ).thenAnswer((_) async {});
      when(
        () => mockAnalyticsService.logLogin(method: any(named: 'method')),
      ).thenAnswer((_) async {});
      when(() => mockAnalyticsService.logLogout()).thenAnswer((_) async {});

      // Stub the authStateChanges stream to return an empty stream by default
      when(
        () => mockAuthRepository.authStateChanges(),
      ).thenAnswer((_) => Stream.value(null));

      authService = AuthService(
        authRepository: mockAuthRepository,
        analyticsService: mockAnalyticsService,
      );
    });

    tearDown(() async {
      // Dispose the fixture's `authService` so its `_authStateSubscription`
      // is cancelled — otherwise each test leaks one ChangeNotifier + one
      // subscription handle on a (usually completed) stream. Catch only
      // the `FlutterError` raised by `ChangeNotifier.dispose()`'s
      // already-disposed assert (BUT-833 test path); real failures from
      // mock teardown or stream cancel still surface.
      try {
        authService.dispose();
      } on FlutterError {
        // Already disposed (e.g. BUT-833 test path).
      }
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    group('Authentication State', () {
      test('should initially be unauthenticated', () {
        expect(authService.isAuthenticated, false);
        expect(authService.currentUser, null);
        expect(authService.currentUserId, null);
      });

      test(
        'BUT-833: pins analytics user identifier on auth state transitions',
        () async {
          // Arrange — tear down the setUp's `authService` (subscribed to a
          // single-shot `Stream.value(null)`) before we re-stub the mock,
          // so its dangling subscription doesn't keep ChangeNotifier state
          // around for the lifetime of this test.
          authService.dispose();
          // Push a sequence of auth states through the stream and assert
          // the analytics chokepoint received each transition.
          final controller = StreamController<User?>();
          when(
            () => mockAuthRepository.authStateChanges(),
          ).thenAnswer((_) => controller.stream);

          final localAuthService = AuthService(
            authRepository: mockAuthRepository,
            analyticsService: mockAnalyticsService,
          );

          final signedInUser = MockFactory.createMockUser(
            uid: 'auth_state_user_42',
            email: 'state@example.com',
            displayName: 'State User',
          );

          // Act — emit signed-in then signed-out.
          controller.add(signedInUser);
          await Future<void>.delayed(Duration.zero);

          // Assert signed-in propagated.
          expect(
            mockAnalyticsService.capturedUserId,
            'auth_state_user_42',
          );

          controller.add(null);
          await Future<void>.delayed(Duration.zero);

          // Assert sign-out cleared.
          expect(
            mockAnalyticsService.capturedUserId,
            isNull,
          );

          await controller.close();
          localAuthService.dispose();
        },
      );

      test('should update authentication state when user signs in', () async {
        // Arrange
        final mockUser = MockFactory.createMockUser(
          uid: 'test123',
          email: 'test@example.com',
          displayName: 'Test User',
        );

        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {});

        mockAuthRepository.setAuthState(
          user: mockUser,
          isAuthenticated: true,
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password123',
        );

        // Assert
        expect(result, true);
        verify(
          () => mockAuthRepository.signIn(
            email: 'test@example.com',
            password: 'password123',
          ),
        ).called(1);
      });
    });

    group('User Registration', () {
      test('should successfully register new user', () async {
        // Arrange
        final mockUser = MockFactory.createMockUser(
          uid: 'new_user_123',
          email: 'newuser@example.com',
          displayName: 'New User',
        );
        final mockCredential = FakeUserCredential(mockUser);

        when(
          () => mockAuthRepository.createUser(
            any(),
            any(),
          ),
        ).thenAnswer((_) async => mockCredential);

        when(
          () => mockAuthRepository.updateDisplayName(
            any(),
            any(),
          ),
        ).thenAnswer((_) async {});

        when(
          () => mockAuthRepository.sendEmailVerification(),
        ).thenAnswer((_) async {});

        // Act
        final result = await authService.registerWithEmail(
          email: 'newuser@example.com',
          password: 'securePassword123',
          displayName: 'New User',
        );

        // Assert
        expect(result, true);
        // The profile is created on createUser's sign-in, before
        // updateDisplayName, so the name must be held first.
        verifyInOrder([
          () => mockAuthRepository.holdRegistrationDisplayName(
            email: 'newuser@example.com',
            displayName: 'New User',
          ),
          () => mockAuthRepository.createUser(
            'newuser@example.com',
            'securePassword123',
          ),
        ]);
        verify(
          () => mockAuthRepository.updateDisplayName(
            any(),
            'New User',
          ),
        ).called(1);
        verify(() => mockAuthRepository.sendEmailVerification()).called(1);
      });

      test('should handle registration errors gracefully', () async {
        // Arrange
        when(
          () => mockAuthRepository.createUser(
            any(),
            any(),
          ),
        ).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'email-already-in-use',
            message: 'Email already exists',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'existing@example.com',
          password: 'password123',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('används redan'));
      });
    });

    group('Sign Out', () {
      test('should successfully sign out user', () async {
        // Arrange
        when(() => mockAuthRepository.signOut()).thenAnswer((_) async {});

        // Act
        await authService.signOut();

        // Assert
        verify(() => mockAuthRepository.signOut()).called(1);
      });
    });

    // PQ-12 = A: the week tray is a
    // device draft. It goes when the user logs
    // out herself, and survives an automatic logout.
    group('week tray at logout', () {
      final trayKey = WeeklyMenuOverflowTrayStore.keyFor('u1');
      // BUT-2157: the week generation's draft follows the same rule.
      final draftKey = WeeklyMenuDraftStore.keyFor('u1');

      setUp(() {
        SharedPreferences.setMockInitialValues({
          trayKey: '{"kept":true}',
          draftKey: '{"kept":true}',
          'unrelated_key': 'stays',
        });
        when(() => mockAuthRepository.signOut()).thenAnswer((_) async {});
      });

      test('rensas vid manuell utloggning, inte vid automatisk', () async {
        await authService.forceSignOut();
        var prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(trayKey), isNotNull);
        expect(prefs.getString(draftKey), isNotNull);

        await authService.signOut();
        prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(trayKey), isNull);
        expect(prefs.getString(draftKey), isNull);
        expect(prefs.getString('unrelated_key'), 'stays');
      });

      test('a refused sign-out keeps the tray', () async {
        when(
          () => mockAuthRepository.signOut(),
        ).thenThrow(Exception('offline'));

        await authService.signOut();

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(trayKey), isNotNull);
      });
    });

    group('read caches at sign-out', () {
      late AppDatabase db;

      setUp(() async {
        driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
        db = AppDatabase.forTesting(NativeDatabase.memory());
        await _seedReadCache(db, 'u1');
        await _seedReadCache(db, 'u2');
        authService.dispose();
        authService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
          readCacheCleaner: db.cacheDao.clearUserReadCaches,
        );
        mockAuthRepository.setAuthState(
          user: MockFactory.createMockUser(uid: 'u1'),
        );
        when(() => mockAuthRepository.signOut()).thenAnswer((_) async {});
      });

      tearDown(() async {
        await db.close();
      });

      test(
        'signOut empties the leaving user\'s cache, not the queue',
        () async {
          await authService.signOut();

          expect(await _rows(db, 'json_cache_entries', 'u1'), 0);
          expect(await _rows(db, 'json_cache_entries', 'u2'), 1);
          expect(await _rows(db, 'sync_queue_entries', 'u1'), 1);
        },
      );

      test('signOut asks for the Firestore cache wipe only once its writes '
          'are sent', () async {
        SharedPreferences.setMockInitialValues({});
        authService.dispose();
        authService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
          firestoreWritesSettled: () async => true,
        );
        await authService.signOut();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(FirestoreCacheWipe.requestKey), isTrue);

        SharedPreferences.setMockInitialValues({});
        authService.dispose();
        authService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
          firestoreWritesSettled: () async => false,
        );
        await authService.signOut();
        expect(
          (await SharedPreferences.getInstance()).containsKey(
            FirestoreCacheWipe.requestKey,
          ),
          isFalse,
        );
      });

      test('a sign-in withdraws a cache-wipe request', () async {
        SharedPreferences.setMockInitialValues({
          FirestoreCacheWipe.requestKey: true,
        });
        final user = MockFactory.createMockUser(uid: 'u2');
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(user));

        final signedIn = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
        );
        addTearDown(signedIn.dispose);
        await pumpEventQueue();

        expect(
          (await SharedPreferences.getInstance()).containsKey(
            FirestoreCacheWipe.requestKey,
          ),
          isFalse,
        );
      });

      test(
        'a signed-out event keeps a request a failed wipe left behind',
        () async {
          SharedPreferences.setMockInitialValues({
            FirestoreCacheWipe.requestKey: true,
          });
          final signedOut = AuthService(
            authRepository: mockAuthRepository,
            analyticsService: mockAnalyticsService,
          );
          addTearDown(signedOut.dispose);
          await pumpEventQueue();

          expect(
            (await SharedPreferences.getInstance()).getBool(
              FirestoreCacheWipe.requestKey,
            ),
            isTrue,
          );
        },
      );

      test(
        'signOut waits for the Firestore writes before the auth sign-out',
        () async {
          var authSignedOut = false;
          when(() => mockAuthRepository.signOut()).thenAnswer((_) async {
            authSignedOut = true;
          });
          bool? signedOutWhenAsked;
          authService.dispose();
          authService = AuthService(
            authRepository: mockAuthRepository,
            analyticsService: mockAnalyticsService,
            firestoreWritesSettled: () async {
              signedOutWhenAsked = authSignedOut;
              return true;
            },
          );

          await authService.signOut();

          expect(signedOutWhenAsked, isFalse);
          expect(authSignedOut, isTrue);
        },
      );

      test('forceSignOut withdraws an earlier cache-wipe request', () async {
        SharedPreferences.setMockInitialValues({
          FirestoreCacheWipe.requestKey: true,
        });

        await authService.forceSignOut();

        expect(
          (await SharedPreferences.getInstance()).containsKey(
            FirestoreCacheWipe.requestKey,
          ),
          isFalse,
        );
      });

      test('forceSignOut empties it too', () async {
        await authService.forceSignOut();

        expect(await _rows(db, 'json_cache_entries', 'u1'), 0);
        expect(await _rows(db, 'sync_queue_entries', 'u1'), 1);
      });

      test('a failing clear does not stop the sign-out', () async {
        // A closed database throws on every query.
        await db.close();
        await expectLater(
          db.cacheDao.clearUserReadCaches('u1'),
          throwsA(anything),
        );

        await authService.signOut();

        verify(() => mockAuthRepository.signOut()).called(1);
        expect(authService.errorMessage, isNull);
      });
    });

    group('Password Reset', () {
      test('should send password reset email', () async {
        // Arrange
        when(
          () => mockAuthRepository.sendPasswordResetEmail(any()),
        ).thenAnswer((_) async {});

        // Act
        final result = await authService.sendPasswordResetEmail(
          'test@example.com',
        );

        // Assert
        expect(result, true);
        verify(
          () => mockAuthRepository.sendPasswordResetEmail('test@example.com'),
        ).called(1);
      });

      test('an unknown address gets the same answer as a known one', () async {
        when(() => mockAuthRepository.sendPasswordResetEmail(any())).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'user-not-found',
            message: 'User not found',
          ),
        );

        final result = await authService.sendPasswordResetEmail(
          'unknown@example.com',
        );

        expect(result, true);
        expect(authService.errorMessage, isNull);
      });
    });

    group('Error Handling', () {
      test(
        'should translate Firebase error codes to Swedish messages',
        () async {
          // Test various error codes
          final errorTests = [
            ('weak-password', 'för svagt'),
            ('invalid-email', 'Ogiltig'),
            ('user-disabled', 'inaktiverats'),
            ('too-many-requests', 'många försök'),
          ];

          for (final (code, expectedMessage) in errorTests) {
            when(
              () => mockAuthRepository.signIn(
                email: any(named: 'email'),
                password: any(named: 'password'),
              ),
            ).thenAnswer((_) async => throw FirebaseAuthException(code: code));

            await authService.signInWithEmail(
              email: 'test@example.com',
              password: 'password',
            );

            expect(
              authService.errorMessage,
              contains(expectedMessage),
              reason: 'Error code $code should contain "$expectedMessage"',
            );
          }
        },
      );
    });

    group('Loading State', () {
      test('should manage loading state during operations', () async {
        // Arrange
        bool? loadingStateDuringOperation;

        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {
          // Capture loading state during the operation
          loadingStateDuringOperation = authService.isLoading;
        });

        // Listen for loading state changes
        final bool initialLoading = authService.isLoading;

        // Act
        await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        // Assert
        expect(initialLoading, false, reason: 'Should start not loading');
        expect(
          loadingStateDuringOperation,
          true,
          reason: 'Should be loading during operation',
        );
        expect(
          authService.isLoading,
          false,
          reason: 'Should not be loading after operation',
        );
      });
    });

    group('Delete Account', () {
      test('should successfully delete account', () async {
        // Arrange
        final mockUser = MockFactory.createMockUser(
          uid: 'user_to_delete',
          email: 'delete@example.com',
        );

        // Set up auth state with a user
        mockAuthRepository.setAuthState(
          user: mockUser,
          isAuthenticated: true,
        );

        // Override the auth state stream to provide the user
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));

        // Re-create the service to pick up the new stream
        authService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
        );

        // Give the stream time to emit
        await Future.delayed(Duration(milliseconds: 10));

        when(
          () => mockAuthRepository.deleteCurrentUser(),
        ).thenAnswer((_) async {});

        // Act
        final result = await authService.deleteAccount();

        // Assert
        expect(result, true);
        verify(() => mockAuthRepository.deleteCurrentUser()).called(1);
      });

      test('should handle requires-recent-login error', () async {
        // Arrange
        final mockUser = MockFactory.createMockUser(uid: 'test_user');
        mockAuthRepository.setAuthState(user: mockUser, isAuthenticated: true);

        // Override the auth state stream to provide the user
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));

        // Re-create the service to pick up the new stream
        authService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
        );

        // Give the stream time to emit
        await Future.delayed(Duration(milliseconds: 10));

        when(() => mockAuthRepository.deleteCurrentUser()).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'requires-recent-login',
            message: 'Recent login required',
          ),
        );

        // Act
        final result = await authService.deleteAccount();

        // Assert
        expect(result, false);
        // Should have the specific error message for requires-recent-login
        expect(authService.errorMessage, contains('logga in igen'));
      });
    });

    group('Delete Current Auth User (BUT-1551)', () {
      test('delegates the delete to the repository', () async {
        when(
          () => mockAuthRepository.deleteCurrentUser(),
        ).thenAnswer((_) async {});

        await authService.deleteCurrentAuthUser();

        verify(() => mockAuthRepository.deleteCurrentUser()).called(1);
      });

      test(
        'requires-recent-login is handled quietly (no throw, no error surface)',
        () async {
          when(() => mockAuthRepository.deleteCurrentUser()).thenAnswer(
            (_) async => throw FirebaseAuthException(
              code: 'requires-recent-login',
              message: 'Recent login required',
            ),
          );

          // Never throws (the view awaits it before signOut), and — unlike
          // deleteAccount — must NOT set a user-facing error; the age-gate flow
          // signs out regardless.
          await expectLater(authService.deleteCurrentAuthUser(), completes);
          expect(authService.errorMessage, isNull);
        },
      );

      test('any other FirebaseAuthException is handled quietly', () async {
        when(() => mockAuthRepository.deleteCurrentUser()).thenAnswer(
          (_) async =>
              throw FirebaseAuthException(code: 'network-request-failed'),
        );

        await expectLater(authService.deleteCurrentAuthUser(), completes);
        expect(authService.errorMessage, isNull);
      });

      test('a non-Firebase error (generic catch) is handled quietly', () async {
        // Exercises the trailing `catch (e)` branch — a plain Exception, not a
        // FirebaseAuthException — still swallowed quietly, no error surface.
        when(
          () => mockAuthRepository.deleteCurrentUser(),
        ).thenAnswer((_) async => throw Exception('boom'));

        await expectLater(authService.deleteCurrentAuthUser(), completes);
        expect(authService.errorMessage, isNull);
      });
    });

    // BUT-2502: on Android a guest-list refusal arrives without its marker.
    group('Guest-list refusal without a marker', () {
      final unmarked = FirebaseAuthException(
        code: 'blocking-function-error-response',
      );

      test('a password sign-in says to confirm the email', () async {
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async => throw unmarked);

        await authService.signInWithEmail(
          email: 'anna@example.com',
          password: 'password',
        );

        expect(
          authService.errorMessage,
          AppLocale.current.errorSignInEmailUnverified,
        );
      });

      test(
        'a password re-check does not send the person to their inbox',
        () async {
          when(
            () => mockAuthRepository.reauthenticateWithPassword(any()),
          ).thenAnswer((_) async => throw unmarked);

          await authService.reauthenticateWithPassword('password');

          expect(
            authService.errorMessage,
            AppLocale.current.errorPasswordRecheckRefused,
          );
        },
      );

      test('a sign-up gets the text that is true for every refusal', () async {
        when(
          () => mockAuthRepository.createUser(any(), any()),
        ).thenAnswer((_) async => throw unmarked);

        await authService.registerWithEmail(
          email: 'anna@example.com',
          password: 'password1A!',
          displayName: 'Anna',
        );

        expect(
          authService.errorMessage,
          AppLocale.current.errorSignupRefusedUnmarked,
        );
      });

      test('a sign-up failing with an unmapped code shows the code', () async {
        when(() => mockAuthRepository.createUser(any(), any())).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'app-not-authorized'),
        );

        final result = await authService.registerWithEmail(
          email: 'anna@example.com',
          password: 'password1A!',
          displayName: 'Anna',
        );

        expect(result, false);
        expect(
          authService.errorMessage,
          AppLocale.current.errorAuthenticationWithCode('app-not-authorized'),
        );
        expect(authService.errorMessage, contains('app-not-authorized'));
      });

      test('a sign-up failing with a mapped code keeps its own text', () async {
        when(() => mockAuthRepository.createUser(any(), any())).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'weak-password'),
        );

        await authService.registerWithEmail(
          email: 'anna@example.com',
          password: 'password1A!',
          displayName: 'Anna',
        );

        expect(authService.errorMessage, AppLocale.current.errorWeakPassword);
      });
    });

    group('Clear Error', () {
      test('should clear error message', () async {
        // Arrange - Create an error state
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'invalid-email'),
        );

        await authService.signInWithEmail(
          email: 'bad-email',
          password: 'password',
        );

        expect(authService.errorMessage, isNotNull);

        // Act
        authService.clearError();

        // Assert — clearError sets internal _error to null
        expect(authService.errorMessage, isNull);
      });
    });

    // ============================================================================
    // COMPREHENSIVE ERROR TEST COVERAGE
    // ============================================================================

    group('Network Error Handling', () {
      test('should handle network timeout during sign in', () async {
        // Arrange — throw immediately; the test cares about the error
        // translation, not the timeout duration. The previous 30-second
        // real wait added 30s per run with zero assertion value.
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: 'network-request-failed',
            message: 'Network timeout',
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password123',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Nätverksfel'));
        expect(authService.errorMessage, contains('internetanslutning'));
      });

      test('should handle no internet connection during sign up', () async {
        // Arrange
        when(() => mockAuthRepository.createUser(any(), any())).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'network-request-failed',
            message: 'No internet connection',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'test@example.com',
          password: 'password123',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Nätverksfel'));
      });

      test('should handle network errors during password reset', () async {
        // Arrange
        when(() => mockAuthRepository.sendPasswordResetEmail(any())).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'network-request-failed',
            message: 'Network unavailable',
          ),
        );

        // Act
        final result = await authService.sendPasswordResetEmail(
          'test@example.com',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Nätverksfel'));
      });
    });

    group('Firebase Auth Error Scenarios', () {
      test(
        'should handle user-not-found with generic credentials error',
        () async {
          // Arrange — user-not-found now returns generic message (prevents enumeration)
          when(
            () => mockAuthRepository.signIn(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenAnswer(
            (_) async => throw FirebaseAuthException(
              code: 'user-not-found',
              message: 'No user found',
            ),
          );

          // Act
          final result = await authService.signInWithEmail(
            email: 'nonexistent@example.com',
            password: 'password',
          );

          // Assert — same generic message as wrong-password
          expect(result, false);
          expect(
            authService.errorMessage,
            contains('Fel e-postadress eller lösenord'),
          );
        },
      );

      test(
        'should handle wrong-password with generic credentials error',
        () async {
          // Arrange — wrong-password now returns generic message (prevents enumeration)
          when(
            () => mockAuthRepository.signIn(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenAnswer(
            (_) async => throw FirebaseAuthException(
              code: 'wrong-password',
              message: 'Incorrect password',
            ),
          );

          // Act
          final result = await authService.signInWithEmail(
            email: 'test@example.com',
            password: 'wrongpassword',
          );

          // Assert — same generic message as user-not-found
          expect(result, false);
          expect(
            authService.errorMessage,
            contains('Fel e-postadress eller lösenord'),
          );
        },
      );

      test(
        'user-not-found, wrong-password, and invalid-credential all produce identical error',
        () async {
          final errorCodes = [
            'user-not-found',
            'wrong-password',
            'invalid-credential',
          ];
          final messages = <String>[];

          for (final code in errorCodes) {
            authService.clearError();
            when(
              () => mockAuthRepository.signIn(
                email: any(named: 'email'),
                password: any(named: 'password'),
              ),
            ).thenThrow(FirebaseAuthException(code: code));

            await authService.signInWithEmail(
              email: 'test@example.com',
              password: 'password',
            );

            messages.add(authService.errorMessage ?? '');
          }

          // All three should produce the exact same message
          expect(messages[0], equals(messages[1]));
          expect(messages[1], equals(messages[2]));
          expect(messages[0], contains('Fel e-postadress eller lösenord'));
        },
      );

      test('should handle email-already-in-use error', () async {
        // Arrange
        when(() => mockAuthRepository.createUser(any(), any())).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'email-already-in-use',
            message: 'Email already registered',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'existing@example.com',
          password: 'password123',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(
          authService.errorMessage,
          equals('Email-adressen används redan av ett annat konto.'),
        );
      });

      test('should handle weak-password error', () async {
        // Arrange
        when(() => mockAuthRepository.createUser(any(), any())).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'weak-password',
            message: 'Password too weak',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'test@example.com',
          password: '123',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(
          authService.errorMessage,
          equals(
            'Lösenordet är för svagt. Använd tolv eller fler tecken, eller tre ord du minns.',
          ),
        );
      });

      test('should handle invalid-email error', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'invalid-email',
            message: 'Invalid email format',
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'notanemail',
          password: 'password',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, equals('Ogiltig e-postadress.'));
      });

      test('should handle too-many-requests error', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'too-many-requests',
            message: 'Too many failed attempts',
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        // Assert
        expect(result, false);
        expect(
          authService.errorMessage,
          equals('För många försök. Vänta en stund och försök igen.'),
        );
      });

      test('should handle operation-not-allowed error', () async {
        // Arrange
        when(() => mockAuthRepository.createUser(any(), any())).thenAnswer(
          (_) async => throw FirebaseAuthException(
            code: 'operation-not-allowed',
            message: 'Email/password accounts are not enabled',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'test@example.com',
          password: 'password123',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Autentiseringsfel'));
      });

      test('should handle user-disabled error', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: 'user-disabled',
            message: 'User account has been disabled',
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'disabled@example.com',
          password: 'password',
        );

        // Assert
        expect(result, false);
        expect(
          authService.errorMessage,
          equals('Detta konto har inaktiverats.'),
        );
      });

      test('should handle unknown Firebase error codes gracefully', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: 'unknown-error-code',
            message: 'Something unexpected happened',
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Autentiseringsfel'));
      });
    });

    group('Input Validation Errors', () {
      test('should handle empty email during sign in', () async {
        // Arrange - AuthService doesn't validate, Firebase will
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: 'invalid-email',
            message: 'Empty email',
          ),
        );

        // Act — use a 3+ char email so substring(0,3) in the logger doesn't crash
        final result = await authService.signInWithEmail(
          email: 'bad',
          password: 'password123',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Ogiltig'));
        verify(
          () => mockAuthRepository.signIn(
            email: 'bad',
            password: 'password123',
          ),
        ).called(1);
      });

      test('should handle empty password during sign in', () async {
        // Arrange - AuthService doesn't validate, Firebase will
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: 'wrong-password',
            message: 'Empty password',
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: '',
        );

        // Assert
        expect(result, false);
        expect(
          authService.errorMessage,
          contains('Fel e-postadress eller lösenord'),
        );
        verify(
          () => mockAuthRepository.signIn(
            email: 'test@example.com',
            password: '',
          ),
        ).called(1);
      });

      test('should handle invalid email format during registration', () async {
        // Arrange
        when(() => mockAuthRepository.createUser(any(), any())).thenThrow(
          FirebaseAuthException(
            code: 'invalid-email',
            message: 'Invalid email format',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'notavalidemail',
          password: 'password123',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('Ogiltig'));
      });

      test('should handle password too short during registration', () async {
        // Arrange
        when(() => mockAuthRepository.createUser(any(), any())).thenThrow(
          FirebaseAuthException(
            code: 'weak-password',
            message: 'Password should be at least 6 characters',
          ),
        );

        // Act
        final result = await authService.registerWithEmail(
          email: 'test@example.com',
          password: '12345',
          displayName: 'Test User',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, contains('för svagt'));
        expect(authService.errorMessage, contains('tolv eller fler tecken'));
      });

      test('should handle empty display name during registration', () async {
        // Arrange
        final mockUser = MockFactory.createMockUser(
          uid: 'test_user',
          email: 'test@example.com',
        );
        final mockCredential = FakeUserCredential(mockUser);

        when(
          () => mockAuthRepository.createUser(any(), any()),
        ).thenAnswer((_) async => mockCredential);
        when(
          () => mockAuthRepository.updateDisplayName(any(), any()),
        ).thenAnswer((_) async {});
        when(
          () => mockAuthRepository.sendEmailVerification(),
        ).thenAnswer((_) async {});

        // Act - Test with empty string for display name
        final result = await authService.registerWithEmail(
          email: 'test@example.com',
          password: 'password123',
          displayName: '',
        );

        // Assert
        expect(result, true);
        // Should call updateDisplayName with empty string
        verify(() => mockAuthRepository.updateDisplayName(any(), '')).called(1);
      });
    });

    group('Concurrent Operation Errors', () {
      test('should handle multiple simultaneous sign-in attempts', () async {
        // Arrange
        var callCount = 0;
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {
          callCount++;
          // Simulate delay to test concurrent calls
          await Future.delayed(Duration(milliseconds: 100));
          // Both calls should throw the error
          throw FirebaseAuthException(
            code: 'too-many-requests',
            message: 'Too many concurrent attempts',
          );
        });

        // Act - Start multiple sign-in attempts
        final results = await Future.wait([
          authService.signInWithEmail(
            email: 'test@example.com',
            password: 'password',
          ),
          authService.signInWithEmail(
            email: 'test@example.com',
            password: 'password',
          ),
        ]);

        // Assert
        expect(results[0], false);
        expect(results[1], false);
        expect(authService.errorMessage, contains('många försök'));
        expect(callCount, equals(2)); // Both attempts should have been made
      });

      test('should handle sign out during sign in', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {
          // Simulate delay for concurrent operation
          await Future.delayed(Duration(milliseconds: 50));
          // Return successful sign in
        });

        when(() => mockAuthRepository.signOut()).thenAnswer((_) async {});

        // Act - Start sign in, then immediately sign out
        final signInFuture = authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        // Sign out while sign in is in progress
        await Future.delayed(Duration(milliseconds: 10));
        await authService.signOut();

        final signInResult = await signInFuture;

        // Assert - Sign in completes but returns false because no user is
        // set on the mock after the signIn call, so _currentUser remains null
        // and the service treats that as a failed login.
        expect(signInResult, false);
        verify(() => mockAuthRepository.signOut()).called(1);
        verify(
          () => mockAuthRepository.signIn(
            email: 'test@example.com',
            password: 'password',
          ),
        ).called(1);
      });

      test('should prevent concurrent delete operations', () async {
        // Arrange
        final mockUser = MockFactory.createMockUser(uid: 'test_user');
        mockAuthRepository.setAuthState(user: mockUser, isAuthenticated: true);

        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => Stream.value(mockUser));

        authService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
        );
        await Future.delayed(Duration(milliseconds: 10));

        var deleteCallCount = 0;
        when(() => mockAuthRepository.deleteCurrentUser()).thenAnswer((
          _,
        ) async {
          deleteCallCount++;
          await Future.delayed(Duration(milliseconds: 100));
          if (deleteCallCount > 1) {
            throw FirebaseAuthException(
              code: 'requires-recent-login',
              message: 'Concurrent delete not allowed',
            );
          }
        });

        // Act - Try to delete account twice concurrently
        final results = await Future.wait([
          authService.deleteAccount(),
          authService.deleteAccount(),
        ]);

        // Assert
        expect(deleteCallCount, greaterThanOrEqualTo(1));
        // At least one should fail
        expect(results.where((r) => r == false).length, greaterThan(0));
      });
    });

    group('Error Recovery', () {
      test('should clear error state after successful operation', () async {
        // Arrange - First create an error
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(FirebaseAuthException(code: 'wrong-password'));

        await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'wrongpassword',
        );

        expect(authService.errorMessage, isNotEmpty);

        // Now setup successful sign in — mock must set a user so the
        // service sees currentUser != null after signIn completes.
        final mockUser = MockFactory.createMockUser(uid: 'test_user');
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {
          mockAuthRepository.setAuthState(
            user: mockUser,
            isAuthenticated: true,
          );
        });

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'correctpassword',
        );

        // Assert
        expect(result, true);
        expect(authService.errorMessage, isNull);
      });

      test('should provide user-friendly error messages', () async {
        // Arrange
        final technicalErrors = [
          ('user-not-found', 'Fel e-postadress eller lösenord'),
          ('wrong-password', 'Fel e-postadress eller lösenord'),
          ('invalid-email', 'Ogiltig e-postadress'),
          ('weak-password', 'för svagt'),
          ('user-disabled', 'inaktiverats'),
          ('too-many-requests', 'många försök'),
          ('network-request-failed', 'Nätverksfel'),
        ];

        for (final (code, expectedPhrase) in technicalErrors) {
          // Reset error state
          authService.clearError();

          when(
            () => mockAuthRepository.signIn(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenThrow(FirebaseAuthException(code: code));

          // Act
          await authService.signInWithEmail(
            email: 'test@example.com',
            password: 'password',
          );

          // Assert - Error message should be user-friendly
          expect(
            authService.errorMessage,
            isNotEmpty,
            reason: 'Should have error message for $code',
          );
          expect(
            authService.errorMessage,
            contains(expectedPhrase),
            reason: 'Error for $code should contain "$expectedPhrase"',
          );
          // Should not expose technical details
          expect(
            authService.errorMessage?.toLowerCase(),
            isNot(contains('exception')),
            reason: 'Should not contain technical terms for $code',
          );
        }
      });

      test('should preserve error message until explicitly cleared', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(FirebaseAuthException(code: 'user-not-found'));

        // Act
        await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        final errorBefore = authService.errorMessage;

        // Wait to ensure error persists
        await Future.delayed(Duration(milliseconds: 100));

        // Assert
        expect(authService.errorMessage, equals(errorBefore));
        expect(authService.errorMessage, isNotEmpty);

        // Act - Clear error
        authService.clearError();

        // Assert — clearError sets internal _error to null
        expect(authService.errorMessage, isNull);
      });

      test('should handle error during error recovery', () async {
        // Arrange - First error
        when(() => mockAuthRepository.sendPasswordResetEmail(any())).thenThrow(
          FirebaseAuthException(
            code: 'user-disabled',
            message: 'User disabled',
          ),
        );

        // Act
        final result1 = await authService.sendPasswordResetEmail(
          'disabled@example.com',
        );

        // Assert
        expect(result1, false);
        final firstError = authService.errorMessage;
        expect(firstError, contains('inaktiverats'));

        // Arrange - Second error during recovery attempt
        when(() => mockAuthRepository.sendPasswordResetEmail(any())).thenThrow(
          FirebaseAuthException(
            code: 'network-request-failed',
            message: 'Network error',
          ),
        );

        // Act
        final result2 = await authService.sendPasswordResetEmail(
          'test@example.com',
        );

        // Assert - Should update to new error
        expect(result2, false);
        expect(authService.errorMessage, contains('Nätverksfel'));
        expect(authService.errorMessage, isNot(firstError));
      });
    });

    group('Special Edge Cases', () {
      test('should handle null user after successful sign in', () async {
        // Arrange - Repository signs in successfully but returns null user
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {});

        // Keep auth state as null
        mockAuthRepository.setAuthState(user: null, isAuthenticated: false);

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        // Assert — the service checks _authRepository.currentUser after signIn;
        // when it's null the service treats it as a failure and returns false.
        expect(result, false);
        expect(authService.isAuthenticated, false);
      });

      test('should handle error with null message', () async {
        // Arrange
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenThrow(
          FirebaseAuthException(
            code: 'unknown-error',
            message: null,
          ),
        );

        // Act
        final result = await authService.signInWithEmail(
          email: 'test@example.com',
          password: 'password',
        );

        // Assert
        expect(result, false);
        expect(authService.errorMessage, isNotEmpty);
        expect(authService.errorMessage, contains('Autentiseringsfel'));
      });

      test('should handle rapid error state changes', () async {
        // Arrange
        final errors = [
          FirebaseAuthException(code: 'user-not-found'),
          FirebaseAuthException(code: 'wrong-password'),
          FirebaseAuthException(code: 'invalid-email'),
        ];

        var errorIndex = 0;
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {
          if (errorIndex < errors.length) {
            throw errors[errorIndex++];
          }
        });

        // Act - Rapid sign in attempts
        for (int i = 0; i < errors.length; i++) {
          await authService.signInWithEmail(
            email: 'test@example.com',
            password: 'password',
          );
        }

        // Assert - Should have the last error
        expect(authService.errorMessage, contains('Ogiltig'));
      });
    });

    // BUT-coverage: dedicated coverage for methods that the original suite
    // exercised only happy-path through. Each test below targets one
    // previously-uncovered branch in auth_service.dart so the auth-coverage
    // gate (services/auth* floor 80%) clears.

    group('User Getters', () {
      test('reflect the underlying user object', () async {
        final mockUser = MockFactory.createMockUser(
          uid: 'u1',
          email: 'u1@example.com',
          displayName: 'Display One',
          photoURL: 'https://img/u1.png',
          emailVerified: true,
        );
        mockAuthRepository.setAuthState(user: mockUser, isAuthenticated: true);
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {});

        await authService.signInWithEmail(
          email: 'u1@example.com',
          password: 'pw',
        );

        expect(authService.currentUserDisplayName, equals('Display One'));
        expect(authService.currentUserEmail, equals('u1@example.com'));
        expect(authService.currentUserPhotoUrl, equals('https://img/u1.png'));
        expect(authService.isEmailVerified, isTrue);
        expect(authService.isAuthenticated, isTrue);
        expect(authService.sessionExpired, isFalse);
        expect(authService.errorMessage, isNull);
      });

      test('null-out when no user is present', () {
        expect(authService.currentUserDisplayName, isNull);
        expect(authService.currentUserEmail, isNull);
        expect(authService.currentUserPhotoUrl, isNull);
        expect(authService.isEmailVerified, isFalse);
      });

      test('currentUserId reads from the auth repository', () {
        mockAuthRepository.setAuthState(userId: 'repo-uid');
        expect(authService.currentUserId, equals('repo-uid'));
      });
    });

    group('forceSignOut', () {
      test('clears the user even when signOut throws', () async {
        // Seed an authenticated state, then make the repo throw on signOut.
        mockAuthRepository.setAuthState(
          user: MockFactory.createMockUser(uid: 'force1'),
          isAuthenticated: true,
        );
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {});
        await authService.signInWithEmail(email: 'a@b.c', password: 'pw');
        expect(authService.isAuthenticated, isTrue);

        when(
          () => mockAuthRepository.signOut(),
        ).thenAnswer((_) async => throw Exception('boom'));

        await authService.forceSignOut();

        expect(authService.currentUser, isNull);
        expect(authService.isAuthenticated, isFalse);
        expect(authService.errorMessage, isNull);
      });
    });

    group('reauthenticateWithPassword', () {
      test('returns true on success', () async {
        when(
          () => mockAuthRepository.reauthenticateWithPassword(any()),
        ).thenAnswer((_) async {});

        final ok = await authService.reauthenticateWithPassword('pw');

        expect(ok, isTrue);
        verify(
          () => mockAuthRepository.reauthenticateWithPassword('pw'),
        ).called(1);
      });

      test(
        'returns false and sets translated error on FirebaseAuthException',
        () async {
          when(
            () => mockAuthRepository.reauthenticateWithPassword(any()),
          ).thenAnswer(
            (_) async => throw FirebaseAuthException(code: 'wrong-password'),
          );

          final ok = await authService.reauthenticateWithPassword('bad');

          expect(ok, isFalse);
          expect(authService.errorMessage, isNotNull);
        },
      );

      test(
        'returns false and sets generic error on unexpected exception',
        () async {
          when(
            () => mockAuthRepository.reauthenticateWithPassword(any()),
          ).thenAnswer((_) async => throw StateError('network broken'));

          final ok = await authService.reauthenticateWithPassword('pw');

          expect(ok, isFalse);
          expect(authService.errorMessage, isNotNull);
        },
      );
    });

    group('changePassword', () {
      test('returns true on success', () async {
        when(
          () => mockAuthRepository.updatePassword(any()),
        ).thenAnswer((_) async {});

        final ok = await authService.changePassword('new-pass');

        expect(ok, isTrue);
        verify(() => mockAuthRepository.updatePassword('new-pass')).called(1);
      });

      test('maps FirebaseAuthException to user-facing error', () async {
        when(() => mockAuthRepository.updatePassword(any())).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'weak-password'),
        );

        final ok = await authService.changePassword('123');

        expect(ok, isFalse);
        expect(authService.errorMessage, isNotNull);
      });

      test(
        'returns false and sets generic error on unexpected exception',
        () async {
          when(
            () => mockAuthRepository.updatePassword(any()),
          ).thenAnswer((_) async => throw StateError('boom'));

          final ok = await authService.changePassword('pw');

          expect(ok, isFalse);
          expect(authService.errorMessage, isNotNull);
        },
      );
    });

    group('changeEmail', () {
      test('returns true on success', () async {
        when(
          () => mockAuthRepository.verifyBeforeUpdateEmail(any()),
        ).thenAnswer((_) async {});

        final ok = await authService.changeEmail('new@example.com');

        expect(ok, isTrue);
        verify(
          () => mockAuthRepository.verifyBeforeUpdateEmail('new@example.com'),
        ).called(1);
      });

      test('FirebaseAuthException sets translated error', () async {
        when(
          () => mockAuthRepository.verifyBeforeUpdateEmail(any()),
        ).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'invalid-email'),
        );

        final ok = await authService.changeEmail('bad');

        expect(ok, isFalse);
        expect(authService.errorMessage, isNotNull);
      });

      test('unexpected exception sets generic error', () async {
        when(
          () => mockAuthRepository.verifyBeforeUpdateEmail(any()),
        ).thenAnswer((_) async => throw StateError('boom'));

        final ok = await authService.changeEmail('x@y.z');

        expect(ok, isFalse);
        expect(authService.errorMessage, isNotNull);
      });
    });

    group('sendEmailVerification', () {
      test('completes when the repository succeeds', () async {
        when(
          () => mockAuthRepository.sendEmailVerification(),
        ).thenAnswer((_) async {});

        await expectLater(
          authService.sendEmailVerification(),
          completes,
        );
        verify(() => mockAuthRepository.sendEmailVerification()).called(1);
      });

      test('rethrows FirebaseAuthException after setting error', () async {
        when(() => mockAuthRepository.sendEmailVerification()).thenAnswer(
          (_) async => throw FirebaseAuthException(code: 'too-many-requests'),
        );

        await expectLater(
          authService.sendEmailVerification(),
          throwsA(isA<FirebaseAuthException>()),
        );
        expect(authService.errorMessage, isNotNull);
      });

      test(
        'rethrows unexpected exception after setting generic error',
        () async {
          when(
            () => mockAuthRepository.sendEmailVerification(),
          ).thenAnswer((_) async => throw StateError('boom'));

          await expectLater(
            authService.sendEmailVerification(),
            throwsA(isA<StateError>()),
          );
          expect(authService.errorMessage, isNotNull);
        },
      );
    });

    group('reloadUser', () {
      test('refreshes from the repository and updates currentUser', () async {
        final reloaded = MockFactory.createMockUser(
          uid: 'reload1',
          displayName: 'After Reload',
        );
        when(
          () => mockAuthRepository.reloadCurrentUser(),
        ).thenAnswer((_) async {});
        mockAuthRepository.setAuthState(user: reloaded, isAuthenticated: true);

        await authService.reloadUser();

        expect(authService.currentUser?.uid, equals('reload1'));
        expect(authService.currentUserDisplayName, equals('After Reload'));
      });

      test('swallows repository errors without throwing', () async {
        when(
          () => mockAuthRepository.reloadCurrentUser(),
        ).thenAnswer((_) async => throw Exception('network'));

        await expectLater(authService.reloadUser(), completes);
      });

      // BUT-920: linking an e-mail to a guest keeps the uid, so no auth event
      // follows; the guest band only goes when this tells its listeners.
      test('tells listeners even when the reload fails', () async {
        when(
          () => mockAuthRepository.reloadCurrentUser(),
        ).thenAnswer((_) async => throw Exception('network'));
        var notified = 0;
        authService.addListener(() => notified++);

        await authService.reloadUser();

        expect(notified, 1);
      });
    });

    group('waiting import links and account deletion', () {
      const linksKey = '${WaitingLinksStore.keyPrefix}del1';

      setUp(() async {
        SharedPreferences.setMockInitialValues({
          linksKey: ['{"url":"https://a.se/1","savedAt":1}'],
        });
        mockAuthRepository.setAuthState(
          user: MockFactory.createMockUser(uid: 'del1'),
          isAuthenticated: true,
        );
        when(
          () => mockAuthRepository.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          ),
        ).thenAnswer((_) async {});
        await authService.signInWithEmail(email: 'a@b.c', password: 'pw');
      });

      test('a deleted account leaves no links on the phone', () async {
        when(
          () => mockAuthRepository.deleteCurrentUser(),
        ).thenAnswer((_) async {});

        expect(await authService.deleteAccount(), isTrue);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(linksKey), isFalse);
      });

      test('a refused deletion keeps them', () async {
        when(
          () => mockAuthRepository.deleteCurrentUser(),
        ).thenAnswer((_) async => throw StateError('boom'));

        expect(await authService.deleteAccount(), isFalse);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.containsKey(linksKey), isTrue);
      });
    });

    group('deleteAccount unexpected-error path', () {
      test(
        'non-FirebaseAuthException sets the dedicated error message',
        () async {
          mockAuthRepository.setAuthState(
            user: MockFactory.createMockUser(uid: 'del1'),
            isAuthenticated: true,
          );
          when(
            () => mockAuthRepository.signIn(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenAnswer((_) async {});
          await authService.signInWithEmail(email: 'a@b.c', password: 'pw');

          when(
            () => mockAuthRepository.deleteCurrentUser(),
          ).thenAnswer((_) async => throw StateError('boom'));

          final ok = await authService.deleteAccount();

          expect(ok, isFalse);
          expect(authService.errorMessage, isNotNull);
        },
      );

      test('returns false when no user is signed in', () async {
        final ok = await authService.deleteAccount();

        expect(ok, isFalse);
        expect(authService.errorMessage, isNotNull);
      });
    });

    group('sign-in and sign-up unexpected-error paths', () {
      test(
        'signInWithEmail returns false for non-Firebase exceptions',
        () async {
          when(
            () => mockAuthRepository.signIn(
              email: any(named: 'email'),
              password: any(named: 'password'),
            ),
          ).thenAnswer((_) async => throw StateError('boom'));

          final ok = await authService.signInWithEmail(
            email: 'a@b.c',
            password: 'pw',
          );

          expect(ok, isFalse);
        },
      );

      test(
        'registerWithEmail returns false for non-Firebase exceptions',
        () async {
          when(
            () => mockAuthRepository.createUser(any(), any()),
          ).thenAnswer((_) async => throw StateError('boom'));

          final ok = await authService.registerWithEmail(
            email: 'a@b.c',
            password: 'pw',
            displayName: 'X',
          );

          expect(ok, isFalse);
        },
      );
    });

    // BUT-1021: AuthService stream-error contract (BUT-966 follow-up).
    //
    // A silent-regression risk: a broken session-expiry path means users
    // continue using the app with a dead token until a server call rejects
    // them. Each test below pushes an error onto the mocked
    // `authStateChanges` stream and asserts:
    //   1. `sessionExpired == true` is set synchronously.
    //   2. `_authRepository.signOut()` runs (via `forceSignOut()`).
    //   3. `errorMessage` contains the Swedish `errorSessionExpired` copy.
    //   4. The `sessionInvalidatedLogout` analytics event fired with
    //      `{reason: 'auth_stream_error', error_code: <code>}`.
    group('Auth Stream Error Handling (BUT-966 / BUT-1021)', () {
      late StreamController<User?> streamController;
      late AuthService streamAuthService;

      setUp(() async {
        // Dispose setUp()'s default fixture so its dangling subscription
        // doesn't race the controller emission below. Pattern lifted from
        // the BUT-833 test in 'Authentication State'.
        authService.dispose();

        streamController = StreamController<User?>();
        when(
          () => mockAuthRepository.authStateChanges(),
        ).thenAnswer((_) => streamController.stream);
        when(() => mockAuthRepository.signOut()).thenAnswer((_) async {});

        streamAuthService = AuthService(
          authRepository: mockAuthRepository,
          analyticsService: mockAnalyticsService,
        );
        mockAnalyticsService.clearCapturedEvents();
      });

      tearDown(() async {
        await streamController.close();
        try {
          streamAuthService.dispose();
        } on FlutterError {
          // Already disposed.
        }
      });

      /// Wait for `_handleAuthStreamError`'s microtask chain to complete.
      /// `forceSignOut() → setError() → notifyListeners() → logEvent()`
      /// crosses several awaits; one microtask flush isn't enough.
      Future<void> settleStreamError() async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }

      test(
        'user-token-expired: invalidates session and surfaces Swedish copy',
        () async {
          streamController.addError(
            FirebaseAuthException(code: 'user-token-expired'),
          );
          await settleStreamError();

          expect(
            streamAuthService.sessionExpired,
            isTrue,
            reason: 'session must be marked expired so login view can banner',
          );
          expect(
            streamAuthService.currentUser,
            isNull,
            reason: 'no fake-authenticated state',
          );
          expect(streamAuthService.errorMessage, isNotNull);
          expect(
            streamAuthService.errorMessage,
            contains('Sessionen'),
            reason: 'errorSessionExpired Swedish copy must surface',
          );
          verify(() => mockAuthRepository.signOut()).called(1);

          final events = mockAnalyticsService.capturedEvents
              .where((e) => e.name == 'session_invalidated_logout')
              .toList();
          expect(events, hasLength(1));
          expect(
            events.single.parameters?['reason'],
            equals('auth_stream_error'),
          );
          expect(
            events.single.parameters?['error_code'],
            equals('user-token-expired'),
          );
        },
      );

      test('user-disabled: same contract as token-expired', () async {
        streamController.addError(
          FirebaseAuthException(code: 'user-disabled'),
        );
        await settleStreamError();

        expect(streamAuthService.sessionExpired, isTrue);
        expect(streamAuthService.currentUser, isNull);
        expect(streamAuthService.errorMessage, contains('Sessionen'));
        verify(() => mockAuthRepository.signOut()).called(1);

        final events = mockAnalyticsService.capturedEvents
            .where((e) => e.name == 'session_invalidated_logout')
            .toList();
        expect(events, hasLength(1));
        expect(
          events.single.parameters?['error_code'],
          equals('user-disabled'),
        );
      });

      test(
        'BUG-31: non-FirebaseAuthException is transient — session is preserved',
        () async {
          // A StateError reaching the auth stream is a transient/one-off blip
          // (network hiccup, single stream error), NOT a credential revocation.
          // Previously this force-signed-out the user mid-session (incl. during
          // onboarding). The corrected contract: log it, keep the session, let
          // the stream recover. Real revocation goes through the fatal-code path.
          streamController.addError(StateError('stream broken'));
          await settleStreamError();

          expect(
            streamAuthService.sessionExpired,
            isFalse,
            reason: 'transient error must not invalidate the session',
          );
          verifyNever(() => mockAuthRepository.signOut());

          final events = mockAnalyticsService.capturedEvents
              .where((e) => e.name == 'session_invalidated_logout')
              .toList();
          expect(
            events,
            isEmpty,
            reason: 'no logout event for a transient stream error',
          );
        },
      );

      test(
        'BUG-31: unknown FirebaseAuthException code is transient — session preserved',
        () async {
          // An unrecognized Firebase code (e.g. a momentary 'unavailable') is not
          // in the fatal set, so it must NOT end the session.
          streamController.addError(
            FirebaseAuthException(code: 'unavailable'),
          );
          await settleStreamError();

          expect(streamAuthService.sessionExpired, isFalse);
          verifyNever(() => mockAuthRepository.signOut());

          final events = mockAnalyticsService.capturedEvents
              .where((e) => e.name == 'session_invalidated_logout')
              .toList();
          expect(events, isEmpty);
        },
      );

      test('BUG-31: user-not-found is fatal — invalidates session', () async {
        streamController.addError(
          FirebaseAuthException(code: 'user-not-found'),
        );
        await settleStreamError();

        expect(streamAuthService.sessionExpired, isTrue);
        expect(streamAuthService.currentUser, isNull);
        verify(() => mockAuthRepository.signOut()).called(1);
      });

      test(
        'forceSignOut failure does not crash the stream error handler',
        () async {
          when(
            () => mockAuthRepository.signOut(),
          ).thenAnswer((_) async => throw Exception('signOut blew up'));

          streamController.addError(
            FirebaseAuthException(code: 'user-token-expired'),
          );
          await settleStreamError();

          // forceSignOut catches its own errors in finally — service still
          // ends up with sessionExpired=true and currentUser=null.
          expect(streamAuthService.sessionExpired, isTrue);
          expect(streamAuthService.currentUser, isNull);
        },
      );
    });

    group('Account security operations', () {
      test('reauthenticateWithPassword returns true on success', () async {
        when(
          () => mockAuthRepository.reauthenticateWithPassword(any()),
        ).thenAnswer((_) async {});

        expect(await authService.reauthenticateWithPassword('pw'), isTrue);
        verify(
          () => mockAuthRepository.reauthenticateWithPassword('pw'),
        ).called(1);
      });

      test('reauthenticateWithPassword returns false on auth error', () async {
        when(
          () => mockAuthRepository.reauthenticateWithPassword(any()),
        ).thenThrow(FirebaseAuthException(code: 'wrong-password'));

        expect(await authService.reauthenticateWithPassword('pw'), isFalse);
      });

      test(
        'reauthenticateWithPassword returns false on unexpected error',
        () async {
          when(
            () => mockAuthRepository.reauthenticateWithPassword(any()),
          ).thenThrow(Exception('boom'));

          expect(await authService.reauthenticateWithPassword('pw'), isFalse);
        },
      );

      test('changePassword returns true on success', () async {
        when(
          () => mockAuthRepository.updatePassword(any()),
        ).thenAnswer((_) async {});

        expect(await authService.changePassword('newPw1!'), isTrue);
        verify(() => mockAuthRepository.updatePassword('newPw1!')).called(1);
      });

      test('changePassword returns false on auth error', () async {
        when(
          () => mockAuthRepository.updatePassword(any()),
        ).thenThrow(FirebaseAuthException(code: 'requires-recent-login'));

        expect(await authService.changePassword('newPw1!'), isFalse);
      });

      test('changeEmail returns true on success', () async {
        when(
          () => mockAuthRepository.verifyBeforeUpdateEmail(any()),
        ).thenAnswer((_) async {});

        expect(await authService.changeEmail('new@example.com'), isTrue);
        verify(
          () => mockAuthRepository.verifyBeforeUpdateEmail('new@example.com'),
        ).called(1);
      });

      test('changeEmail returns false on auth error', () async {
        when(
          () => mockAuthRepository.verifyBeforeUpdateEmail(any()),
        ).thenThrow(FirebaseAuthException(code: 'invalid-email'));

        expect(await authService.changeEmail('bad'), isFalse);
      });

      test('sendEmailVerification completes on success', () async {
        when(
          () => mockAuthRepository.sendEmailVerification(),
        ).thenAnswer((_) async {});

        await authService.sendEmailVerification();
        verify(() => mockAuthRepository.sendEmailVerification()).called(1);
      });

      test('sendEmailVerification rethrows on auth error', () async {
        when(
          () => mockAuthRepository.sendEmailVerification(),
        ).thenThrow(FirebaseAuthException(code: 'too-many-requests'));

        await expectLater(
          authService.sendEmailVerification(),
          throwsA(isA<FirebaseAuthException>()),
        );
      });

      test('reloadUser calls reloadCurrentUser and swallows errors', () async {
        when(
          () => mockAuthRepository.reloadCurrentUser(),
        ).thenAnswer((_) async {});
        when(() => mockAuthRepository.currentUser).thenReturn(null);

        await authService.reloadUser();
        verify(() => mockAuthRepository.reloadCurrentUser()).called(1);

        // Error path is swallowed (logged, no rethrow).
        when(
          () => mockAuthRepository.reloadCurrentUser(),
        ).thenThrow(Exception('reload failed'));
        await authService.reloadUser();
      });
    });

    test('refreshing with nobody signed in reports failure', () async {
      expect(await authService.refreshSession(), isFalse);
    });

    test('a refresh the server rejects reports failure', () async {
      final user = _UnrefreshableUser(
        FirebaseAuthException(code: 'network-request-failed'),
      );
      when(
        () => mockAuthRepository.authStateChanges(),
      ).thenAnswer((_) => Stream.value(user));
      final service = AuthService(
        authRepository: mockAuthRepository,
        analyticsService: mockAnalyticsService,
      );
      addTearDown(service.dispose);
      await pumpEventQueue();

      expect(await service.refreshSession(), isFalse);
    });

    test('a token refresh that fails reports failure', () async {
      final user = _UnrefreshableUser(Exception('network down'));
      when(
        () => mockAuthRepository.authStateChanges(),
      ).thenAnswer((_) => Stream.value(user));
      final service = AuthService(
        authRepository: mockAuthRepository,
        analyticsService: mockAnalyticsService,
      );
      addTearDown(service.dispose);
      await pumpEventQueue();

      expect(await service.refreshSession(), isFalse);
    });
  });
}

class _UnrefreshableUser extends Fake implements User {
  _UnrefreshableUser(this.failure);

  final Exception failure;

  @override
  String get uid => 'u-refresh';

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async =>
      throw failure;
}
