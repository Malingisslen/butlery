/// Comprehensive unit tests for FirebaseConsentRepository (GDPR-critical)
///
/// Tests consent management functionality required for GDPR Article 7 compliance.
/// Validates secure storage, retrieval, and permission validation with audit logging.
library;

import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:mock_exceptions/mock_exceptions.dart';
import 'package:mocktail/mocktail.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:butlery/repositories/firebase/firebase_audit_repository.dart';
import 'package:butlery/core/utils/timestamp_provider.dart';
import 'package:butlery/repositories/firebase/firebase_consent_repository.dart';
import 'package:butlery/repositories/firebase/firebase_user_repository.dart';
import 'package:butlery/models/account/user_consent.dart';
import 'package:butlery/core/exceptions/permission_exceptions.dart';

import '../../test_support/base_unit_test.dart';
import '../../infrastructure/di/test_service_locator.dart';
import '../../infrastructure/mocks/production_mocks.dart';

class _MockAuditRepository extends Mock implements FirebaseAuditRepository {}

void main() {
  group('FirebaseConsentRepository - GDPR Compliance', () {
    late FirebaseConsentRepository repository;
    late FakeFirebaseFirestore fakeFirestore;
    late FakeAuthRepository mockAuthRepo;
    late FakeUser mockUser;

    setUpAll(() async {
      await BaseUnitTest.setupUnit();
    });

    setUp(() {
      // Create fake Firestore instance
      fakeFirestore = FakeFirebaseFirestore();

      // Create mocks
      mockAuthRepo = FakeAuthRepository();
      mockUser = FakeUser(uid: 'test-user-123'); // Match test user ID

      // Setup default auth state
      mockAuthRepo.setAuthState(
        user: mockUser,
        userId: 'test-user-123',
        isAuthenticated: true,
      );

      // Create repository with fake Firestore
      repository = FirebaseConsentRepository(
        firestore: fakeFirestore,
        authRepository: mockAuthRepo,
      );
    });

    tearDown(() async {
      BaseUnitTest.resetMocks();
      await TestServiceLocator.reset();
    });

    group('fetchAcceptedTermsVersion', () {
      const userId = 'test-user-123';
      final acceptedAt = Timestamp.fromDate(DateTime(2026, 12, 24));

      Future<String?> versionFor(Map<String, dynamic>? account) async {
        if (account != null) {
          await fakeFirestore.collection('users').doc(userId).set(account);
        }
        return repository.fetchAcceptedTermsVersion(userId);
      }

      test('reads what the account creation stored', () async {
        await FirebaseUserRepository(
          firestore: fakeFirestore,
          authRepository: mockAuthRepo,
          timestampProvider: const TestTimestampProvider(),
        ).recordTermsAcceptance(userId, '1.6');

        expect(await repository.fetchAcceptedTermsVersion(userId), '1.6');
      });

      for (final (name, account) in [
        ('no account document', null),
        ('an account without an acceptance', {'uid': userId}),
        ('a version without a time', {'termsVersion': '1.6'}),
        ('a time without a version', {'termsAcceptedAt': acceptedAt}),
        (
          'an empty version',
          {'termsAcceptedAt': acceptedAt, 'termsVersion': ''},
        ),
        (
          'a version that is no text',
          {'termsAcceptedAt': acceptedAt, 'termsVersion': 1.6},
        ),
      ]) {
        test('$name is no acceptance', () async {
          expect(await versionFor(account), isNull);
        });
      }

      test('a failed read throws', () async {
        whenCalling(Invocation.method(#get, null))
            .on(fakeFirestore.collection('users').doc(userId))
            .thenThrow(
              FirebaseException(plugin: 'firestore', code: 'unavailable'),
            );

        await expectLater(
          repository.fetchAcceptedTermsVersion(userId),
          throwsA(isA<FirebaseException>()),
        );
      });

      test("another user's acceptance is refused", () async {
        await expectLater(
          repository.fetchAcceptedTermsVersion('other-user-456'),
          throwsA(isA<PermissionDeniedException>()),
        );
      });
    });

    group('getUserConsent - Read Operations', () {
      test('should retrieve user consent successfully', () async {
        // Arrange
        const userId = 'test-user-123';
        final consent = _createConsent(userId);
        await _seedConsent(fakeFirestore, userId, consent);

        // Act
        final result = await repository.getUserConsent(userId);

        // Assert
        expect(result, isNotNull);
        expect(result!.userId, equals(userId));
        expect(result.consentVersion, equals('1.0'));
        expect(result.purposes.essentialServices, isTrue);
        expect(result.purposes.dataProcessing, isTrue);
      });

      test('should return null when no consent exists', () async {
        // Arrange
        const userId = 'test-user-123';
        // No consent seeded

        // Act
        final result = await repository.getUserConsent(userId);

        // Assert
        expect(result, isNull);
      });

      // BUT-2650: read as "no document", a failed read was written over with
      // defaults.
      test('a failed read throws and is not "no consent"', () async {
        const userId = 'test-user-123';
        final ref = fakeFirestore
            .collection('users')
            .doc(userId)
            .collection('consent')
            .doc('current');
        whenCalling(Invocation.method(#get, null))
            .on(ref)
            .thenThrow(
              FirebaseException(plugin: 'firestore', code: 'unavailable'),
            );

        await expectLater(
          repository.getUserConsent(userId),
          throwsA(isA<FirebaseException>()),
        );
      });

      test('should reject reading another user\'s consent', () async {
        // Arrange
        const otherUserId = 'other-user-456';
        mockAuthRepo.setAuthState(
          user: mockUser,
          userId: 'test-user-123',
          isAuthenticated: true,
        );

        // Act & Assert
        expect(
          () => repository.getUserConsent(otherUserId),
          throwsA(isA<PermissionDeniedException>()),
        );
      });

      test('should reject when user is not authenticated', () async {
        // Arrange
        mockAuthRepo.setAuthState(user: null, userId: null);

        // Act & Assert
        expect(
          () => repository.getUserConsent('any-user'),
          throwsA(isA<AuthenticationException>()),
        );
      });
    });

    group('One purpose at a time (BUT-2650)', () {
      const userId = 'test-user-123';
      final firstConsent = UserConsent(
        userId: userId,
        purposes: ConsentPurposes.defaults().granting(
          ConsentPurpose.aiProcessing,
        ),
        grantedAt: DateTime.utc(2026, 12, 23),
        consentVersion: '9.0.0',
        deviceInfo: 'phone',
      );
      DocumentReference<Map<String, dynamic>> stored() => fakeFirestore
          .collection('users')
          .doc(userId)
          .collection('consent')
          .doc('current');
      Future<void> store() => stored().set(
        UserConsent(
          userId: userId,
          purposes: ConsentPurposes.defaults()
              .granting(ConsentPurpose.analytics)
              .granting(ConsentPurpose.marketing),
          grantedAt: DateTime.utc(2025),
          consentVersion: '1.0.0',
          deviceInfo: 'old phone',
        ).toFirestore(),
      );

      test('a yes to AI leaves every other choice, the first date and the '
          'accepted version', () async {
        await store();

        final result = await repository.grantPurpose(
          userId,
          ConsentPurpose.aiProcessing,
          firstConsent: firstConsent,
        );

        final after = UserConsent.fromFirestore(await stored().get());
        for (final consent in [result, after]) {
          expect(consent.purposes.toMap(), {
            ...ConsentPurposes.defaults().toMap(),
            'analytics': true,
            'marketing': true,
            'aiProcessing': true,
          });
          expect(consent.grantedAt.toUtc(), DateTime.utc(2025));
          expect(consent.consentVersion, '1.0.0');
        }
      });

      test('every change leaves its own log row, and a grant names the '
          'purpose and the version asked', () async {
        await store();
        final audit = _MockAuditRepository();
        when(
          () => audit.logPermissionCheck(
            userId: any(named: 'userId'),
            operation: any(named: 'operation'),
            resourceType: any(named: 'resourceType'),
            resourceId: any(named: 'resourceId'),
            granted: any(named: 'granted'),
            metadata: any(named: 'metadata'),
          ),
        ).thenAnswer((_) async {});

        final logged = FirebaseConsentRepository(
          firestore: fakeFirestore,
          authRepository: mockAuthRepo,
          auditRepository: audit,
        );
        Future<UserConsent> grant() => logged.grantPurpose(
          userId,
          ConsentPurpose.aiProcessing,
          firstConsent: firstConsent,
        );
        List<Map<String, dynamic>> rows() => verify(
          () => audit.logPermissionCheck(
            userId: userId,
            operation: 'consent_updated',
            resourceType: any(named: 'resourceType'),
            resourceId: any(named: 'resourceId'),
            granted: any(named: 'granted'),
            metadata: captureAny(named: 'metadata'),
          ),
        ).captured.cast<Map<String, dynamic>>();

        await grant();
        final granted = rows().single;
        expect(granted['grantedPurpose'], 'aiProcessing');
        expect(granted['askedVersion'], '9.0.0');
        expect(granted['consentVersion'], '1.0.0');

        // A yes the store already holds changes nothing and logs nothing.
        final before = (await stored().get()).data();
        await grant();
        expect((await stored().get()).data(), before);

        await logged.acceptVersion(
          userId,
          consentVersion: '8.0.0',
          deviceInfo: 'phone',
        );
        final accepted = rows().single;
        expect(accepted['consentVersion'], '8.0.0');
        expect(accepted['askedVersion'], '8.0.0');
        expect((accepted['purposes'] as Map)['aiProcessing'], isTrue);

        await logged.withdrawOptionalPurposes(
          userId,
          askedVersion: '9.0.0',
          deviceInfo: 'phone',
        );
        final withdrawn = rows().single;
        expect(withdrawn['purposes'], ConsentPurposes.defaults().toMap());
        expect(withdrawn['askedVersion'], '9.0.0');
        expect(withdrawn.containsKey('consentVersion'), isFalse);

        // An older app's yes logs the version that stands.
        await logged.acceptVersion(
          userId,
          consentVersion: '7.0.0',
          deviceInfo: 'phone',
        );
        final older = rows().single;
        expect(older['consentVersion'], '8.0.0');
        expect(older['askedVersion'], '7.0.0');

        await logged.saveConsent(userId, firstConsent, askedVersion: '7.0.0');
        final saved = rows().single;
        expect(saved['consentVersion'], '9.0.0');
        expect(saved['askedVersion'], '7.0.0');
      });

      test(
        'a save keeps the answer to a purpose only a newer app knows',
        () async {
          await store();
          await stored().update({'purposes.fromNewerApp': true});

          await repository.saveConsent(
            userId,
            firstConsent,
            askedVersion: '1.1.0',
          );

          expect((await stored().get()).data()!['purposes'], {
            ...firstConsent.purposes.toMap(),
            'fromNewerApp': true,
          });
        },
      );

      test('without a record the first consent is stored', () async {
        await repository.grantPurpose(
          userId,
          ConsentPurpose.aiProcessing,
          firstConsent: firstConsent,
        );

        final after = UserConsent.fromFirestore(await stored().get());
        expect(after.purposes.toMap(), firstConsent.purposes.toMap());
        expect(after.consentVersion, '9.0.0');
      });

      test('nobody grants, renews or withdraws for another user', () async {
        expect(
          () => repository.grantPurpose(
            'someone-else',
            ConsentPurpose.aiProcessing,
            firstConsent: firstConsent,
          ),
          throwsA(isA<PermissionDeniedException>()),
        );
        expect(
          () => repository.acceptVersion(
            'someone-else',
            consentVersion: '9.0.0',
            deviceInfo: 'phone',
          ),
          throwsA(isA<PermissionDeniedException>()),
        );
        expect(
          () => repository.withdrawOptionalPurposes(
            'someone-else',
            askedVersion: '9.0.0',
            deviceInfo: 'phone',
          ),
          throwsA(isA<PermissionDeniedException>()),
        );
      });

      test('withdrawing switches the optional purposes off', () async {
        await store();

        final done = await repository.withdrawOptionalPurposes(
          userId,
          askedVersion: '9.0.0',
          deviceInfo: 'phone',
        );

        expect(done, isTrue);
        final after = UserConsent.fromFirestore(await stored().get());
        expect(after.purposes.toMap(), ConsentPurposes.defaults().toMap());
        expect(after.grantedAt.toUtc(), DateTime.utc(2025));
        expect(after.consentVersion, '1.0.0');
      });

      test('withdrawing without a record says so and stores nothing', () async {
        final done = await repository.withdrawOptionalPurposes(
          userId,
          askedVersion: '9.0.0',
          deviceInfo: 'phone',
        );

        expect(done, isFalse);
        expect((await stored().get()).exists, isFalse);
      });

      // The rules demand `grantedAt` on the stored document, so the server
      // denies this update when there is none.
      test('a denied withdrawal reads as no record', () async {
        whenCalling(Invocation.method(#update, null))
            .on(stored())
            .thenThrow(
              FirebaseException(plugin: 'firestore', code: 'permission-denied'),
            );

        expect(
          await repository.withdrawOptionalPurposes(
            userId,
            askedVersion: '9.0.0',
            deviceInfo: 'phone',
          ),
          isFalse,
        );
      });

      test('any other failed withdrawal is an error', () async {
        whenCalling(Invocation.method(#update, null))
            .on(stored())
            .thenThrow(
              FirebaseException(plugin: 'firestore', code: 'unavailable'),
            );

        await expectLater(
          repository.withdrawOptionalPurposes(
            userId,
            askedVersion: '9.0.0',
            deviceInfo: 'phone',
          ),
          throwsA(isA<FirebaseException>()),
        );
      });

      test('accepting a version keeps the choices the server has', () async {
        await store();
        final before = UserConsent.fromFirestore(await stored().get());

        final accepted = await repository.acceptVersion(
          userId,
          consentVersion: '9.0.0',
          deviceInfo: 'phone',
        );

        final after = UserConsent.fromFirestore(await stored().get());
        for (final consent in [accepted!, after]) {
          expect(consent.consentVersion, '9.0.0');
          expect(consent.purposes.toMap(), before.purposes.toMap());
          expect(consent.grantedAt.toUtc(), DateTime.utc(2025));
        }
      });

      test('an older app keeps the newer version already accepted', () async {
        await store();
        await stored().update({'consentVersion': '1.10.0'});

        final accepted = await repository.acceptVersion(
          userId,
          consentVersion: '1.9.0',
          deviceInfo: 'old app',
        );

        expect(accepted!.consentVersion, '1.10.0');
        expect((await stored().get()).data()!['consentVersion'], '1.10.0');
      });

      test('accepting a version without a record stores nothing', () async {
        expect(
          await repository.acceptVersion(
            userId,
            consentVersion: '9.0.0',
            deviceInfo: 'phone',
          ),
          isNull,
        );
        expect((await stored().get()).exists, isFalse);
      });
    });

    group('saveConsent - Write Operations', () {
      test('should save user consent successfully', () async {
        // Arrange
        const userId = 'test-user-123';
        final consent = _createConsent(userId);

        // Act
        final result = await repository.saveConsent(
          userId,
          consent,
          askedVersion: '1.1.0',
        );

        // Assert
        expect(result, isTrue);

        // Verify data was written
        final doc = await fakeFirestore
            .collection('users')
            .doc(userId)
            .collection('consent')
            .doc('current')
            .get();

        expect(doc.exists, isTrue);
        final data = doc.data()!;
        expect(data['consentVersion'], equals('1.0'));
        expect(data['deviceInfo'], equals('test-device'));
      });

      test('should update existing consent', () async {
        // Arrange
        const userId = 'test-user-123';
        final initialConsent = _createConsent(userId);
        await _seedConsent(fakeFirestore, userId, initialConsent);

        final updatedConsent = initialConsent.copyWith(
          consentVersion: '2.0',
          updatedAt: DateTime.now(),
          purposes: const ConsentPurposes(
            essentialServices: true,
            dataProcessing: true,
            analytics: true, // Now enabled
          ),
        );

        // Act
        final result = await repository.saveConsent(
          userId,
          updatedConsent,
          askedVersion: '1.1.0',
        );

        // Assert
        expect(result, isTrue);

        // Verify updated data
        final doc = await fakeFirestore
            .collection('users')
            .doc(userId)
            .collection('consent')
            .doc('current')
            .get();

        final data = doc.data()!;
        expect(data['consentVersion'], equals('2.0'));
        expect(data['purposes']['analytics'], isTrue);
      });

      test('should reject saving consent for another user', () async {
        // Arrange
        const otherUserId = 'other-user-456';
        mockAuthRepo.setAuthState(
          user: mockUser,
          userId: 'test-user-123',
          isAuthenticated: true,
        );

        final consent = _createConsent(otherUserId);

        // Act & Assert
        expect(
          () => repository.saveConsent(
            otherUserId,
            consent,
            askedVersion: '1.1.0',
          ),
          throwsA(isA<PermissionDeniedException>()),
        );
      });

      test('should reject when consent userId mismatch', () async {
        // Arrange
        const userId = 'test-user-123';
        final consent = _createConsent('different-user');

        // Act
        final result = await repository.saveConsent(
          userId,
          consent,
          askedVersion: '1.1.0',
        );

        // Assert
        expect(result, isFalse); // Returns false for userId mismatch
      });

      test('should reject when user is not authenticated', () async {
        // Arrange
        mockAuthRepo.setAuthState(user: null, userId: null);
        final consent = _createConsent('any-user');

        // Act & Assert
        expect(
          () => repository.saveConsent(
            'any-user',
            consent,
            askedVersion: '1.1.0',
          ),
          throwsA(isA<AuthenticationException>()),
        );
      });
    });

    group('deleteConsent - Delete Operations (GDPR Article 17)', () {
      test(
        'the audit row says consent_revoked — the spelling the purge job keeps '
        'for 730 days',
        () async {
          // CONSENT_OPERATIONS in functions/src/audit_logs/purge-expired.ts is
          // exhaustive by enumeration. Any other `consent_*` spelling falls to
          // the 180-day general bucket, and the Art. 7(1) trail disappears at
          // six months with nothing to show it ever existed. This test is the
          // Dart half of that contract; the TypeScript half pins the list.
          const userId = 'test-user-123';
          final audit = _MockAuditRepository();
          when(
            () => audit.logPermissionCheck(
              userId: any(named: 'userId'),
              operation: any(named: 'operation'),
              resourceType: any(named: 'resourceType'),
              resourceId: any(named: 'resourceId'),
              granted: any(named: 'granted'),
              metadata: any(named: 'metadata'),
            ),
          ).thenAnswer((_) async {});

          final repo = FirebaseConsentRepository(
            firestore: fakeFirestore,
            authRepository: mockAuthRepo,
            auditRepository: audit,
          );
          await _seedConsent(fakeFirestore, userId, _createConsent(userId));

          await repo.deleteConsent(userId);

          final operation =
              verify(
                    () => audit.logPermissionCheck(
                      userId: any(named: 'userId'),
                      operation: captureAny(named: 'operation'),
                      resourceType: any(named: 'resourceType'),
                      resourceId: any(named: 'resourceId'),
                      granted: any(named: 'granted'),
                      metadata: any(named: 'metadata'),
                    ),
                  ).captured.single
                  as String;
          expect(operation, 'consent_revoked');
        },
      );

      test('should delete user consent successfully', () async {
        // Arrange
        const userId = 'test-user-123';
        final consent = _createConsent(userId);
        await _seedConsent(fakeFirestore, userId, consent);

        // Verify consent exists before deletion
        var doc = await fakeFirestore
            .collection('users')
            .doc(userId)
            .collection('consent')
            .doc('current')
            .get();
        expect(doc.exists, isTrue);

        // Act
        final result = await repository.deleteConsent(userId);

        // Assert
        expect(result, isTrue);

        // Verify consent was deleted
        doc = await fakeFirestore
            .collection('users')
            .doc(userId)
            .collection('consent')
            .doc('current')
            .get();
        expect(doc.exists, isFalse);
      });

      test('should handle deleting non-existent consent', () async {
        // Arrange
        const userId = 'test-user-123';
        // No consent seeded

        // Act
        final result = await repository.deleteConsent(userId);

        // Assert
        expect(result, isTrue); // Should succeed even if nothing to delete
      });

      test('should reject deleting another user\'s consent', () async {
        // Arrange
        const otherUserId = 'other-user-456';
        mockAuthRepo.setAuthState(
          user: mockUser,
          userId: 'test-user-123',
          isAuthenticated: true,
        );

        // Act & Assert
        expect(
          () => repository.deleteConsent(otherUserId),
          throwsA(isA<PermissionDeniedException>()),
        );
      });

      test('should reject when user is not authenticated', () async {
        // Arrange
        mockAuthRepo.setAuthState(user: null, userId: null);

        // Act & Assert
        expect(
          () => repository.deleteConsent('any-user'),
          throwsA(isA<AuthenticationException>()),
        );
      });
    });

    group('getConsentHistory - Audit Trail', () {
      test('should retrieve consent history successfully', () async {
        // Arrange
        const userId = 'test-user-123';
        final now = DateTime.now();

        // Seed multiple consent versions
        await _seedConsentHistory(fakeFirestore, userId, [
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 30)),
          ),
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 20)),
            consentVersion: '1.1',
          ),
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 10)),
            consentVersion: '2.0',
          ),
        ]);

        // Act
        final history = await repository.getConsentHistory(userId);

        // Assert
        expect(history.length, equals(3));
        expect(history[0].userId, equals(userId));
        // Should be ordered by most recent first
      });

      test('should return empty list when no history exists', () async {
        // Arrange
        const userId = 'test-user-123';

        // Act
        final history = await repository.getConsentHistory(userId);

        // Assert
        expect(history, isEmpty);
      });

      test('should respect limit parameter', () async {
        // Arrange
        const userId = 'test-user-123';
        final now = DateTime.now();

        // Seed multiple consent versions
        await _seedConsentHistory(fakeFirestore, userId, [
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 5)),
          ),
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 4)),
          ),
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 3)),
          ),
          _createConsent(
            userId,
            grantedAt: now.subtract(const Duration(days: 2)),
          ),
        ]);

        // Act
        final history = await repository.getConsentHistory(userId, limit: 2);

        // Assert
        expect(history.length, equals(2)); // Should only get 2 most recent
      });

      test('should reject reading another user\'s history', () async {
        // Arrange
        const otherUserId = 'other-user-456';
        mockAuthRepo.setAuthState(
          user: mockUser,
          userId: 'test-user-123',
          isAuthenticated: true,
        );

        // Act & Assert
        expect(
          () => repository.getConsentHistory(otherUserId),
          throwsA(isA<PermissionDeniedException>()),
        );
      });

      test('should reject when user is not authenticated', () async {
        // Arrange
        mockAuthRepo.setAuthState(user: null, userId: null);

        // Act & Assert
        expect(
          () => repository.getConsentHistory('any-user'),
          throwsA(isA<AuthenticationException>()),
        );
      });
    });

    group('GDPR Compliance Verification', () {
      test('should support GDPR Article 7 - Explicit Consent', () async {
        // Arrange - User granting consent
        const userId = 'test-user-123';
        final consent = UserConsent(
          userId: userId,
          purposes: const ConsentPurposes(
            essentialServices: true,
            dataProcessing: true,
            analytics: true, // Explicitly granted
            marketing: false, // Explicitly denied
          ),
          grantedAt: DateTime.now(),
          consentVersion: '1.0',
          deviceInfo: 'iOS',
          ipAddress: '192.168.1.1', // Tracking for audit
        );

        // Act - Save explicit consent
        final result = await repository.saveConsent(
          userId,
          consent,
          askedVersion: '1.1.0',
        );

        // Assert - Consent is recorded with all details
        expect(result, isTrue);

        final saved = await repository.getUserConsent(userId);
        expect(saved!.purposes.analytics, isTrue);
        expect(saved.purposes.marketing, isFalse);
        expect(saved.ipAddress, equals('192.168.1.1'));
      });

      test('should support GDPR Article 17 - Right to Erasure', () async {
        // Arrange - User wants to withdraw consent
        const userId = 'test-user-123';
        final consent = _createConsent(userId);
        await _seedConsent(fakeFirestore, userId, consent);

        // Act - User exercises right to erasure
        final result = await repository.deleteConsent(userId);

        // Assert - Consent is completely removed
        expect(result, isTrue);

        final deleted = await repository.getUserConsent(userId);
        expect(deleted, isNull);
      });

      test('should track consent version changes', () async {
        // Arrange - Initial consent
        const userId = 'test-user-123';
        final initialConsent = _createConsent(userId, consentVersion: '1.0');
        await repository.saveConsent(
          userId,
          initialConsent,
          askedVersion: '1.1.0',
        );

        // Act - Policy updated, user consents to new version
        final updatedConsent = initialConsent.copyWith(
          consentVersion: '2.0',
          updatedAt: DateTime.now(),
        );
        await repository.saveConsent(
          userId,
          updatedConsent,
          askedVersion: '1.1.0',
        );

        // Assert - Version tracking is maintained
        final current = await repository.getUserConsent(userId);
        expect(current!.consentVersion, equals('2.0'));
        expect(current.updatedAt, isNotNull);
        expect(current.needsRenewal('2.0'), isFalse);
        expect(current.needsRenewal('3.0'), isTrue);
      });

      test('should validate required consents', () async {
        // Arrange
        const userId = 'test-user-123';

        // Test with required consents
        final validConsent = UserConsent(
          userId: userId,
          purposes: const ConsentPurposes(
            essentialServices: true,
            dataProcessing: true,
          ),
          grantedAt: DateTime.now(),
          consentVersion: '1.0',
          deviceInfo: 'test',
        );
        expect(validConsent.hasRequiredConsents, isTrue);

        // Test without required consents
        final invalidConsent = UserConsent(
          userId: userId,
          purposes: const ConsentPurposes(
            essentialServices: false,
            dataProcessing: true,
          ),
          grantedAt: DateTime.now(),
          consentVersion: '1.0',
          deviceInfo: 'test',
        );
        expect(invalidConsent.hasRequiredConsents, isFalse);
      });
    });
  });
}

// ===== TEST HELPERS =====

/// Create a test consent
UserConsent _createConsent(
  String userId, {
  DateTime? grantedAt,
  String consentVersion = '1.0',
}) {
  return UserConsent(
    userId: userId,
    purposes: const ConsentPurposes(
      essentialServices: true,
      dataProcessing: true,
      analytics: false,
      marketing: false,
    ),
    grantedAt: grantedAt ?? DateTime.now(),
    consentVersion: consentVersion,
    deviceInfo: 'test-device',
  );
}

/// Seed consent into fake Firestore
Future<void> _seedConsent(
  FakeFirebaseFirestore firestore,
  String userId,
  UserConsent consent,
) async {
  final data = {
    'userId': userId, // Include userId for data integrity
    'purposes': consent.purposes.toMap(),
    'grantedAt': Timestamp.fromDate(consent.grantedAt),
    'updatedAt': consent.updatedAt != null
        ? Timestamp.fromDate(consent.updatedAt!)
        : null,
    'consentVersion': consent.consentVersion,
    'ipAddress': consent.ipAddress,
    'deviceInfo': consent.deviceInfo,
  };

  await firestore
      .collection('users')
      .doc(userId)
      .collection('consent')
      .doc('current')
      .set(data);
}

/// Seed consent history into fake Firestore
Future<void> _seedConsentHistory(
  FakeFirebaseFirestore firestore,
  String userId,
  List<UserConsent> consents,
) async {
  for (var i = 0; i < consents.length; i++) {
    final consent = consents[i];
    final data = {
      'userId': userId, // Include userId for data integrity
      'purposes': consent.purposes.toMap(),
      'grantedAt': Timestamp.fromDate(consent.grantedAt),
      'updatedAt': Timestamp.fromDate(consent.updatedAt ?? consent.grantedAt),
      'consentVersion': consent.consentVersion,
      'ipAddress': consent.ipAddress,
      'deviceInfo': consent.deviceInfo,
    };

    await firestore
        .collection('users')
        .doc(userId)
        .collection('consent')
        .doc('version_$i')
        .set(data);
  }
}
